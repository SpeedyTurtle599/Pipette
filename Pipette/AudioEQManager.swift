//
//  AudioEQManager.swift
//  Pipette
//
//  Manages audio equalization using AVFoundation audio mix with FFT-based processing
//

import Foundation
import AVFoundation
import Accelerate
import Combine

/// Represents a single EQ band configuration
struct EQBand: Identifiable, Sendable {
    let id: Int
    let frequency: Float      // Center frequency in Hz
    let label: String         // Display label
    var gain: Float           // Gain in dB (-24 to +24)
    var bandwidth: Float      // Bandwidth in octaves (Q factor related)
    
    static let defaultBands: [EQBand] = [
        EQBand(id: 0, frequency: 32, label: "32", gain: 0, bandwidth: 1.0),
        EQBand(id: 1, frequency: 64, label: "64", gain: 0, bandwidth: 1.0),
        EQBand(id: 2, frequency: 125, label: "125", gain: 0, bandwidth: 1.0),
        EQBand(id: 3, frequency: 250, label: "250", gain: 0, bandwidth: 1.0),
        EQBand(id: 4, frequency: 500, label: "500", gain: 0, bandwidth: 1.0),
        EQBand(id: 5, frequency: 1000, label: "1K", gain: 0, bandwidth: 1.0),
        EQBand(id: 6, frequency: 2000, label: "2K", gain: 0, bandwidth: 1.0),
        EQBand(id: 7, frequency: 4000, label: "4K", gain: 0, bandwidth: 1.0),
        EQBand(id: 8, frequency: 8000, label: "8K", gain: 0, bandwidth: 1.0),
        EQBand(id: 9, frequency: 16000, label: "16K", gain: 0, bandwidth: 1.0),
    ]
}

/// Preset EQ configurations
struct EQPreset: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let gains: [Float]  // Gains for each band
    
    static let presets: [EQPreset] = [
        EQPreset(id: "flat", name: "Flat", gains: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
        EQPreset(id: "bass_boost", name: "Bass Boost", gains: [6, 5, 4, 2, 0, 0, 0, 0, 0, 0]),
        EQPreset(id: "treble_boost", name: "Treble Boost", gains: [0, 0, 0, 0, 0, 0, 2, 4, 5, 6]),
        EQPreset(id: "vocal", name: "Vocal", gains: [-2, -1, 0, 2, 4, 4, 2, 0, -1, -2]),
        EQPreset(id: "rock", name: "Rock", gains: [4, 3, 2, 0, -1, 0, 2, 3, 4, 4]),
        EQPreset(id: "electronic", name: "Electronic", gains: [5, 4, 2, 0, -2, -1, 0, 3, 4, 5]),
        EQPreset(id: "jazz", name: "Jazz", gains: [3, 2, 1, 2, -2, -2, 0, 1, 2, 3]),
        EQPreset(id: "classical", name: "Classical", gains: [4, 3, 2, 1, 0, 0, 0, 1, 2, 3]),
        EQPreset(id: "podcast", name: "Podcast/Speech", gains: [-2, -1, 0, 3, 5, 5, 3, 1, 0, -2]),
        EQPreset(id: "cinema", name: "Cinema", gains: [4, 3, 2, 1, 0, 0, 1, 2, 3, 2]),
    ]
}

// MARK: - EQ Processor Context (Thread-safe audio processing)

/// Thread-safe context for audio processing tap with FFT-based EQ
final class EQProcessorContext: @unchecked Sendable {
    // FFT Setup
    private var fftSetup: FFTSetup?
    private let fftSize: Int = 1024  // Smaller for lower latency (~23ms at 44.1kHz)
    private let fftSizeLog2: vDSP_Length
    
    // Processing buffers (allocated once for efficiency)
    private var windowBuffer: [Float]
    private var overlapBuffers: [[Float]]  // Per channel overlap-add buffers
    
    // Ring buffer for lookahead processing (reduces jitter)
    private let ringBufferSize: Int = 8192  // ~185ms buffer at 44.1kHz
    private var inputRingBuffers: [[Float]]   // Per channel input ring buffers
    private var outputRingBuffers: [[Float]]  // Per channel output ring buffers
    private var ringWritePosition: Int = 0
    private var ringReadPosition: Int = 0
    private var bufferedSamples: Int = 0
    private let targetBufferLevel: Int = 2048  // Target ~46ms of lookahead
    
    // EQ curve (frequency domain multipliers)
    private var eqCurve: [Float]
    private let lock = NSLock()
    
    // Configuration
    private var sampleRate: Float = 44100
    private var channelCount: Int = 2
    private var bands: [EQBand] = EQBand.defaultBands
    private var globalGain: Float = 0
    var isEnabled: Bool = false
    
    init() {
        fftSizeLog2 = vDSP_Length(log2(Float(fftSize)))
        
        // Pre-allocate buffers
        windowBuffer = [Float](repeating: 0, count: fftSize)
        eqCurve = [Float](repeating: 1.0, count: fftSize / 2)
        overlapBuffers = []
        inputRingBuffers = []
        outputRingBuffers = []
        
        // Create FFT setup
        fftSetup = vDSP_create_fftsetup(fftSizeLog2, FFTRadix(kFFTRadix2))
        
        // Create Hann window for smooth overlap-add processing
        vDSP_hann_window(&windowBuffer, vDSP_Length(fftSize), Int32(vDSP_HANN_NORM))
        
        // Build initial flat EQ curve
        rebuildEQCurve()
    }
    
    deinit {
        if let setup = fftSetup {
            vDSP_destroy_fftsetup(setup)
        }
    }
    
    /// Update EQ bands and rebuild the frequency curve (thread-safe)
    func updateBands(_ newBands: [EQBand], globalGain: Float) {
        lock.lock()
        defer { lock.unlock() }
        
        self.bands = newBands
        self.globalGain = globalGain
        rebuildEQCurve()
    }
    
    /// Prepare for processing with given audio format
    func prepare(sampleRate: Float, channelCount: Int) {
        lock.lock()
        defer { lock.unlock() }
        
        self.sampleRate = sampleRate
        self.channelCount = channelCount
        
        // Initialize overlap buffers for each channel (50% overlap)
        overlapBuffers = (0..<channelCount).map { _ in
            [Float](repeating: 0, count: fftSize / 2)
        }
        
        // Initialize ring buffers for lookahead processing
        inputRingBuffers = (0..<channelCount).map { _ in
            [Float](repeating: 0, count: ringBufferSize)
        }
        outputRingBuffers = (0..<channelCount).map { _ in
            [Float](repeating: 0, count: ringBufferSize)
        }
        
        ringWritePosition = 0
        ringReadPosition = 0
        bufferedSamples = 0
        
        rebuildEQCurve()
    }
    
    /// Build the EQ frequency response curve from band settings
    private func rebuildEQCurve() {
        let nyquist = sampleRate / 2
        let binCount = fftSize / 2
        
        for bin in 0..<binCount {
            let frequency = Float(bin) * nyquist / Float(binCount)
            var totalGainDB: Float = globalGain
            
            // Sum contributions from each parametric EQ band
            for band in bands {
                let bandContribution = calculateBandGain(
                    frequency: frequency,
                    centerFreq: band.frequency,
                    gainDB: band.gain,
                    bandwidth: band.bandwidth
                )
                totalGainDB += bandContribution
            }
            
            // Convert dB to linear gain, with soft limiting
            let linearGain = powf(10.0, totalGainDB / 20.0)
            eqCurve[bin] = min(linearGain, 16.0)  // Limit to ~+24dB max
        }
    }
    
    /// Calculate gain contribution from a single band at a given frequency
    private func calculateBandGain(frequency: Float, centerFreq: Float, gainDB: Float, bandwidth: Float) -> Float {
        guard frequency > 0 && centerFreq > 0 else { return 0 }
        
        // Parametric EQ response using octave-based Gaussian curve
        let octaveDistance = log2f(frequency / centerFreq)
        let sigma = bandwidth / 2.0  // Controls how wide the bell curve is
        
        // Gaussian rolloff based on octave distance
        let response = expf(-(octaveDistance * octaveDistance) / (2.0 * sigma * sigma))
        
        return gainDB * response
    }
    
    /// Process audio buffer with ring-buffered FFT-based EQ
    /// Uses lookahead buffering to reduce jitter and ensure smooth playback
    func processBuffer(_ bufferList: UnsafeMutablePointer<AudioBufferList>, frameCount: Int) {
        guard isEnabled, let fftSetup = fftSetup else { return }
        
        lock.lock()
        let currentCurve = eqCurve
        let channels = channelCount
        lock.unlock()
        
        let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
        
        for (channelIndex, buffer) in buffers.enumerated() {
            guard let data = buffer.mData?.assumingMemoryBound(to: Float.self),
                  channelIndex < channels,
                  channelIndex < inputRingBuffers.count,
                  channelIndex < outputRingBuffers.count,
                  channelIndex < overlapBuffers.count else { continue }
            
            let framesToProcess = min(frameCount, Int(buffer.mDataByteSize) / MemoryLayout<Float>.size)
            
            // Write incoming audio to input ring buffer
            for i in 0..<framesToProcess {
                let writePos = (ringWritePosition + i) % ringBufferSize
                inputRingBuffers[channelIndex][writePos] = data[i]
            }
            
            // Process as much as possible from the ring buffer
            processRingBuffer(channel: channelIndex, curve: currentCurve, fftSetup: fftSetup)
            
            // Read processed audio from output ring buffer
            for i in 0..<framesToProcess {
                let readPos = (ringReadPosition + i) % ringBufferSize
                data[i] = outputRingBuffers[channelIndex][readPos]
            }
        }
        
        // Update ring buffer positions
        lock.lock()
        ringWritePosition = (ringWritePosition + frameCount) % ringBufferSize
        ringReadPosition = (ringReadPosition + frameCount) % ringBufferSize
        bufferedSamples = min(bufferedSamples + frameCount, ringBufferSize)
        lock.unlock()
    }
    
    /// Process audio in the ring buffer using FFT-based EQ
    private func processRingBuffer(channel: Int, curve: [Float], fftSetup: FFTSetup) {
        let hopSize = fftSize / 2
        
        // Calculate how many samples are available for processing
        var availableSamples = bufferedSamples
        var processPosition = ringReadPosition
        
        // Process complete FFT frames
        while availableSamples >= fftSize {
            // Gather input frame from ring buffer
            var inputFrame = [Float](repeating: 0, count: fftSize)
            for i in 0..<fftSize {
                let pos = (processPosition + i) % ringBufferSize
                inputFrame[i] = inputRingBuffers[channel][pos] * windowBuffer[i]
            }
            
            // FFT processing
            var real = [Float](repeating: 0, count: fftSize / 2)
            var imag = [Float](repeating: 0, count: fftSize / 2)
            
            inputFrame.withUnsafeMutableBufferPointer { inputPtr in
                real.withUnsafeMutableBufferPointer { realPtr in
                    imag.withUnsafeMutableBufferPointer { imagPtr in
                        var splitComplex = DSPSplitComplex(realp: realPtr.baseAddress!, imagp: imagPtr.baseAddress!)
                        
                        // Convert to split complex format
                        inputPtr.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: fftSize / 2) { complexPtr in
                            vDSP_ctoz(complexPtr, 2, &splitComplex, 1, vDSP_Length(fftSize / 2))
                        }
                        
                        // Forward FFT
                        vDSP_fft_zrip(fftSetup, &splitComplex, 1, fftSizeLog2, FFTDirection(kFFTDirection_Forward))
                        
                        // Apply EQ curve in frequency domain
                        vDSP_vmul(splitComplex.realp, 1, curve, 1, splitComplex.realp, 1, vDSP_Length(fftSize / 2))
                        vDSP_vmul(splitComplex.imagp, 1, curve, 1, splitComplex.imagp, 1, vDSP_Length(fftSize / 2))
                        
                        // Inverse FFT
                        vDSP_fft_zrip(fftSetup, &splitComplex, 1, fftSizeLog2, FFTDirection(kFFTDirection_Inverse))
                        
                        // Convert back to interleaved format
                        inputPtr.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: fftSize / 2) { complexPtr in
                            vDSP_ztoc(&splitComplex, 1, complexPtr, 2, vDSP_Length(fftSize / 2))
                        }
                    }
                }
            }
            
            // Scale by 1/(2*N) for FFT normalization
            var scale = Float(1.0 / Float(2 * fftSize))
            vDSP_vsmul(inputFrame, 1, &scale, &inputFrame, 1, vDSP_Length(fftSize))
            
            // Overlap-add to output ring buffer
            for i in 0..<fftSize {
                let outPos = (processPosition + i) % ringBufferSize
                if i < hopSize {
                    // First half: add to existing overlap
                    outputRingBuffers[channel][outPos] = inputFrame[i] + overlapBuffers[channel][i]
                } else {
                    // Second half: store as new overlap for next frame
                    overlapBuffers[channel][i - hopSize] = inputFrame[i]
                }
            }
            
            processPosition = (processPosition + hopSize) % ringBufferSize
            availableSamples -= hopSize
        }
    }
}

// MARK: - Audio EQ Manager

/// Manages the audio equalizer for video playback
@MainActor
class AudioEQManager: ObservableObject {
    // MARK: - Published Properties
    
    @Published var bands: [EQBand] = EQBand.defaultBands
    @Published var isEnabled: Bool = false {
        didSet {
            processorContext.isEnabled = isEnabled
            updateEQEnabled()
        }
    }
    @Published var selectedPreset: EQPreset? = EQPreset.presets.first
    @Published var globalGain: Float = 0 {
        didSet { syncProcessorContext() }
    }
    
    // MARK: - Processing Context
    
    let processorContext = EQProcessorContext()
    
    // MARK: - Private Properties
    
    private var currentPlayer: AVPlayer?
    private var currentPlayerItem: AVPlayerItem?
    
    // MARK: - Constants
    
    static let minGain: Float = -24.0
    static let maxGain: Float = 24.0
    
    // MARK: - Initialization
    
    init() {
        syncProcessorContext()
    }
    
    // MARK: - Public Methods
    
    /// Apply EQ settings to an AVPlayer
    func attachToPlayer(_ player: AVPlayer) {
        currentPlayer = player
        
        guard isEnabled else { return }
        
        Task {
            await applyEQToPlayer(player)
        }
    }
    
    /// Update a specific band's gain
    func setBandGain(bandId: Int, gain: Float) {
        guard bandId >= 0 && bandId < bands.count else { return }
        bands[bandId].gain = max(Self.minGain, min(gain, Self.maxGain))
        selectedPreset = nil
        syncProcessorContext()
    }
    
    /// Apply a preset
    func applyPreset(_ preset: EQPreset) {
        guard preset.gains.count == bands.count else { return }
        
        for (index, gain) in preset.gains.enumerated() {
            bands[index].gain = gain
        }
        selectedPreset = preset
        syncProcessorContext()
    }
    
    /// Reset all bands to flat
    func reset() {
        if let flatPreset = EQPreset.presets.first {
            applyPreset(flatPreset)
        }
    }
    
    /// Get the current gains as an array
    func getCurrentGains() -> [Float] {
        bands.map { $0.gain }
    }
    
    // MARK: - Private Methods
    
    private func syncProcessorContext() {
        processorContext.updateBands(bands, globalGain: globalGain)
    }
    
    private func updateEQEnabled() {
        if isEnabled {
            if let player = currentPlayer {
                Task {
                    await applyEQToPlayer(player)
                }
            }
        } else {
            removeEQFromPlayer()
        }
    }
    
    private func applyEQToPlayer(_ player: AVPlayer) async {
        guard let currentItem = player.currentItem else { return }
        
        // Load audio tracks asynchronously (Swift 6 compatible)
        do {
            let tracks = try await currentItem.asset.loadTracks(withMediaType: .audio)
            guard let audioTrack = tracks.first else { return }
            
            // Create audio mix with processing tap
            if let audioMix = createAudioMixWithEQ(for: audioTrack) {
                await MainActor.run {
                    currentItem.audioMix = audioMix
                    self.currentPlayerItem = currentItem
                }
            }
        } catch {
            print("Failed to load audio tracks: \(error)")
        }
    }
    
    private func removeEQFromPlayer() {
        currentPlayerItem?.audioMix = nil
        currentPlayerItem = nil
    }
    
    private func createAudioMixWithEQ(for track: AVAssetTrack) -> AVMutableAudioMix? {
        let audioMix = AVMutableAudioMix()
        let parameters = AVMutableAudioMixInputParameters(track: track)
        
        // Create audio processing tap with C-compatible callbacks (inline closures)
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: Unmanaged.passRetained(processorContext).toOpaque(),
            init: { (tap, clientInfo, tapStorageOut) in
                // Store processor context in tap storage
                tapStorageOut.pointee = clientInfo
            },
            finalize: { tap in
                // Release the retained processor context
                let storage = MTAudioProcessingTapGetStorage(tap)
                Unmanaged<EQProcessorContext>.fromOpaque(storage).release()
            },
            prepare: { (tap, maxFrames, processingFormat) in
                let format = processingFormat.pointee
                let storage = MTAudioProcessingTapGetStorage(tap)
                let context = Unmanaged<EQProcessorContext>.fromOpaque(storage).takeUnretainedValue()
                context.prepare(
                    sampleRate: Float(format.mSampleRate),
                    channelCount: Int(format.mChannelsPerFrame)
                )
            },
            unprepare: { tap in
                // No cleanup needed
            },
            process: { (tap, numberFrames, flags, bufferListInOut, numberFramesOut, flagsOut) in
                // Get source audio first
                var sourceFlags = MTAudioProcessingTapFlags()
                var sourceFrames: CMItemCount = 0
                
                let status = MTAudioProcessingTapGetSourceAudio(
                    tap,
                    numberFrames,
                    bufferListInOut,
                    &sourceFlags,
                    nil,
                    &sourceFrames
                )
                
                guard status == noErr else {
                    numberFramesOut.pointee = 0
                    return
                }
                
                // Get processor context and apply FFT-based EQ
                let storage = MTAudioProcessingTapGetStorage(tap)
                let context = Unmanaged<EQProcessorContext>.fromOpaque(storage).takeUnretainedValue()
                context.processBuffer(bufferListInOut, frameCount: Int(sourceFrames))
                
                numberFramesOut.pointee = sourceFrames
                flagsOut.pointee = sourceFlags
            }
        )
        
        var tap: MTAudioProcessingTap?
        let status = MTAudioProcessingTapCreate(
            kCFAllocatorDefault,
            &callbacks,
            kMTAudioProcessingTapCreationFlag_PostEffects,
            &tap
        )
        
        guard status == noErr, let audioTap = tap else {
            print("Failed to create audio processing tap: \(status)")
            return nil
        }
        
        parameters.audioTapProcessor = audioTap
        audioMix.inputParameters = [parameters]
        
        return audioMix
    }
}


