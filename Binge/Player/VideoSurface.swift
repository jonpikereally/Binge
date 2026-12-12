//
//  VideoSurface.swift
//  Binge
//
//  Puts VLC's video view into SwiftUI. The view belongs to PlayerController
//  and is reused for every file. On the Mac it's VLC's own VLCVideoView; on
//  the iPad VLC draws into a plain UIView.
//
//  Each surface is a plain container that takes the video view in when it
//  appears. The full player and the mini player each have one, and the video
//  moves between them: the one that goes away only takes its empty container
//  with it, never the video.
//

import SwiftUI

#if os(macOS)
import VLCKit

/// The view VLC draws into.
typealias PlatformVideoView = VLCVideoView

struct VideoSurface: NSViewRepresentable {
    let videoView: VLCVideoView

    func makeNSView(context: Context) -> NSView {
        let container = NSView(frame: videoView.frame)
        videoView.frame = container.bounds
        videoView.autoresizingMask = [.width, .height]
        container.addSubview(videoView)
        return container
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}
#else
import UIKit

typealias PlatformVideoView = UIView

struct VideoSurface: UIViewRepresentable {
    let videoView: UIView

    func makeUIView(context: Context) -> UIView {
        let container = UIView(frame: videoView.frame)
        videoView.frame = container.bounds
        videoView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        container.addSubview(videoView)
        return container
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}
#endif
