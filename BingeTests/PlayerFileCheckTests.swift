//
//  PlayerFileCheckTests.swift
//  BingeTests
//
//  The checks PlayerController runs before handing a file to VLC, which pick
//  the error code the user sees.
//

import Foundation
import Testing
@testable import Binge

struct PlayerFileCheckTests {

    @Test func missingFileIsBG101() {
        let url = URL(filePath: "/definitely/not/here/S01E01.mkv")
        #expect(PlayerController.problem(with: url)?.code == .fileNotFound)
    }

    @Test func folderIsBG105() {
        let url = FileManager.default.temporaryDirectory
        #expect(PlayerController.problem(with: url)?.code == .notAFile)
    }

    @Test func webLinkIsBG105() throws {
        let url = try #require(URL(string: "https://example.com/video.mp4"))
        #expect(PlayerController.problem(with: url)?.code == .notAFile)
    }

    @Test func unreadableFileIsBG102() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "binge-unreadable-\(UUID().uuidString).mkv")
        try Data("x".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: url.path(percentEncoded: false))
        #expect(PlayerController.problem(with: url)?.code == .fileNotReadable)
    }

    @Test func readableFileHasNoProblem() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "binge-readable-\(UUID().uuidString).mkv")
        try Data("x".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(PlayerController.problem(with: url) == nil)
    }
}
