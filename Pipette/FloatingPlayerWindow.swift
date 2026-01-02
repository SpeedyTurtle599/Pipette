//
//  FloatingPlayerWindow.swift
//  Pipette
//
//  A custom floating video player window that provides PiP-like functionality
//  with full control over the UI and additional features like timeline scrubbing.
//

import SwiftUI
import AVKit
import AVFoundation

/// A custom floating window controller that provides PiP-like functionality
class FloatingPlayerWindowController: NSWindowController {
    private var playerModel: VideoPlayerModel
    
    init(playerModel: VideoPlayerModel) {
        self.playerModel = playerModel
        
        // Create a borderless, floating window
        let window = FloatingPlayerWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 225),
            styleMask: [.borderless, .resizable],
            backing: .buffered,
            defer: false
        )
        
        super.init(window: window)
        
        // Configure window properties
        window.level = .floating
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.isMovableByWindowBackground = true
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        
        // Set minimum and maximum sizes
        window.minSize = NSSize(width: 320, height: 180)
        window.maxSize = NSSize(width: 800, height: 450)
        
        // Position in bottom-right corner
        if let screen = NSScreen.main {
            let screenFrame = screen.visibleFrame
            let windowFrame = window.frame
            let newOrigin = NSPoint(
                x: screenFrame.maxX - windowFrame.width - 20,
                y: screenFrame.minY + 20
            )
            window.setFrameOrigin(newOrigin)
        }
        
        // Set the SwiftUI content
        let contentView = FloatingPlayerContentView(
            playerModel: playerModel,
            closeAction: { [weak self] in
                self?.close()
            },
            returnToAppAction: { [weak self] in
                self?.returnToMainWindow()
            }
        )
        
        window.contentView = NSHostingView(rootView: contentView)
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    private func returnToMainWindow() {
        // Post notification to return to main window
        NotificationCenter.default.post(name: .exitFloatingPlayer, object: nil)
        close()
    }
}

/// Custom NSWindow subclass for the floating player
class FloatingPlayerWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        // Allow the window to be positioned anywhere
        return frameRect
    }
}

/// The SwiftUI content view for the floating player
struct FloatingPlayerContentView: View {
    @ObservedObject var playerModel: VideoPlayerModel
    let closeAction: () -> Void
    let returnToAppAction: () -> Void
    
    @State private var isHovering = false
    @State private var isScrubbing = false
    @State private var controlsOpacity: Double = 1.0
    @State private var hideControlsTask: Task<Void, Never>?
    
    var body: some View {
        GeometryReader { geometry in
            ZStack {
                // Video content
                if let player = playerModel.player {
                    VideoPlayerLayer(player: player)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                
                // Controls overlay
                controlsOverlay
                    .opacity(controlsOpacity)
            }
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Color.white.opacity(0.2), lineWidth: 0.5)
            )
            .shadow(color: .black.opacity(0.5), radius: 20, x: 0, y: 10)
        }
        .onHover { hovering in
            isHovering = hovering
            if hovering {
                showControls()
            } else if !isScrubbing {
                scheduleHideControls()
            }
        }
        .onAppear {
            scheduleHideControls()
        }
    }
    
    private var controlsOverlay: some View {
        ZStack {
            // Gradient background for controls visibility
            VStack(spacing: 0) {
                // Top gradient
                LinearGradient(
                    colors: [.black.opacity(0.6), .clear],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 60)
                
                Spacer()
                
                // Bottom gradient
                LinearGradient(
                    colors: [.clear, .black.opacity(0.6)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 80)
            }
            
            // Control buttons
            VStack {
                // Top bar - Close and Return buttons
                HStack {
                    // Close button
                    FloatingControlButton(systemName: "xmark", size: 14) {
                        closeAction()
                    }
                    
                    Spacer()
                    
                    // Return to app button
                    FloatingControlButton(systemName: "pip.exit", size: 14) {
                        returnToAppAction()
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 12)
                
                Spacer()
                
                // Center playback controls
                HStack(spacing: 32) {
                    // Skip backward
                    FloatingControlButton(systemName: "gobackward.10", size: 20) {
                        playerModel.skipBackward()
                    }
                    
                    // Play/Pause
                    FloatingControlButton(
                        systemName: playerModel.isPlaying ? "pause.fill" : "play.fill",
                        size: 32
                    ) {
                        playerModel.togglePlayPause()
                    }
                    
                    // Skip forward
                    FloatingControlButton(systemName: "goforward.10", size: 20) {
                        playerModel.skipForward()
                    }
                }
                
                Spacer()
                
                // Bottom bar - Timeline scrubber
                VStack(spacing: 4) {
                    // Timeline slider
                    FloatingTimelineSlider(
                        currentTime: Binding(
                            get: { playerModel.currentTime },
                            set: { playerModel.seek(to: $0) }
                        ),
                        duration: playerModel.duration,
                        isScrubbing: $isScrubbing
                    )
                    
                    // Time labels
                    HStack {
                        Text(formatTime(playerModel.currentTime))
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                        
                        Spacer()
                        
                        Text("-\(formatTime(playerModel.duration - playerModel.currentTime))")
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                    }
                    .foregroundColor(.white.opacity(0.9))
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
            }
        }
    }
    
    private func showControls() {
        hideControlsTask?.cancel()
        withAnimation(.easeOut(duration: 0.2)) {
            controlsOpacity = 1.0
        }
    }
    
    private func scheduleHideControls() {
        hideControlsTask?.cancel()
        hideControlsTask = Task {
            try? await Task.sleep(for: .seconds(2.5))
            if !Task.isCancelled && !isHovering && !isScrubbing {
                await MainActor.run {
                    withAnimation(.easeOut(duration: 0.3)) {
                        controlsOpacity = 0.0
                    }
                }
            }
        }
    }
    
    private func formatTime(_ time: Double) -> String {
        guard time.isFinite && time >= 0 else { return "0:00" }
        let totalSeconds = Int(time)
        let minutes = totalSeconds / 60
        let seconds = totalSeconds % 60
        return String(format: "%d:%02d", minutes, seconds)
    }
}

/// A circular control button for the floating player
struct FloatingControlButton: View {
    let systemName: String
    let size: CGFloat
    let action: () -> Void
    
    @State private var isPressed = false
    
    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(.ultraThinMaterial)
                    .frame(width: size + 20, height: size + 20)
                
                Image(systemName: systemName)
                    .font(.system(size: size, weight: .semibold))
                    .foregroundColor(.white)
            }
        }
        .buttonStyle(.plain)
        .scaleEffect(isPressed ? 0.9 : 1.0)
        .animation(.easeInOut(duration: 0.1), value: isPressed)
        .onLongPressGesture(minimumDuration: .infinity, pressing: { pressing in
            isPressed = pressing
        }, perform: {})
    }
}

/// A custom timeline slider for the floating player
struct FloatingTimelineSlider: View {
    @Binding var currentTime: Double
    let duration: Double
    @Binding var isScrubbing: Bool
    
    @State private var isHovering = false
    
    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                // Track background
                Capsule()
                    .fill(.white.opacity(0.3))
                    .frame(height: isHovering || isScrubbing ? 6 : 4)
                
                // Progress fill
                Capsule()
                    .fill(.white)
                    .frame(
                        width: progressWidth(in: geometry),
                        height: isHovering || isScrubbing ? 6 : 4
                    )
                
                // Thumb indicator (visible when hovering or scrubbing)
                if isHovering || isScrubbing {
                    Circle()
                        .fill(.white)
                        .frame(width: 14, height: 14)
                        .shadow(color: .black.opacity(0.3), radius: 2, x: 0, y: 1)
                        .offset(x: thumbOffset(in: geometry))
                }
            }
            .frame(height: 20)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        isScrubbing = true
                        let newTime = timeForLocation(gesture.location.x, in: geometry)
                        currentTime = max(0, min(newTime, duration))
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
        .frame(height: 20)
    }
    
    private func progressWidth(in geometry: GeometryProxy) -> CGFloat {
        guard duration > 0 else { return 0 }
        let fraction = currentTime / duration
        return max(0, geometry.size.width * CGFloat(fraction))
    }
    
    private func thumbOffset(in geometry: GeometryProxy) -> CGFloat {
        guard duration > 0 else { return 0 }
        let fraction = currentTime / duration
        return max(0, geometry.size.width * CGFloat(fraction) - 7)
    }
    
    private func timeForLocation(_ x: CGFloat, in geometry: GeometryProxy) -> Double {
        let fraction = Double(x / geometry.size.width)
        return fraction * duration
    }
}

/// A simple AVPlayerLayer wrapper for the floating player
struct VideoPlayerLayer: NSViewRepresentable {
    let player: AVPlayer
    
    func makeNSView(context: Context) -> NSView {
        let view = AVPlayerLayerView()
        view.player = player
        return view
    }
    
    func updateNSView(_ nsView: NSView, context: Context) {
        if let view = nsView as? AVPlayerLayerView {
            view.player = player
        }
    }
}

/// NSView subclass that hosts an AVPlayerLayer
class AVPlayerLayerView: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }
    
    required init?(coder: NSCoder) {
        super.init(coder: coder)
        wantsLayer = true
    }
    
    var player: AVPlayer? {
        get { playerLayer.player }
        set { playerLayer.player = newValue }
    }
    
    private var playerLayer: AVPlayerLayer {
        layer as! AVPlayerLayer
    }
    
    override func makeBackingLayer() -> CALayer {
        let layer = AVPlayerLayer()
        layer.videoGravity = .resizeAspect
        return layer
    }
}

// MARK: - Notification for returning from floating player

extension Notification.Name {
    static let exitFloatingPlayer = Notification.Name("exitFloatingPlayer")
}
