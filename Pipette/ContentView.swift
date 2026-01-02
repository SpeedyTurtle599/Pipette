//
//  ContentView.swift
//  Pipette
//
//  A native macOS video player with Picture-in-Picture support
//

import SwiftUI
import AVKit
import UniformTypeIdentifiers

struct ContentView: View {
    @StateObject private var playerModel = VideoPlayerModel()
    @State private var isPiPActive = false
    @State private var isDropTargeted = false
    @State private var showingError = false
    @State private var showingEQ = false
    @State private var floatingWindowController: FloatingPlayerWindowController?
    
    var body: some View {
        mainContent
            .frame(minWidth: 640, minHeight: 400)
            .background(Color(nsColor: .windowBackgroundColor))
            .onDrop(of: [.fileURL], isTargeted: $isDropTargeted, perform: handleDrop)
            .alert("Error", isPresented: $showingError, actions: errorAlertActions, message: errorAlertMessage)
            .onChange(of: playerModel.error) { _, newError in
                showingError = newError != nil
            }
            .modifier(KeyboardShortcutsModifier(playerModel: playerModel))
            .toolbar { toolbarContent }
            .modifier(NotificationHandlersModifier(
                playerModel: playerModel,
                isPiPActive: $isPiPActive,
                openFilePicker: openFilePicker
            ))
            .onReceive(NotificationCenter.default.publisher(for: .exitFloatingPlayer)) { _ in
                floatingWindowController = nil
            }
            .onReceive(NotificationCenter.default.publisher(for: .showEqualizer)) { _ in
                showingEQ = true
            }
            .sheet(isPresented: $showingEQ) {
                EQModalView(eqManager: playerModel.eqManager)
                    .interactiveDismissDisabled(false)
            }
    }
    
    // MARK: - Main Content
    
    @ViewBuilder
    private var mainContent: some View {
        ZStack {
            if let player = playerModel.player {
                videoPlayerContent(player: player)
            } else {
                EmptyStateView(onOpenFile: openFilePicker)
            }
            
            if playerModel.isLoading {
                loadingOverlay
            }
            
            if isDropTargeted {
                DropZoneOverlay()
            }
        }
    }
    
    // MARK: - Alert Components
    
    @ViewBuilder
    private func errorAlertActions() -> some View {
        Button("OK", role: .cancel) {}
    }
    
    @ViewBuilder
    private func errorAlertMessage() -> some View {
        if let error = playerModel.error {
            Text(error.localizedDescription)
        }
    }
    
    // MARK: - Toolbar
    
    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            toolbarButtons
        }
    }
    
    // MARK: - View Components
    
    @ViewBuilder
    private func videoPlayerContent(player: AVPlayer) -> some View {
        // Use AVPlayerView with native floating controls (includes PiP button)
        VideoPlayerView(player: player, isPiPActive: $isPiPActive)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    
    private var loadingOverlay: some View {
        ZStack {
            Color.black.opacity(0.3)
            
            VStack(spacing: 16) {
                ProgressView()
                    .scaleEffect(1.5)
                    .progressViewStyle(.circular)
                
                Text("Loading video...")
                    .font(.headline)
                    .foregroundColor(.white)
            }
            .padding(32)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
        }
    }
    
    @ViewBuilder
    private var toolbarButtons: some View {
        Button(action: openFilePicker) {
            Label("Open", systemImage: "folder")
        }
        .help("Open Video File")
        
        if playerModel.player != nil {
            Button(action: { showingEQ = true }) {
                Label("Equalizer", systemImage: "slider.vertical.3")
            }
            .help("Audio Equalizer")
            
            Button(action: openFloatingPlayer) {
                Label("Mini Player", systemImage: "pip.enter")
            }
            .help("Open in Mini Player")
        }
    }
    
    // MARK: - Actions
    
    private func openFloatingPlayer() {
        // Close existing floating window if any
        floatingWindowController?.close()
        
        // Create and show new floating window
        let controller = FloatingPlayerWindowController(playerModel: playerModel)
        controller.showWindow(nil)
        floatingWindowController = controller
    }
    
    private func openFilePicker() {
        let panel = NSOpenPanel()
        panel.title = "Choose a Video File"
        panel.message = "Select a video file to play"
        panel.allowedContentTypes = [
            .mpeg4Movie,
            .quickTimeMovie,
            .movie,
            .avi,
            .mpeg,
            UTType(filenameExtension: "mkv") ?? .movie,
            UTType(filenameExtension: "webm") ?? .movie,
            UTType(filenameExtension: "m4v") ?? .mpeg4Movie
        ]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        
        if panel.runModal() == .OK, let url = panel.url {
            playerModel.loadVideo(from: url)
        }
    }
    
    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }
        
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, error in
            guard let data = item as? Data,
                  let url = URL(dataRepresentation: data, relativeTo: nil) else {
                return
            }
            
            let videoExtensions = ["mp4", "mov", "m4v", "avi", "mkv", "webm", "mpeg", "mpg"]
            if videoExtensions.contains(url.pathExtension.lowercased()) {
                Task { @MainActor in
                    playerModel.loadVideo(from: url)
                }
            }
        }
        
        return true
    }
    
    private func toggleFullScreen() {
        if let window = NSApp.keyWindow {
            window.toggleFullScreen(nil)
        }
    }
}

// MARK: - Keyboard Shortcuts Modifier

private struct KeyboardShortcutsModifier: ViewModifier {
    @ObservedObject var playerModel: VideoPlayerModel
    
    func body(content: Content) -> some View {
        content
            .focusable()
            .onKeyPress(.space) {
                playerModel.togglePlayPause()
                return .handled
            }
            .onKeyPress(.leftArrow) {
                playerModel.skipBackward(by: 5)
                return .handled
            }
            .onKeyPress(.rightArrow) {
                playerModel.skipForward(by: 5)
                return .handled
            }
    }
}

// MARK: - Notification Handlers Modifier

private struct NotificationHandlersModifier: ViewModifier {
    @ObservedObject var playerModel: VideoPlayerModel
    @Binding var isPiPActive: Bool
    let openFilePicker: () -> Void
    
    func body(content: Content) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: .openFile)) { _ in
                openFilePicker()
            }
            .onReceive(NotificationCenter.default.publisher(for: .openURL)) { notification in
                if let url = notification.object as? URL {
                    playerModel.loadVideo(from: url)
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .togglePlayPause)) { _ in
                playerModel.togglePlayPause()
            }
            .onReceive(NotificationCenter.default.publisher(for: .skipForward)) { _ in
                playerModel.skipForward()
            }
            .onReceive(NotificationCenter.default.publisher(for: .skipBackward)) { _ in
                playerModel.skipBackward()
            }
            .onReceive(NotificationCenter.default.publisher(for: .jumpToBeginning)) { _ in
                playerModel.jumpToBeginning()
            }
            .onReceive(NotificationCenter.default.publisher(for: .jumpToEnd)) { _ in
                playerModel.jumpToEnd()
            }
            .onReceive(NotificationCenter.default.publisher(for: .increaseVolume)) { _ in
                playerModel.setVolume(min(playerModel.volume + 0.1, 1.0))
            }
            .onReceive(NotificationCenter.default.publisher(for: .decreaseVolume)) { _ in
                playerModel.setVolume(max(playerModel.volume - 0.1, 0.0))
            }
            .onReceive(NotificationCenter.default.publisher(for: .toggleMute)) { _ in
                playerModel.toggleMute()
            }
            .onReceive(NotificationCenter.default.publisher(for: .togglePiP)) { _ in
                isPiPActive.toggle()
            }
    }
}

#Preview {
    ContentView()
}
