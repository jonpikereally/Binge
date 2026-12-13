//
//  LibraryView.swift
//  Binge
//
//  The library browser in the main window: the home screen (HomeView) →
//  one show's seasons and episodes, plus the Unsorted bucket. Also the
//  first-run welcome and the pieces several library screens share.
//

import SwiftData
import SwiftUI

/// Places in the library browser. Shows are identified by their key.
enum LibraryRoute: Hashable {
    case show(key: String)
    case category(String)
    case unsorted
}

struct LibraryView: View {
    /// Kept by ContentView, so you're back where you were after watching something.
    @Binding var path: [LibraryRoute]
    @Query private var folders: [LibraryFolder]

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if folders.isEmpty {
                    WelcomeView()
                } else {
                    HomeView(path: $path)
                }
            }
            .navigationDestination(for: LibraryRoute.self) { route in
                switch route {
                case .show(let key): ShowDetailView(showKey: key)
                case .category(let name): CategoryView(category: name, path: $path)
                case .unsorted: UnsortedView()
                }
            }
        }
    }
}

// MARK: - First run

private struct WelcomeView: View {
    @Environment(Library.self) private var library
    @Environment(PlayerController.self) private var player

    var body: some View {
        ContentUnavailableView {
            Label("Add your movies and shows", systemImage: "play.tv")
        } description: {
            Text("Choose your media folder on this \(Platform.deviceName) or your NAS. Binge sorts the files into movies, shows and episodes using their folder and file names.")
        } actions: {
            AddFolderButton { url in
                Task { await library.addFolder(url) }
            } label: {
                Text("Add Folder…")
            }
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
            #if os(iOS)
            .buttonStyle(.borderedProminent)
            #endif
            OpenVideoButton { url in
                player.open(url)
            } label: {
                Text("Play a single video instead…")
            }
            .linkButtonStyle()
        }
        .navigationTitle(AppInfo.name)
        #if os(iOS)
        .toolbar { SettingsButton() }
        #endif
    }
}

// MARK: - Shared pieces

/// The profile menu, then Rescan and Add Folder buttons, with a spinner while scanning.
struct LibraryToolbar: ToolbarContent {
    @Environment(Library.self) private var library

    var body: some ToolbarContent {
        ToolbarItemGroup {
            ProfileMenu()
            if library.isScanning {
                ProgressView()
                    .controlSize(.small)
                    .help("Scanning your library folders…")
            }
            Button {
                Task { await library.rescan() }
            } label: {
                Label("Rescan", systemImage: "arrow.clockwise")
            }
            .help("Rescan your library folders (⌘R)")
            .disabled(library.isScanning)

            AddFolderButton { url in
                Task { await library.addFolder(url) }
            } label: {
                Label("Add Folder", systemImage: "folder.badge.plus")
            }
            .help("Add a folder of movies or TV shows (⇧⌘O)")

            #if os(iOS)
            SettingsButton()
            #endif
        }
    }
}

/// "Unavailable" tag on shows and episodes whose folder isn't connected.
struct UnavailableBadge: View {
    let code: ErrorCode

    var body: some View {
        Text("Unavailable")
            .font(.caption.weight(.medium))
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(.quaternary, in: Capsule())
            .help("\(code.title). \(ErrorHelp.tooltip(for: code))")
    }
}

/// A binge.json Binge can't use, with what's wrong behind Details.
struct SeriesFileProblemRow: View {
    @Environment(ErrorCenter.self) private var errors
    let problem: SeriesFileProblem

    var body: some View {
        let folder = ((problem.path as NSString).deletingLastPathComponent as NSString).lastPathComponent
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.yellow)
            VStack(alignment: .leading, spacing: 2) {
                Text(problem.isPartial ? "The binge.json in “\(folder)” has mistakes in some titles"
                     : "The binge.json in “\(folder)” has a mistake in it")
                    .font(.headline)
                Text("\(problem.isPartial ? "The rest are in use; those go by their file names" : "Its titles keep the details they had") until it's fixed. Error \(ErrorCode.seriesFileInvalid.rawValue).")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Details") {
                errors.report(.seriesFileInvalid, detail: "\(problem.path)\n\(problem.message)")
            }
            .help("Show what's wrong, with Copy Error Details to paste to your AI assistant")
        }
        .padding(.vertical, 4)
        .help(ErrorHelp.tooltip(for: .seriesFileInvalid))
    }
}

/// A library folder with a problem: what's wrong, its error code, and what you can do.
struct FolderProblemRow: View {
    @Environment(Library.self) private var library
    @Environment(ErrorCenter.self) private var errors
    let folder: LibraryFolder

    var body: some View {
        let status = library.status(of: folder.path)
        if let code = status.errorCode {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.yellow)
                VStack(alignment: .leading, spacing: 2) {
                    Text(headline(for: status))
                        .font(.headline)
                    Text("\(explanation(for: status)) Error \(code.rawValue).")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                #if os(macOS)
                if case .offline = status, folder.remountURL != nil {
                    Button("Connect") { library.connect(folder) }
                        .help("Ask Finder to mount the NAS share this folder is on.")
                }
                #endif
                Button("Details") {
                    errors.report(code, detail: details(for: status))
                }
                .help("Show this error's details, with Copy Error Details and a link to the Error List.")
            }
            .padding(.vertical, 4)
            .help(ErrorHelp.tooltip(for: code))
        }
    }

    private func headline(for status: FolderStatus) -> String {
        switch status {
        case .offline(looksEmpty: true): "“\(folder.name)” is empty"
        case .offline: "“\(folder.name)” isn't connected"
        case .notReadable: "Binge isn't allowed to read “\(folder.name)”"
        case .failed: "Couldn't scan “\(folder.name)”"
        case .accessLost: "Binge can't get into “\(folder.name)” any more"
        case .online(_, let unreadable): "\(unreadable) \(unreadable == 1 ? "file" : "files") in “\(folder.name)” couldn't be read"
        default: ""
        }
    }

    private func explanation(for status: FolderStatus) -> String {
        switch status {
        case .offline(looksEmpty: true):
            "It used to have shows, so Binge is treating it as not connected and keeping everything."
        case .offline:
            "Its shows are marked unavailable until it's back. Nothing is forgotten."
        case .notReadable:
            "Check Privacy & Security → Files and Folders, or your NAS permissions."
        case .accessLost:
            "Add it again in Settings → Library to bring its shows back. Nothing is forgotten."
        case .failed:
            "Some of its shows may be out of date."
        default:
            "They may not keep their progress if renamed."
        }
    }

    private func details(for status: FolderStatus) -> String {
        var lines = ["Library folder: \(folder.path)"]
        switch status {
        case .notReadable(let message), .failed(let message): lines.append(message)
        case .offline(looksEmpty: true): lines.append("The folder exists but has no video files, though it used to.")
        default: break
        }
        if let remount = folder.remountURL { lines.append("NAS share: \(remount)") }
        return lines.joined(separator: "\n")
    }
}
