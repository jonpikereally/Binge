//
//  VideoSurface.swift
//  Binge
//
//  Puts VLC's video view into SwiftUI. The view belongs to PlayerController
//  and is reused for every file, so this wrapper only hands it over. On the
//  Mac it's VLC's own VLCVideoView; on the iPad VLC draws into a plain UIView.
//

import SwiftUI

#if os(macOS)
import VLCKit

/// The view VLC draws into.
typealias PlatformVideoView = VLCVideoView

struct VideoSurface: NSViewRepresentable {
    let videoView: VLCVideoView

    func makeNSView(context: Context) -> VLCVideoView { videoView }

    func updateNSView(_ nsView: VLCVideoView, context: Context) {}
}
#else
import UIKit

typealias PlatformVideoView = UIView

struct VideoSurface: UIViewRepresentable {
    let videoView: UIView

    func makeUIView(context: Context) -> UIView { videoView }

    func updateUIView(_ uiView: UIView, context: Context) {}
}
#endif
