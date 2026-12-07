//
//  Pickers.swift
//  Binge
//
//  "Add Folder…" and "Play a video…" buttons that work on both the Mac and
//  the iPad. The Mac shows its own open panel; the iPad shows the Files
//  picker, then keeps Binge's permission to read what you chose (see
//  FolderAccess), because iPadOS only lets an app into folders you pick.
//

import SwiftUI
import UniformTypeIdentifiers

/// A button that asks for a folder and hands it to `onPick`.
struct AddFolderButton<Label: View>: View {
    var onPick: (URL) -> Void
    @ViewBuilder var label: () -> Label

    #if os(iOS)
    @State private var isPicking = false
    #endif

    var body: some View {
        #if os(macOS)
        Button {
            if let url = FolderOpenPanel.chooseFolder() { onPick(url) }
        } label: {
            label()
        }
        #else
        Button {
            isPicking = true
        } label: {
            label()
        }
        .fileImporter(isPresented: $isPicking, allowedContentTypes: [.folder]) { result in
            guard case .success(let url) = result else { return }
            onPick(FolderAccess.remember(url))
        }
        #endif
    }
}

/// A button that asks for one video file and hands it to `onPick`.
struct OpenVideoButton<Label: View>: View {
    var onPick: (URL) -> Void
    @ViewBuilder var label: () -> Label

    #if os(iOS)
    @State private var isPicking = false
    #endif

    var body: some View {
        #if os(macOS)
        Button {
            if let url = VideoOpenPanel.chooseVideo() { onPick(url) }
        } label: {
            label()
        }
        #else
        Button {
            isPicking = true
        } label: {
            label()
        }
        .fileImporter(isPresented: $isPicking, allowedContentTypes: VideoOpenPanel.allowedTypes) { result in
            guard case .success(let url) = result else { return }
            // Keep reading it until Binge quits: VLC opens it after this returns.
            _ = url.startAccessingSecurityScopedResource()
            onPick(url)
        }
        #endif
    }
}
