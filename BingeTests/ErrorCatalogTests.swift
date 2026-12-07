//
//  ErrorCatalogTests.swift
//  BingeTests
//
//  Keeps the error list honest: every code is well formed, documented and in
//  a known area, and every code the setup scripts print exists in the catalogue.
//

import Foundation
import Testing
@testable import Binge

struct ErrorCatalogTests {

    @Test func everyCodeLooksLikeBGPlusThreeDigits() {
        for code in ErrorCode.allCases {
            #expect(code.rawValue.wholeMatch(of: /BG-\d{3}/) != nil, "\(code.rawValue) is badly formed")
        }
    }

    @Test func everyCodeBelongsToAKnownArea() {
        for code in ErrorCode.allCases {
            #expect(ErrorArea(rawValue: code.number / 100) != nil, "\(code.rawValue) has no area")
        }
    }

    @Test func everyCodeIsDocumented() {
        for code in ErrorCode.allCases {
            #expect(!code.title.isEmpty, "\(code.rawValue) has no title")
            #expect(code.meaning.count > 20, "\(code.rawValue) needs a real explanation")
            #expect(code.fix.count > 20, "\(code.rawValue) needs a real fix")
        }
    }

    @Test func titlesAreUnique() {
        let titles = ErrorCode.allCases.map(\.title)
        #expect(Set(titles).count == titles.count)
    }

    @Test func copyableDetailsCarryTheCodeAndDetail() {
        let error = BingeError(.fileNotFound, detail: "/Volumes/TV/Show/S01E01.mkv")
        #expect(error.copyableDetails.contains("BG-101"))
        #expect(error.copyableDetails.contains("/Volumes/TV/Show/S01E01.mkv"))
        #expect(error.copyableDetails.contains("macOS"))
        #expect(error.copyableDetails.contains(ErrorHelp.publicListURL.absoluteString))
    }

    @Test func tooltipsPointAtThePublicList() {
        #expect(ErrorHelp.tooltip(for: .updateStale).contains("BG-713"))
        #expect(ErrorHelp.tooltip(for: .updateStale).contains(ErrorHelp.publicListURL.absoluteString))
    }

    /// ERRORS.md is written from this; release.sh checks every code made it in.
    @Test func publicListHasARowForEveryCode() {
        let markdown = ErrorHelp.markdown
        #expect(markdown.contains(ErrorHelp.plainTextListURL.absoluteString))
        for code in ErrorCode.allCases {
            #expect(markdown.contains("| \(code.rawValue) | **\(code.title).**"), "\(code.rawValue) has no row")
        }
        // Each table row has exactly four unescaped pipes, so no text breaks the table.
        for line in markdown.split(separator: "\n") where line.hasPrefix("| BG-") {
            let pipes = line.replacingOccurrences(of: "\\|", with: "").filter { $0 == "|" }.count
            #expect(pipes == 4, "\(line.prefix(12)) breaks the table")
        }
    }

    @Test func wholeListMentionsEveryCode() {
        let text = ErrorHelp.listAsText
        for code in ErrorCode.allCases {
            #expect(text.contains(code.rawValue))
        }
    }

    /// The setup scripts can't use the Swift enum, so they print codes as text.
    /// scripts/stamp-build.sh collects those codes at build time into
    /// BuildInfo.scriptErrorCodes; each must be in the catalogue (and so in
    /// the Error List).
    @Test func everyCodeInTheScriptsIsInTheCatalogue() {
        #expect(!BuildInfo.scriptErrorCodes.isEmpty, "stamp-build.sh found no codes in scripts/*.sh")
        let known = Set(ErrorCode.allCases.map(\.rawValue))
        for code in BuildInfo.scriptErrorCodes {
            #expect(known.contains(code), "A script uses \(code), which isn't in ErrorCatalog.swift")
        }
    }
}
