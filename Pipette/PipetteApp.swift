//
//  PipetteApp.swift
//  Pipette
//
//  A native macOS video player application
//

import SwiftUI
import AVKit

@main
struct PipetteApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .windowStyle(.automatic)
        .windowToolbarStyle(.unified(showsTitle: true))
        .commands {
            // Replace default New Window command
            CommandGroup(replacing: .newItem) {
                Button("Open...") {
                    NotificationCenter.default.post(name: .openFile, object: nil)
                }
                .keyboardShortcut("o", modifiers: .command)
            }
            
            // Playback commands
            CommandMenu("Playback") {
                Button("Play/Pause") {
                    NotificationCenter.default.post(name: .togglePlayPause, object: nil)
                }
                .keyboardShortcut(.space, modifiers: [])
                
                Divider()
                
                Button("Skip Forward") {
                    NotificationCenter.default.post(name: .skipForward, object: nil)
                }
                .keyboardShortcut(.rightArrow, modifiers: .command)
                
                Button("Skip Backward") {
                    NotificationCenter.default.post(name: .skipBackward, object: nil)
                }
                .keyboardShortcut(.leftArrow, modifiers: .command)
                
                Divider()
                
                Button("Jump to Beginning") {
                    NotificationCenter.default.post(name: .jumpToBeginning, object: nil)
                }
                .keyboardShortcut(.leftArrow, modifiers: [.command, .option])
                
                Button("Jump to End") {
                    NotificationCenter.default.post(name: .jumpToEnd, object: nil)
                }
                .keyboardShortcut(.rightArrow, modifiers: [.command, .option])
                
                Divider()
                
                Button("Increase Volume") {
                    NotificationCenter.default.post(name: .increaseVolume, object: nil)
                }
                .keyboardShortcut(.upArrow, modifiers: .command)
                
                Button("Decrease Volume") {
                    NotificationCenter.default.post(name: .decreaseVolume, object: nil)
                }
                .keyboardShortcut(.downArrow, modifiers: .command)
                
                Button("Mute") {
                    NotificationCenter.default.post(name: .toggleMute, object: nil)
                }
                .keyboardShortcut("m", modifiers: [.command, .option])
                
                Divider()
                
                Button("Audio Equalizer...") {
                    NotificationCenter.default.post(name: .showEqualizer, object: nil)
                }
                .keyboardShortcut("e", modifiers: [.command, .option])
            }
            
            // View commands
            CommandGroup(after: .toolbar) {
                Button("Enter Picture in Picture") {
                    NotificationCenter.default.post(name: .togglePiP, object: nil)
                }
                .keyboardShortcut("p", modifiers: [.command, .control])
            }
        }
    }
}

// MARK: - App Delegate

class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Configure app appearance
        NSApp.appearance = NSAppearance(named: .darkAqua)
    }
    
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return true
    }
    
    func application(_ application: NSApplication, open urls: [URL]) {
        // Handle files opened via Finder or drag to dock icon
        if let url = urls.first {
            NotificationCenter.default.post(name: .openURL, object: url)
        }
    }
}

// MARK: - Notification Names

extension Notification.Name {
    static let openFile = Notification.Name("openFile")
    static let openURL = Notification.Name("openURL")
    static let togglePlayPause = Notification.Name("togglePlayPause")
    static let skipForward = Notification.Name("skipForward")
    static let skipBackward = Notification.Name("skipBackward")
    static let jumpToBeginning = Notification.Name("jumpToBeginning")
    static let jumpToEnd = Notification.Name("jumpToEnd")
    static let increaseVolume = Notification.Name("increaseVolume")
    static let decreaseVolume = Notification.Name("decreaseVolume")
    static let toggleMute = Notification.Name("toggleMute")
    static let togglePiP = Notification.Name("togglePiP")
    static let showEqualizer = Notification.Name("showEqualizer")
}
