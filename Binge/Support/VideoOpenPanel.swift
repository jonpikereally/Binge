//
//  VideoOpenPanel.swift
//  Binge
//
//  The "Open Video…" file picker, limited to video files. On the iPad the
//  picker is SwiftUI's file importer (see Pickers.swift); the file types are
//  shared.
//

import UniformTypeIdentifiers
#if os(macOS)
import AppKit
#endif

enum VideoOpenPanel {
    /// Extensions VLC plays that the system doesn't always class as video.
    static let extraVideoExtensions = [
        "mkv", "avi", "webm", "flv", "wmv", "ts", "m2ts", "mts", "vob",
        "ogv", "divx", "xvid", "rmvb", "3gp", "mpg", "mpeg", "m4v", "mov", "mp4",
    ]

    static var allowedTypes: [UTType] {
        [.movie, .video, .audiovisualContent]
            + extraVideoExtensions.compactMap { UTType(filenameExtension: $0) }
    }

    #if os(macOS)
    /// Shows the picker and returns the chosen file, or nil if cancelled.
    @MainActor
    static func chooseVideo() -> URL? {
        let panel = NSOpenPanel()
        panel.title = "Open a Video"
        panel.prompt = "Play"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = allowedTypes
        return panel.runModal() == .OK ? panel.url : nil
    }
    #endif
}
