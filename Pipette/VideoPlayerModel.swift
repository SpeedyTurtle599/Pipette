//
//  VideoPlayerModel.swift
//  Pipette
//
//  The view model that manages video playback state and AVPlayer interactions
//

import Foundation
import AVFoundation
import Combine

/// Observable model that manages video playback state
@MainActor
class VideoPlayerModel: ObservableObject {
    // MARK: - Published Properties
    
    @Published var player: AVPlayer?
    @Published var isPlaying = false
    @Published var currentTime: Double = 0
    @Published var duration: Double = 0
    @Published var volume: Float = 1.0
    @Published var isMuted = false
    @Published var isLoading = false
    @Published var currentVideoURL: URL?
    @Published var videoTitle: String = "Pipette"
    @Published var error: VideoPlayerError?
    
    // MARK: - Audio EQ
    
    let eqManager = AudioEQManager()
    
    // MARK: - Private Properties
    
    private var timeObserver: Any?
    private var cancellables = Set<AnyCancellable>()
    
    // MARK: - Initialization
    
    init() {
        setupVolumeObserver()
    }
    
    // MARK: - Public Methods
    
    /// Clean up resources
    func cleanup() {
        if let observer = timeObserver, let player = player {
            player.removeTimeObserver(observer)
            timeObserver = nil
        }
    }
    
    /// Load a video from the given URL
    func loadVideo(from url: URL) {
        // Clean up previous player
        cleanupPlayer()
        
        isLoading = true
        error = nil
        currentVideoURL = url
        videoTitle = url.deletingPathExtension().lastPathComponent
        
        // Start accessing security-scoped resource if needed
        let accessing = url.startAccessingSecurityScopedResource()
        
        let asset = AVURLAsset(url: url)
        let playerItem = AVPlayerItem(asset: asset)
        
        // Observe player item status
        playerItem.publisher(for: \.status)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                guard let self = self else { return }
                
                switch status {
                case .readyToPlay:
                    self.isLoading = false
                    self.duration = playerItem.duration.seconds.isFinite ? playerItem.duration.seconds : 0
                case .failed:
                    self.isLoading = false
                    self.error = .loadingFailed(playerItem.error?.localizedDescription ?? "Unknown error")
                    if accessing {
                        url.stopAccessingSecurityScopedResource()
                    }
                default:
                    break
                }
            }
            .store(in: &cancellables)
        
        // Create player
        let newPlayer = AVPlayer(playerItem: playerItem)
        newPlayer.volume = volume
        newPlayer.isMuted = isMuted
        
        // Add time observer with proper Swift 6 concurrency handling
        let interval = CMTime(seconds: 0.1, preferredTimescale: CMTimeScale(NSEC_PER_SEC))
        timeObserver = newPlayer.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                if !time.seconds.isNaN {
                    self.currentTime = time.seconds
                }
            }
        }
        
        // Observe playback status
        newPlayer.publisher(for: \.timeControlStatus)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                self?.isPlaying = status == .playing
            }
            .store(in: &cancellables)
        
        // Observe when video ends
        NotificationCenter.default.publisher(for: .AVPlayerItemDidPlayToEndTime, object: playerItem)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.isPlaying = false
            }
            .store(in: &cancellables)
        
        player = newPlayer
        
        // Attach EQ manager to the new player
        eqManager.attachToPlayer(newPlayer)
    }
    
    /// Toggle between play and pause
    func togglePlayPause() {
        guard let player = player else { return }
        
        if isPlaying {
            player.pause()
        } else {
            // If at the end, restart from beginning
            if currentTime >= duration - 0.5 {
                seek(to: 0)
            }
            player.play()
        }
    }
    
    /// Play the video
    func play() {
        player?.play()
    }
    
    /// Pause the video
    func pause() {
        player?.pause()
    }
    
    /// Seek to a specific time
    func seek(to time: Double) {
        let cmTime = CMTime(seconds: time, preferredTimescale: CMTimeScale(NSEC_PER_SEC))
        player?.seek(to: cmTime, toleranceBefore: .zero, toleranceAfter: .zero)
    }
    
    /// Skip forward by the given seconds
    func skipForward(by seconds: Double = 10) {
        let newTime = min(currentTime + seconds, duration)
        seek(to: newTime)
    }
    
    /// Skip backward by the given seconds
    func skipBackward(by seconds: Double = 10) {
        let newTime = max(currentTime - seconds, 0)
        seek(to: newTime)
    }
    
    /// Set the volume level
    func setVolume(_ volume: Float) {
        self.volume = volume
        player?.volume = volume
        if volume > 0 && isMuted {
            isMuted = false
            player?.isMuted = false
        }
    }
    
    /// Toggle mute state
    func toggleMute() {
        isMuted.toggle()
        player?.isMuted = isMuted
    }
    
    /// Step forward one frame
    func stepForward() {
        player?.currentItem?.step(byCount: 1)
    }
    
    /// Step backward one frame
    func stepBackward() {
        player?.currentItem?.step(byCount: -1)
    }
    
    /// Jump to the beginning of the video
    func jumpToBeginning() {
        seek(to: 0)
    }
    
    /// Jump to the end of the video
    func jumpToEnd() {
        seek(to: max(duration - 0.1, 0))
    }
    
    // MARK: - Private Methods
    
    private func setupVolumeObserver() {
        $volume
            .dropFirst()
            .sink { [weak self] newVolume in
                self?.player?.volume = newVolume
            }
            .store(in: &cancellables)
    }
    
    private func cleanupPlayer() {
        if let observer = timeObserver, let player = player {
            player.removeTimeObserver(observer)
            timeObserver = nil
        }
        
        if let url = currentVideoURL {
            url.stopAccessingSecurityScopedResource()
        }
        
        cancellables.removeAll()
        setupVolumeObserver()
        
        player?.pause()
        player = nil
        currentTime = 0
        duration = 0
        isPlaying = false
    }
}

// MARK: - Error Types

enum VideoPlayerError: LocalizedError, Equatable {
    case loadingFailed(String)
    case unsupportedFormat
    case fileNotFound
    
    var errorDescription: String? {
        switch self {
        case .loadingFailed(let message):
            return "Failed to load video: \(message)"
        case .unsupportedFormat:
            return "This video format is not supported"
        case .fileNotFound:
            return "The video file could not be found"
        }
    }
}
