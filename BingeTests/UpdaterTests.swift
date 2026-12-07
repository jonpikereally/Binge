//
//  UpdaterTests.swift
//  BingeTests
//
//  Check for Updates: comparing versions, reading Update Source, reading the
//  feed over HTTP (from a stand-in server) and from a file, and checking a
//  downloaded update before anything is swapped. The swap script itself
//  only runs for real when installing, so it's checked on screen.
//

import Foundation
import Testing
@testable import Binge

@Suite
struct UpdaterVersionTests {
    @Test func comparesVersionsNumerically() {
        #expect(Updater.isNewer("1.1", than: "1.0"))
        #expect(Updater.isNewer("1.10", than: "1.9"))
        #expect(Updater.isNewer("2.0", than: "1.99.9"))
        #expect(Updater.isNewer("1.0.1", than: "1.0"))
        #expect(!Updater.isNewer("1.0", than: "1.0"))
        #expect(!Updater.isNewer("1.0", than: "1.0.0"))
        #expect(!Updater.isNewer("0.9", than: "1.0"))
    }

    @Test func updateSourcesAreWebAddressesOrPaths() {
        #expect(Updater.url(from: "https://example.com/latest.json")?.scheme == "https")
        #expect(Updater.url(from: "file:///tmp/latest.json")?.isFileURL == true)
        #expect(Updater.url(from: "/tmp/latest.json")?.path == "/tmp/latest.json")
        #expect(Updater.url(from: "~/latest.json")?.path.hasPrefix("/") == true)
        #expect(Updater.url(from: "example.com/latest.json") == nil)
        #expect(Updater.url(from: "latest.json") == nil)
    }

    @Test func theBuiltInFeedIsBingesGitHubRepo() {
        #expect(Updater.builtInFeed == "https://raw.githubusercontent.com/jonpikereally/Binge/main/updates/latest.json")
    }

    @Test func eachUpdateCodeIsInTheCatalog() {
        let codes = ErrorCode.allCases.filter { $0.area == .updates }
        #expect(codes.map(\.rawValue) == (701...713).map { "BG-\($0)" })
    }
}

@MainActor
@Suite
final class UpdaterCheckTests {
    private let suiteName = "BingeUpdaterTests-\(UUID().uuidString)"
    private let defaults: UserDefaults
    private let folder = URL.temporaryDirectory.appending(path: "BingeUpdaterTests-\(UUID().uuidString)")

    init() throws {
        defaults = UserDefaults(suiteName: suiteName)!
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    deinit {
        UserDefaults().removePersistentDomain(forName: suiteName)
        try? FileManager.default.removeItem(at: folder)
    }

    private func updater(_ stub: TMDBStub? = nil, version: String = "1.0") -> Updater {
        Updater(errors: ErrorCenter(writesLog: false), defaults: defaults, currentVersion: version,
                session: stub?.session ?? .shared, showsDockBadge: false)
    }

    private func feed(on stub: TMDBStub) -> String { "https://\(stub.host)/updates/latest.json" }

    private func expectCode(_ code: ErrorCode, _ body: () async throws -> Void) async {
        do {
            try await body()
            Issue.record("expected \(code.rawValue), got no error")
        } catch let error as BingeError {
            #expect(error.code == code, "\(error.code.rawValue): \(error.detail)")
        } catch {
            Issue.record("expected a BingeError, got \(error)")
        }
    }

    @Test func updateSourceIsTrimmedAndEmptyMeansBuiltIn() {
        let updater = updater()
        #expect(updater.customFeed == nil)
        #expect(updater.feed == Updater.builtInFeed)
        updater.customFeed = "  /tmp/latest.json \n"
        #expect(updater.customFeed == "/tmp/latest.json")
        #expect(updater.feed == "/tmp/latest.json")
        updater.customFeed = "   "
        #expect(updater.customFeed == nil)
        #expect(defaults.object(forKey: Updater.feedKey) == nil)
    }

    @Test func findsANewerVersion() async throws {
        let stub = TMDBStub { _ in
            TMDBStub.json(#"{"version":"1.1","url":"Binge-1.1.zip","notes":"Faster artwork"}"#)
        }
        let updater = updater(stub)
        updater.customFeed = feed(on: stub)
        let newer = try await updater.check()
        #expect(newer == UpdateManifest(version: "1.1", url: "Binge-1.1.zip", notes: "Faster artwork"))
        #expect(updater.available == newer)
        #expect(!updater.isChecking)
        #expect(stub.paths == ["/updates/latest.json"])
        // Always asks the server, never a cached copy.
        #expect(stub.requests.first?.cachePolicy == .reloadIgnoringLocalCacheData)
    }

    @Test func theSameOrAnOlderVersionIsUpToDate() async throws {
        let version = Box("1.0")
        let stub = TMDBStub { _ in TMDBStub.json(#"{"version":"\#(version.value)","url":"Binge.zip"}"#) }
        let updater = updater(stub)
        updater.customFeed = feed(on: stub)
        #expect(try await updater.check() == nil)
        version.value = "0.9"
        #expect(try await updater.check() == nil)
        // A newer version found earlier is forgotten once the feed says otherwise.
        version.value = "1.2"
        #expect(try await updater.check() != nil)
        version.value = "1.0"
        #expect(try await updater.check() == nil)
        #expect(updater.available == nil)
    }

    @Test func readsAFeedFromAFile() async throws {
        let file = folder.appending(path: "latest.json")
        try Data(#"{"version":"2.0","url":"Binge-2.0.zip"}"#.utf8).write(to: file)
        let updater = updater()
        updater.customFeed = file.path
        #expect(try await updater.check()?.version == "2.0")
    }

    @Test func noConnectionIsBG703() async {
        let stub = TMDBStub { _ in throw URLError(.notConnectedToInternet) }
        let updater = updater(stub)
        updater.customFeed = feed(on: stub)
        await expectCode(.updateSourceUnreachable) { _ = try await updater.check() }
        #expect(!updater.isChecking)
    }

    @Test func anHTTPErrorIsBG704() async {
        let stub = TMDBStub { _ in TMDBStub.json("Not Found", status: 404) }
        let updater = updater(stub)
        updater.customFeed = feed(on: stub)
        await expectCode(.updateServerError) { _ = try await updater.check() }
    }

    @Test func aFeedThatDoesntReadIsBG705() async {
        let stub = TMDBStub { _ in TMDBStub.json(#"{"name":"Binge"}"#) }
        let updater = updater(stub)
        updater.customFeed = feed(on: stub)
        await expectCode(.updateInfoMalformed) { _ = try await updater.check() }
    }

    @Test func aMissingFeedFileIsBG703() async {
        let updater = updater()
        updater.customFeed = folder.appending(path: "nope.json").path
        await expectCode(.updateSourceUnreachable) { _ = try await updater.check() }
    }

    @Test func aSourceThatIsntAnAddressIsBG702() async {
        let updater = updater()
        updater.customFeed = "example.com/latest.json"
        await expectCode(.badUpdateSource) { _ = try await updater.check() }
    }

    @Test func noSourceAtAllIsBG701() async {
        await expectCode(.noUpdateSource) { _ = try await Updater.fetchManifest(feed: "", session: .shared) }
    }

    // MARK: Checking a download

    /// A zip like the ones release.sh makes: a Binge folder holding Binge.app.
    private func makeUpdateZip(_ name: String, bundleID: String = "com.jonpike.binge", version: String,
                               appName: String = "Binge.app", withProgram: Bool = true) throws -> URL {
        let staging = folder.appending(path: "staging-\(UUID().uuidString)/Binge")
        let contents = staging.appending(path: "\(appName)/Contents")
        try FileManager.default.createDirectory(at: contents.appending(path: "MacOS"), withIntermediateDirectories: true)
        let info: [String: Any] = ["CFBundleIdentifier": bundleID, "CFBundleShortVersionString": version,
                                   "CFBundleExecutable": "Binge", "CFBundlePackageType": "APPL"]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: contents.appending(path: "Info.plist"))
        if withProgram {
            let program = contents.appending(path: "MacOS/Binge")
            try Data("#!/bin/sh\n".utf8).write(to: program)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program.path)
        }
        let zip = folder.appending(path: name)
        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = ["-c", "-k", "--keepParent", staging.path, zip.path]
        try ditto.run()
        ditto.waitUntilExit()
        try #require(ditto.terminationStatus == 0)
        return zip
    }

    private var fileFeed: String { folder.appending(path: "latest.json").path }

    private func download(_ zipName: String, version: String) async throws -> URL {
        try await Updater.download(UpdateManifest(version: version, url: zipName, notes: nil), feed: fileFeed,
                                   expectedBundleID: "com.jonpike.binge", session: .shared)
    }

    @Test func acceptsTheAnnouncedVersion() async throws {
        _ = try makeUpdateZip("Binge-1.1.zip", version: "1.1")
        let app = try await download("Binge-1.1.zip", version: "1.1")
        #expect(app.lastPathComponent == "Binge.app")
        #expect(Bundle(url: app)?.infoDictionary?["CFBundleShortVersionString"] as? String == "1.1")
    }

    @Test func downloadsOverHTTPWithTheLinkRelativeToTheFeed() async throws {
        let zip = try Data(contentsOf: makeUpdateZip("served.zip", version: "1.1"))
        let stub = TMDBStub { request in
            request.url?.path() == "/updates/Binge-1.1.zip" ? (status: 200, body: zip) : TMDBStub.json("Not Found", status: 404)
        }
        let app = try await Updater.download(UpdateManifest(version: "1.1", url: "Binge-1.1.zip", notes: nil),
                                             feed: feed(on: stub), expectedBundleID: "com.jonpike.binge",
                                             session: stub.session)
        #expect(app.lastPathComponent == "Binge.app")
        #expect(stub.paths == ["/updates/Binge-1.1.zip"])
    }

    @Test func aDownloadThatFailsIsBG706() async {
        let stub = TMDBStub { _ in TMDBStub.json("Not Found", status: 404) }
        await expectCode(.updateDownloadFailed) {
            _ = try await Updater.download(UpdateManifest(version: "1.1", url: "Binge-1.1.zip", notes: nil),
                                           feed: self.feed(on: stub), expectedBundleID: "com.jonpike.binge",
                                           session: stub.session)
        }
    }

    @Test func somethingThatIsntAZipIsBG707() async throws {
        try Data("not a zip".utf8).write(to: folder.appending(path: "broken.zip"))
        await expectCode(.updateUnpackFailed) { _ = try await self.download("broken.zip", version: "1.1") }
    }

    @Test func aZipWithoutBingeIsBG708() async throws {
        _ = try makeUpdateZip("other.zip", version: "1.1", appName: "Other.app")
        await expectCode(.updateMissingApp) { _ = try await self.download("other.zip", version: "1.1") }
    }

    @Test func anotherAppCalledBingeIsBG709() async throws {
        _ = try makeUpdateZip("impostor.zip", bundleID: "com.example.binge", version: "1.1")
        await expectCode(.updateWrongApp) { _ = try await self.download("impostor.zip", version: "1.1") }
    }

    @Test func anAppWithoutItsProgramIsBG710() async throws {
        _ = try makeUpdateZip("hollow.zip", version: "1.1", withProgram: false)
        await expectCode(.updateDamagedApp) { _ = try await self.download("hollow.zip", version: "1.1") }
    }

    /// GitHub can serve the previous zip for a few minutes after a release.
    @Test func anOlderCachedDownloadIsBG713() async throws {
        _ = try makeUpdateZip("Binge-1.1.zip", version: "1.0")
        await expectCode(.updateStale) { _ = try await self.download("Binge-1.1.zip", version: "1.1") }
    }
}
