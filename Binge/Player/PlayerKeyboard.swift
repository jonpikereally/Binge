// Mac only: the iPad app (BingeiPad/) leaves this file out.
#if os(macOS)
//
//  PlayerKeyboard.swift
//  Binge
//
//  Player keyboard shortcuts. A local key monitor sees key presses before
//  any view does, so the shortcuts work no matter what has focus. Keys typed
//  into text fields and anything with ⌘, ⌃ or ⌥ are left alone.
//
//    Space        play / pause
//    ← / →        back / forward 10 seconds
//    ↓ / ↑        back / forward 60 seconds
//    F            full screen on / off
//    Esc          leave full screen
//    M            mute / unmute
//

import AppKit

@MainActor
enum PlayerKeyboard {
    private enum KeyCode {
        static let space: UInt16 = 49
        static let escape: UInt16 = 53
        static let left: UInt16 = 123
        static let right: UInt16 = 124
        static let down: UInt16 = 125
        static let up: UInt16 = 126
    }

    /// Starts listening. Keep the returned token and pass it to `stop` later.
    /// `onHandled` runs after each shortcut, so the player can show its
    /// controls and you can see what the key did.
    static func start(player: PlayerController, onHandled: @escaping @MainActor () -> Void) -> Any? {
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard handle(event, player: player) else { return event }
            onHandled()
            return nil
        }
    }

    static func stop(_ token: Any?) {
        if let token { NSEvent.removeMonitor(token) }
    }

    /// Returns true if the key was used (and so shouldn't go anywhere else).
    private static func handle(_ event: NSEvent, player: PlayerController) -> Bool {
        // Only the window showing the video.
        guard let window = event.window, window === player.videoView.window else { return false }
        // Leave menu shortcuts and text fields alone.
        guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return false }
        if window.firstResponder is NSText { return false }

        switch event.keyCode {
        case KeyCode.space: player.togglePlayPause()
        case KeyCode.left: player.skip(seconds: -10)
        case KeyCode.right: player.skip(seconds: 10)
        case KeyCode.down: player.skip(seconds: -60)
        case KeyCode.up: player.skip(seconds: 60)
        case KeyCode.escape:
            guard window.styleMask.contains(.fullScreen) else { return false }
            window.toggleFullScreen(nil)
        default:
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "f": window.toggleFullScreen(nil)
            case "m": player.toggleMute()
            default: return false
            }
        }
        return true
    }
}
#endif
