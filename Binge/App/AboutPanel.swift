// Mac only: the iPad app (BingeiPad/) leaves this file out.
#if os(macOS)
//
//  AboutPanel.swift
//  Binge
//
//  Binge → About Binge. Uses the standard macOS About panel and fills in the
//  build number, build date/time and commit, all stamped at build time.
//

import AppKit

enum AboutPanel {
    @MainActor
    static func show() {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineSpacing = 2

        let creditsText = """
        Built \(AppInfo.buildDate)
        Commit \(AppInfo.commit)\(BuildInfo.hasUncommittedChanges ? "  (+ = uncommitted changes)" : "")
        Playback by VLCKit \(AppInfo.vlcKitVersion) · libVLC \(AppInfo.libVLCVersion)
        """
        let credits = NSAttributedString(string: creditsText, attributes: [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
            .foregroundColor: NSColor.secondaryLabelColor,
            .paragraphStyle: paragraph,
        ])

        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: AppInfo.name,
            // macOS shows these two as "Version 0.1 (Build 3)".
            .applicationVersion: AppInfo.version,
            .version: "Build \(AppInfo.buildNumber)",
            .credits: credits,
        ])
        NSApp.activate()
    }
}
#endif
