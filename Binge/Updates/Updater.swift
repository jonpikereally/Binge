// Mac only: the iPad app (BingeiPad/) leaves this file out.
#if os(macOS)
//
//  Updater.swift
//  Binge
//
//  Check for Updates, the same way as Jon's other apps. Binge reads
//  updates/latest.json from its GitHub repo 5 seconds after launch and every
//  6 hours. When a newer version is out, Binge → Check for Updates… becomes
//  "⬆︎ Install Update to vX…" and the Dock icon gets a ↑ badge.
//
//  Installing downloads the zip, checks it really is the Binge version the
//  feed announced, and hands over to a small script. The script waits for
//  Binge to quit, swaps the app (putting the old one back if that fails),
//  and opens the new one.
//
//  Every failure has a BG-7xx code. Checks that run by themselves only log
//  a failure (Binge may just be offline); a check you ask for shows it.
//

import AppKit
import Foundation
import Observation

/// latest.json: {"version": "1.1", "url": "https://…/Binge-1.1.zip", "notes": "What changed"}.
/// `url` may be absolute or relative to latest.json's own address.
struct UpdateManifest: Decodable, Equatable, Sendable {
    let version: String
    let url: String
    let notes: String?
}

/// A read or a tool that failed; turned into the right BG-7xx code by the step that hit it.
private struct StepFailure: LocalizedError {
    let detail: String
    var httpStatus: Int?
    var errorDescription: String? { detail }
}

@MainActor
@Observable
final class Updater {
    /// Where every copy of Binge looks for new versions.
    nonisolated static let builtInFeed = "https://raw.githubusercontent.com/jonpikereally/Binge/main/updates/latest.json"
    nonisolated static let repositoryURL = URL(string: "https://github.com/jonpikereally/Binge")!
    /// UserDefaults key for Binge → Update Source….
    nonisolated static let feedKey = "updateFeed"

    /// The newer version the latest check found, if any.
    private(set) var available: UpdateManifest?
    private(set) var isChecking = false
    private(set) var isInstalling = false

    @ObservationIgnored let currentVersion: String
    @ObservationIgnored private let errors: ErrorCenter
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let session: URLSession
    @ObservationIgnored private let showsDockBadge: Bool
    @ObservationIgnored private var timer: Timer?

    init(errors: ErrorCenter, defaults: UserDefaults = .standard, currentVersion: String = AppInfo.version,
         session: URLSession = .shared, showsDockBadge: Bool = true) {
        self.errors = errors
        self.defaults = defaults
        self.currentVersion = currentVersion
        self.session = session
        self.showsDockBadge = showsDockBadge
    }

    // MARK: Update source

    /// What's set in Binge → Update Source…, or nil to use the built-in feed.
    var customFeed: String? {
        get {
            let text = defaults.string(forKey: Self.feedKey)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return text.isEmpty ? nil : text
        }
        set {
            let text = newValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            defaults.set(text.isEmpty ? nil : text, forKey: Self.feedKey)
        }
    }

    var feed: String { customFeed ?? Self.builtInFeed }

    /// A web address, a file:// address, or a file path (/… or ~/…).
    nonisolated static func url(from text: String) -> URL? {
        if text.hasPrefix("http://") || text.hasPrefix("https://") || text.hasPrefix("file://") {
            return URL(string: text)
        }
        guard text.hasPrefix("/") || text.hasPrefix("~") else { return nil }
        return URL(fileURLWithPath: (text as NSString).expandingTildeInPath)
    }

    /// Compares dotted version numbers numerically: 1.10 is newer than 1.9.
    nonisolated static func isNewer(_ a: String, than b: String) -> Bool {
        let pa = a.split(separator: ".").map { Int($0) ?? 0 }
        let pb = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(pa.count, pb.count) {
            let x = i < pa.count ? pa[i] : 0
            let y = i < pb.count ? pb[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    // MARK: Checking

    /// A quiet check 5 seconds after launch and every 6 hours after that.
    func startAutomaticChecks() {
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            await self?.checkQuietly()
        }
        let timer = Timer(timeInterval: 6 * 3600, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.checkQuietly() }
        }
        timer.tolerance = 60
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// Checks that run by themselves only log a failure: Binge may just be offline.
    private func checkQuietly() async {
        do { try await check() } catch { errors.log(Self.bingeError(error)) }
    }

    /// Reads the feed. Returns the newer version, or nil when Binge is up to date.
    /// Throws a BingeError.
    @discardableResult
    func check() async throws -> UpdateManifest? {
        isChecking = true
        defer { isChecking = false }
        let manifest = try await Self.fetchManifest(feed: feed, session: session)
        let newer = Self.isNewer(manifest.version, than: currentVersion) ? manifest : nil
        setAvailable(newer)
        return newer
    }

    private func setAvailable(_ manifest: UpdateManifest?) {
        available = manifest
        if showsDockBadge { NSApp?.dockTile.badgeLabel = manifest == nil ? nil : "↑" }
    }

    nonisolated static func fetchManifest(feed: String, session: URLSession) async throws -> UpdateManifest {
        guard !feed.isEmpty else { throw BingeError(.noUpdateSource) }
        guard let feedURL = url(from: feed) else { throw BingeError(.badUpdateSource, detail: feed) }
        let data: Data
        do {
            data = try await read(feedURL, session: session)
        } catch {
            let status = (error as? StepFailure)?.httpStatus
            throw BingeError(status == nil ? .updateSourceUnreachable : .updateServerError,
                             detail: "\(feedURL.absoluteString) — \(error.localizedDescription)")
        }
        do {
            return try JSONDecoder().decode(UpdateManifest.self, from: data)
        } catch {
            throw BingeError(.updateInfoMalformed, detail: "\(feedURL.absoluteString) — \(error.localizedDescription)")
        }
    }

    // MARK: Installing

    /// Downloads and checks the update, starts the swap script, then quits.
    /// Only returns (by throwing a BingeError) if something went wrong.
    func install(_ manifest: UpdateManifest) async throws {
        isInstalling = true
        defer { isInstalling = false }
        let newApp = try await Self.download(manifest, feed: feed,
                                             expectedBundleID: Bundle.main.bundleIdentifier ?? "com.jonpike.binge",
                                             session: session)
        try Self.startSwap(newApp: newApp)
        AppQuit.quit(errors: errors)
    }

    /// Downloads the zip the manifest points at, unpacks it into a temporary
    /// folder and checks it's the Binge version announced. Returns Binge.app.
    nonisolated static func download(_ manifest: UpdateManifest, feed: String, expectedBundleID: String,
                                     session: URLSession) async throws -> URL {
        guard let feedURL = url(from: feed) else { throw BingeError(.badUpdateSource, detail: feed) }
        guard let zipURL = URL(string: manifest.url, relativeTo: feedURL)?.absoluteURL else {
            throw BingeError(.updateInfoMalformed, detail: "\(feedURL.absoluteString) — download link “\(manifest.url)”")
        }
        let files = FileManager.default
        let work = files.temporaryDirectory.appending(path: "Binge-update-\(UUID().uuidString)", directoryHint: .isDirectory)
        let zip = work.appending(path: "update.zip")
        do {
            try files.createDirectory(at: work, withIntermediateDirectories: true)
        } catch {
            throw BingeError(.updateInstallerFailed, detail: "\(work.path) — \(error.localizedDescription)")
        }

        do {
            try await read(zipURL, session: session).write(to: zip)
        } catch let failure as StepFailure {
            throw BingeError(.updateDownloadFailed, detail: "\(zipURL.absoluteString) — \(failure.detail)")
        } catch {
            throw BingeError(.updateDownloadFailed, detail: "\(zip.path) — \(error.localizedDescription)")
        }
        do {
            try run("/usr/bin/ditto", ["-x", "-k", zip.path, work.path])
        } catch {
            throw BingeError(.updateUnpackFailed, detail: "\(zipURL.absoluteString) — \(error.localizedDescription)")
        }

        guard let newApp = findApp(in: work) else { throw BingeError(.updateMissingApp, detail: zipURL.absoluteString) }
        let bundle = Bundle(url: newApp)
        guard bundle?.bundleIdentifier == expectedBundleID else {
            throw BingeError(.updateWrongApp,
                             detail: "bundle ID \(bundle?.bundleIdentifier ?? "none"), expected \(expectedBundleID)")
        }
        // A cached older zip must not pass for the new version.
        let gotVersion = bundle?.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        guard gotVersion == manifest.version else {
            throw BingeError(.updateStale,
                             detail: "downloaded v\(gotVersion), expected v\(manifest.version) from \(zipURL.absoluteString)")
        }
        guard let program = bundle?.executableURL, files.isExecutableFile(atPath: program.path) else {
            throw BingeError(.updateDamagedApp, detail: "no program file inside \(newApp.lastPathComponent)")
        }
        return newApp
    }

    /// Writes the swap script and starts it; it waits for Binge to quit.
    nonisolated private static func startSwap(newApp: URL) throws {
        let script = newApp.deletingLastPathComponent().appending(path: "swap-\(UUID().uuidString).sh")
        do {
            try swapScript.write(to: script, atomically: false, encoding: .utf8)
            let helper = Process()
            helper.executableURL = URL(fileURLWithPath: "/bin/bash")
            helper.arguments = [script.path,
                                String(ProcessInfo.processInfo.processIdentifier),
                                newApp.path,
                                installDestination.path,
                                swapFailureMarker.path]
            try helper.run()
        } catch {
            throw BingeError(.updateInstallerFailed, detail: error.localizedDescription)
        }
    }

    /// Where the update goes: where this copy of Binge is, unless macOS is
    /// running it from a read-only App Translocation copy (opened straight
    /// from a download), which can't be replaced. Then it goes to ~/Applications.
    nonisolated static var installDestination: URL {
        let here = Bundle.main.bundleURL
        guard here.path.contains("/AppTranslocation/") else { return here }
        return URL.homeDirectory.appending(path: "Applications/\(here.lastPathComponent)")
    }

    /// The swap script writes "BG-7xx|detail" here when installing fails; the
    /// copy of Binge it reopens (the old one) reports it and deletes it.
    nonisolated static var swapFailureMarker: URL {
        URL.applicationSupportDirectory.appending(path: "Binge/update-failed.txt")
    }

    /// Shows the error the last update's swap script left behind, if any.
    func reportFailedUpdateIfAny() {
        let marker = Self.swapFailureMarker
        guard let text = try? String(contentsOf: marker, encoding: .utf8) else { return }
        try? FileManager.default.removeItem(at: marker)
        let parts = text.split(separator: "|", maxSplits: 1).map(String.init)
        let code = parts.first.flatMap { ErrorCode(rawValue: $0.trimmingCharacters(in: .whitespacesAndNewlines)) }
            ?? .updateSwapFailed
        errors.report(code, detail: parts.count > 1 ? parts[1] : "")
    }

    /// Waits for Binge to quit, then swaps the app. The installed copy is only
    /// removed once the new one is fully copied; if the copy fails, the old one
    /// is moved back. Binge needs no permission that a new copy would have to
    /// be reset for (macOS just asks again for the Keychain or a network
    /// volume if it wants to), so there's no tccutil step.
    nonisolated private static let swapScript = """
    #!/bin/bash
    PID="$1"; NEW="$2"; DEST="$3"; MARKER="$4"
    fail() { mkdir -p "$(dirname "$MARKER")"; printf '%s|%s' "$1" "$2" > "$MARKER"; }
    for _ in $(seq 1 150); do kill -0 "$PID" 2>/dev/null || break; sleep 0.2; done
    rm -rf "$DEST.old"
    mkdir -p "$(dirname "$DEST")"
    if [ ! -e "$DEST" ]; then
        # Nothing installed there yet (the old copy ran from App Translocation).
        /usr/bin/ditto --norsrc "$NEW" "$DEST" 2>/dev/null || fail "BG-712" "couldn't copy the new version into $DEST"
    elif ! mv "$DEST" "$DEST.old" 2>/dev/null; then
        fail "BG-712" "couldn't move $DEST aside to make room for the new version"
    elif ! /usr/bin/ditto --norsrc "$NEW" "$DEST" 2>/dev/null; then
        rm -rf "$DEST"
        mv "$DEST.old" "$DEST"
        fail "BG-712" "couldn't copy the new version into $DEST"
    else
        rm -rf "$DEST.old"
    fi
    /usr/bin/xattr -dr com.apple.quarantine "$DEST" 2>/dev/null
    /usr/bin/codesign --force --sign - "$DEST" 2>/dev/null
    /usr/bin/open "$DEST"
    """

    // MARK: Helpers

    nonisolated private static func read(_ url: URL, session: URLSession) async throws -> Data {
        if url.isFileURL {
            do { return try Data(contentsOf: url) } catch { throw StepFailure(detail: error.localizedDescription) }
        }
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw StepFailure(detail: error.localizedDescription)
        }
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw StepFailure(detail: "HTTP \(http.statusCode)", httpStatus: http.statusCode)
        }
        return data
    }

    nonisolated private static func run(_ tool: String, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw StepFailure(detail: "\((tool as NSString).lastPathComponent) exited with status \(process.terminationStatus)")
        }
    }

    nonisolated private static func findApp(in folder: URL) -> URL? {
        guard let items = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil) else { return nil }
        for case let url as URL in items {
            if url.lastPathComponent == "Binge.app" { return url }
            if url.pathExtension == "app" { items.skipDescendants() }
        }
        return nil
    }

    nonisolated static func bingeError(_ error: Error) -> BingeError {
        error as? BingeError ?? BingeError(.unexpected, detail: "\(error)")
    }
}

// MARK: - The menu side

extension Updater {
    /// Binge → Check for Updates… (or ⬆︎ Install Update to vX…). `report`
    /// shows an error; the menu passes one that brings the main window forward.
    func checkFromMenu(report: @escaping (BingeError) -> Void) async {
        if let available {
            await offerInstall(available, report: report)
            return
        }
        do {
            if let newer = try await check() {
                await offerInstall(newer, report: report)
            } else {
                let alert = NSAlert()
                alert.messageText = "Binge is up to date"
                alert.informativeText = "You're running v\(currentVersion), the newest version available."
                NSApp.activate()
                alert.runModal()
            }
        } catch {
            report(Self.bingeError(error))
        }
    }

    private func offerInstall(_ manifest: UpdateManifest, report: @escaping (BingeError) -> Void) async {
        let alert = NSAlert()
        alert.messageText = "Update to Binge v\(manifest.version)?"
        var info = "You have v\(currentVersion)."
        if let notes = manifest.notes, !notes.isEmpty { info += "\n\nWhat's new:\n\(notes)" }
        info += "\n\nBinge will quit, update itself and reopen. Your library, watch progress, artwork and settings are kept."
            + " If something is playing, it stops and your place is saved."
            + "\n\nAfterwards macOS may ask once more before Binge can use its TMDB key (click Always Allow)"
            + " or your NAS and drives (click Allow)."
        alert.informativeText = info
        alert.addButton(withTitle: "Install and Relaunch")
        alert.addButton(withTitle: "Later")
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        do {
            try await install(manifest)
        } catch {
            report(Self.bingeError(error))
        }
    }

    /// Binge → Update Source…: a different latest.json, or empty for the built-in one.
    func editUpdateSource(report: @escaping (BingeError) -> Void) {
        let alert = NSAlert()
        alert.messageText = "Update Source"
        alert.informativeText = "Where Binge looks for new versions: a web address or file path of a latest.json file."
            + " Leave it empty to use the built-in source:\n\(Self.builtInFeed)"
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 420, height: 24))
        field.stringValue = customFeed ?? ""
        field.placeholderString = Self.builtInFeed
        alert.accessoryView = field
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let value = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if !value.isEmpty, Self.url(from: value) == nil {
            report(BingeError(.badUpdateSource, detail: value))
            return
        }
        customFeed = value
        Task { await checkQuietly() }
    }
}
#endif
