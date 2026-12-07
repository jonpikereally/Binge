// swift-tools-version: 5.9
//
// Local Swift package that wraps VideoLAN's official VLCKit 3.x binaries:
//   VLCKit        the macOS build, used by the Mac app
//   MobileVLCKit  the iOS build, used by the iPad app
//
// Neither framework is in git (VLCKit is ~200 MB, MobileVLCKit ~1 GB).
// scripts/fetch-vlckit.sh downloads both from download.videolan.org, checks
// their SHA-256 and unpacks them next to this file. Both have to be there for
// either app to build, because Xcode loads the whole package.
//
// To move to VLCKit 4 once it's stable, swap this local package in Xcode for
// VideoLAN's own package (https://code.videolan.org/videolan/VLCKit), which
// covers every platform under the one name "VLCKit" (the API does change).

import PackageDescription

let package = Package(
    name: "VLCKit",
    platforms: [.macOS(.v12), .iOS(.v17)],
    products: [
        .library(name: "VLCKit", targets: ["VLCKit"]),
        .library(name: "MobileVLCKit", targets: ["MobileVLCKit"]),
    ],
    targets: [
        .binaryTarget(name: "VLCKit", path: "VLCKit.xcframework"),
        .binaryTarget(name: "MobileVLCKit", path: "MobileVLCKit.xcframework"),
    ]
)
