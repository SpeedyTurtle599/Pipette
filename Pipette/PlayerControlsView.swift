//
//  PlayerControlsView.swift
//  Pipette
//
//  Custom playback controls with native macOS styling
//

import SwiftUI
import AVFoundation

/// A custom playback controls bar with native Apple styling
struct PlayerControlsView: View {
    @ObservedObject var playerModel: VideoPlayerModel
    @Binding var isPiPActive: Bool
    
    @State private var isHovering = false
    @State private var isScrubbing = false
    
    var body: some View {
        VStack(spacing: 8) {
            // Progress bar
            ProgressSlider(
                value: Binding(
                    get: { playerModel.currentTime },
                    set: { playerModel.seek(to: $0) }
                ),
                range: 0...max(playerModel.duration, 0.01),
                isScrubbing: $isScrubbing
            )
            .frame(height: 20)
            
            HStack(spacing: 16) {
                // Time display
                Text(formatTime(playerModel.currentTime))
                    .font(.system(.caption, design: .monospaced))
                    .foregroundColor(.secondary)
                    .frame(width: 60, alignment: .leading)
                
                Spacer()
                
                // Playback controls
                HStack(spacing: 20) {
                    // Skip backward
                    Button(action: { playerModel.skipBackward() }) {
                        Image(systemName: "gobackward.10")
                            .font(.system(size: 16, weight: .medium))
                    }
                    .buttonStyle(.plain)
                    .foregroundColor(.primary)
                    .help("Skip Back 10 Seconds")
                    
                    // Play/Pause
                    Button(action: { playerModel.togglePlayPause() }) {
                        Image(systemName: playerModel.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 24, weight: .medium))
                            .frame(width: 32, height: 32)
                    }
                    .buttonStyle(.plain)
                    .foregroundColor(.primary)
                    .help(playerModel.isPlaying ? "Pause" : "Play")
                    
                    // Skip forward
                    Button(action: { playerModel.skipForward() }) {
                        Image(systemName: "goforward.10")
                            .font(.system(size: 16, weight: .medium))
                    }
                    .buttonStyle(.plain)
                    .foregroundColor(.primary)
                    .help("Skip Forward 10 Seconds")
                }
                
                Spacer()
                
                // Right side controls - Volume only
                // Note: PiP is available via the native AVPlayerView floating controls
                VolumeControl(volume: Binding(
                    get: { playerModel.volume },
                    set: { playerModel.setVolume($0) }
                ), isMuted: playerModel.isMuted) {
                    playerModel.toggleMute()
                }
                
                // Duration display
                Text(formatTime(playerModel.duration))
                    .font(.system(.caption, design: .monospaced))
                    .foregroundColor(.secondary)
                    .frame(width: 60, alignment: .trailing)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.ultraThinMaterial)
    }
    
    private func formatTime(_ time: Double) -> String {
        guard time.isFinite && time >= 0 else { return "0:00" }
        
        let totalSeconds = Int(time)
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let seconds = totalSeconds % 60
        
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        } else {
            return String(format: "%d:%02d", minutes, seconds)
        }
    }
}

/// A custom slider for video progress scrubbing
struct ProgressSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    @Binding var isScrubbing: Bool
    
    @State private var isHovering = false
    
    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                // Track background
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color.primary.opacity(0.15))
                    .frame(height: isHovering ? 6 : 4)
                
                // Progress fill
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color.accentColor)
                    .frame(width: progressWidth(in: geometry), height: isHovering ? 6 : 4)
                
                // Thumb (only visible when hovering)
                if isHovering || isScrubbing {
                    Circle()
                        .fill(Color.white)
                        .shadow(color: .black.opacity(0.2), radius: 2, x: 0, y: 1)
                        .frame(width: 14, height: 14)
                        .offset(x: thumbOffset(in: geometry))
                }
            }
            .frame(height: geometry.size.height)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        isScrubbing = true
                        let newValue = valueForLocation(gesture.location.x, in: geometry)
                        value = min(max(newValue, range.lowerBound), range.upperBound)
                    }
                    .onEnded { _ in
                        isScrubbing = false
                    }
            )
            .onHover { hovering in
                withAnimation(.easeInOut(duration: 0.15)) {
                    isHovering = hovering
                }
            }
        }
    }
    
    private func progressWidth(in geometry: GeometryProxy) -> CGFloat {
        let fraction = (value - range.lowerBound) / (range.upperBound - range.lowerBound)
        return max(0, geometry.size.width * CGFloat(fraction))
    }
    
    private func thumbOffset(in geometry: GeometryProxy) -> CGFloat {
        let fraction = (value - range.lowerBound) / (range.upperBound - range.lowerBound)
        return max(0, geometry.size.width * CGFloat(fraction) - 7)
    }
    
    private func valueForLocation(_ x: CGFloat, in geometry: GeometryProxy) -> Double {
        let fraction = Double(x / geometry.size.width)
        return range.lowerBound + fraction * (range.upperBound - range.lowerBound)
    }
}

/// A compact volume control with hover expansion
struct VolumeControl: View {
    @Binding var volume: Float
    let isMuted: Bool
    let toggleMute: () -> Void
    
    @State private var isExpanded = false
    
    var body: some View {
        HStack(spacing: 8) {
            Button(action: toggleMute) {
                Image(systemName: volumeIcon)
                    .font(.system(size: 14, weight: .medium))
            }
            .buttonStyle(.plain)
            .foregroundColor(isMuted ? .secondary : .primary)
            .help(isMuted ? "Unmute" : "Mute")
            
            if isExpanded {
                Slider(value: $volume, in: 0...1)
                    .frame(width: 80)
                    .transition(.asymmetric(
                        insertion: .move(edge: .leading).combined(with: .opacity),
                        removal: .move(edge: .leading).combined(with: .opacity)
                    ))
            }
        }
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.2)) {
                isExpanded = hovering
            }
        }
    }
    
    private var volumeIcon: String {
        if isMuted || volume == 0 {
            return "speaker.slash.fill"
        } else if volume < 0.33 {
            return "speaker.wave.1.fill"
        } else if volume < 0.66 {
            return "speaker.wave.2.fill"
        } else {
            return "speaker.wave.3.fill"
        }
    }
}
