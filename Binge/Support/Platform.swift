//
//  Platform.swift
//  Binge
//
//  The few things that differ between the Mac app and the iPad app, behind
//  one name each, so the shared views don't need #if everywhere.
//

import SwiftUI
#if os(macOS)
import AppKit
/// A decoded picture: NSImage on the Mac, UIImage on the iPad.
typealias PlatformImage = NSImage
#else
import UIKit
typealias PlatformImage = UIImage
#endif

extension PlatformImage {
    /// The picture at its own size in pixels.
    static func make(_ decoded: DecodedImage) -> PlatformImage {
        #if os(macOS)
        NSImage(cgImage: decoded.cgImage, size: .zero)
        #else
        UIImage(cgImage: decoded.cgImage)
        #endif
    }
}

extension Image {
    init(platformImage image: PlatformImage) {
        #if os(macOS)
        self.init(nsImage: image)
        #else
        self.init(uiImage: image)
        #endif
    }
}

enum Clipboard {
    /// Puts plain text on the clipboard.
    @MainActor
    static func copy(_ text: String) {
        #if os(macOS)
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        #else
        UIPasteboard.general.string = text
        #endif
    }
}

enum Platform {
    /// "macOS" or "iPadOS", for error details.
    static var systemName: String {
        #if os(macOS)
        "macOS"
        #else
        "iPadOS"
        #endif
    }

    /// The device Binge runs on, for messages: "Mac" or "iPad".
    static var deviceName: String {
        #if os(macOS)
        "Mac"
        #else
        "iPad"
        #endif
    }
}

extension View {
    /// A button that looks like a link: the Mac's link style, a plain tinted
    /// button on the iPad (which has no link style).
    func linkButtonStyle() -> some View {
        #if os(macOS)
        buttonStyle(.link)
        #else
        buttonStyle(.borderless)
        #endif
    }
}
