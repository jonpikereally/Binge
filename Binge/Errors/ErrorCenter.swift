//
//  ErrorCenter.swift
//  Binge
//
//  How errors reach the user: code that hits a problem calls
//  `errors.report(...)`; the main window shows the current error in an
//  ErrorSheet, and every error is also written to ~/Library/Logs/Binge/Binge.log.
//

import Foundation
import Observation

/// One occurrence of an error: which code, plus the specifics (file path, VLC's message…).
struct BingeError: Identifiable, Error, Sendable {
    let id = UUID()
    let code: ErrorCode
    /// Specifics for this occurrence, e.g. the file path. Shown under "Details".
    let detail: String
    let date: Date

    init(_ code: ErrorCode, detail: String = "", date: Date = .now) {
        self.code = code
        self.detail = detail
        self.date = date
    }

    /// Everything someone (or an AI assistant) needs to diagnose the problem.
    var copyableDetails: String {
        """
        Binge error \(code.rawValue): \(code.title)
        Details: \(detail.isEmpty ? "(none)" : detail)
        What it means: \(code.meaning)
        What to try: \(code.fix)
        When: \(date.formatted(.iso8601))
        App: \(AppInfo.summary)
        Playback engine: VLCKit \(AppInfo.vlcKitVersion), libVLC \(AppInfo.libVLCVersion)
        \(Platform.systemName): \(ProcessInfo.processInfo.operatingSystemVersionString)
        Full list of codes: \(ErrorHelp.publicListURL.absoluteString) (plain text for AI assistants: \(ErrorHelp.plainTextListURL.absoluteString)), or Help → Binge Error List in the app (Settings → Help on the iPad)
        """
    }
}

@MainActor
@Observable
final class ErrorCenter {
    /// The error the main window is showing, if any.
    var current: BingeError?
    /// The code the Error List window should scroll to and highlight.
    var highlightedCode: ErrorCode?

    /// Off in tests, so test runs don't fill the real log with deliberate errors.
    @ObservationIgnored private let writesLog: Bool

    init(writesLog: Bool = true) {
        self.writesLog = writesLog
    }

    func report(_ error: BingeError) {
        if writesLog { ErrorLog.write(error) }
        current = error
    }

    func report(_ code: ErrorCode, detail: String = "") {
        report(BingeError(code, detail: detail))
    }

    /// Writes an error to the log without showing it, for problems shown
    /// somewhere quieter (artwork problems appear in Settings → Artwork).
    func log(_ error: BingeError) {
        if writesLog { ErrorLog.write(error) }
    }

    /// Opens the error sheet for an error that's already logged (a Details button).
    func show(_ error: BingeError) {
        current = error
    }
}

/// Appends one line per error to ~/Library/Logs/Binge/Binge.log (viewable in Console.app).
enum ErrorLog {
    static var fileURL: URL {
        URL.libraryDirectory.appending(path: "Logs/Binge/Binge.log")
    }

    static func write(_ error: BingeError) {
        let detail = error.detail.replacingOccurrences(of: "\n", with: " | ")
        let line = "\(error.date.formatted(.iso8601)) \(error.code.rawValue) \(error.code.title) — \(detail)\n"
        do {
            let folder = fileURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            if let handle = try? FileHandle(forWritingTo: fileURL) {
                defer { try? handle.close() }
                try handle.seekToEnd()
                try handle.write(contentsOf: Data(line.utf8))
            } else {
                try Data(line.utf8).write(to: fileURL)
            }
        } catch {
            // The log is a convenience. Failing to write it must never cause another
            // error report (that could loop), so it's deliberately ignored.
        }
    }
}
