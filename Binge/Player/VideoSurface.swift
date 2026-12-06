//
//  VideoSurface.swift
//  Binge
//
//  Puts VLC's video view into SwiftUI. The view belongs to PlayerController
//  and is reused for every file, so this wrapper only hands it over.
//

import SwiftUI
import VLCKit

struct VideoSurface: NSViewRepresentable {
    let videoView: VLCVideoView

    func makeNSView(context: Context) -> VLCVideoView { videoView }

    func updateNSView(_ nsView: VLCVideoView, context: Context) {}
}
