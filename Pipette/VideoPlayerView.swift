//
//  VideoPlayerView.swift
//  Pipette
//
//  A native AVKit-based video player view with Picture-in-Picture support
//

import SwiftUI
import AVKit
import AVFoundation

/// A SwiftUI wrapper for AVPlayerView that provides native macOS video playback
/// Uses AVPlayerView's built-in controls which include PiP support
struct VideoPlayerView: NSViewRepresentable {
    let player: AVPlayer
    @Binding var isPiPActive: Bool
    
    func makeNSView(context: Context) -> AVPlayerView {
        let playerView = AVPlayerView()
        playerView.player = player
        playerView.controlsStyle = .floating
        playerView.showsFullScreenToggleButton = true
        playerView.allowsPictureInPicturePlayback = true
        
        // Ensure proper layout
        playerView.translatesAutoresizingMaskIntoConstraints = false
        playerView.setContentHuggingPriority(.defaultLow, for: .horizontal)
        playerView.setContentHuggingPriority(.defaultLow, for: .vertical)
        
        return playerView
    }
    
    func updateNSView(_ nsView: AVPlayerView, context: Context) {
        if nsView.player !== player {
            nsView.player = player
        }
    }
    
    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }
    
    class Coordinator: NSObject {
        var parent: VideoPlayerView
        
        init(_ parent: VideoPlayerView) {
            self.parent = parent
        }
    }
}

/// A drop zone overlay that appears when dragging files
struct DropZoneOverlay: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16)
                .fill(.ultraThinMaterial)
            
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(style: StrokeStyle(lineWidth: 3, dash: [10]))
                .foregroundColor(.accentColor)
            
            VStack(spacing: 12) {
                Image(systemName: "arrow.down.doc.fill")
                    .font(.system(size: 48))
                    .foregroundColor(.accentColor)
                
                Text("Drop video file here")
                    .font(.title2)
                    .fontWeight(.medium)
                    .foregroundColor(.primary)
            }
        }
        .padding(24)
    }
}

/// Empty state view when no video is loaded
struct EmptyStateView: View {
    let onOpenFile: () -> Void
    
    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "play.rectangle.fill")
                .font(.system(size: 72))
                .foregroundColor(.secondary.opacity(0.5))
            
            Text("No Video Selected")
                .font(.title)
                .fontWeight(.semibold)
                .foregroundColor(.primary)
            
            Text("Open a video file to start playing")
                .font(.body)
                .foregroundColor(.secondary)
            
            Button(action: onOpenFile) {
                Label("Open Video", systemImage: "folder")
                    .font(.body.weight(.medium))
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            
            Text("Or drag and drop a video file")
                .font(.caption)
                .foregroundColor(.secondary.opacity(0.7))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}
