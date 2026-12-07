//
//  AppInfo.swift
//  Binge
//
//  Version, build number and build date in one place. The build number, commit
//  and date come from BuildInfo, which scripts/stamp-build.sh generates on
//  every build.
//

import Foundation
#if os(macOS)
import VLCKit
#else
import MobileVLCKit
#endif

enum AppInfo {
    static let name = "Binge"

    /// The VLCKit release scripts/fetch-vlckit.sh installs. Keep the two in step.
    /// The iPad uses VideoLAN's iOS build, MobileVLCKit.
    #if os(macOS)
    static let vlcKitVersion = "3.7.4"
    #else
    static let vlcKitVersion = "3.7.5"
    #endif

    /// Marketing version from the target's build settings (MARKETING_VERSION).
    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    }

    static var buildNumber: String { BuildInfo.number }

    /// Short commit hash, with "+" when the build had uncommitted changes.
    static var commit: String {
        BuildInfo.commit + (BuildInfo.hasUncommittedChanges ? "+" : "")
    }

    static var buildDate: String { BuildInfo.date }

    /// One line for error reports: "Binge 0.1 (build 3, commit a1b2c3d+, built …)".
    static var summary: String {
        "\(name) \(version) (build \(buildNumber), commit \(commit), built \(buildDate))"
    }

    /// True when Binge was launched to host the unit tests. The app then uses
    /// a throwaway library and never scans your real folders.
    static let isRunningTests: Bool = {
        let env = ProcessInfo.processInfo.environment
        return env["XCTestConfigurationFilePath"] != nil
            || env["XCTestBundlePath"] != nil
            || env["XCTestSessionIdentifier"] != nil
            || NSClassFromString("XCTestCase") != nil
    }()

    /// The libVLC version inside VLCKit, e.g. "3.0.21 Vetinari".
    static var libVLCVersion: String {
        VLCLibrary.shared().version
    }
}
