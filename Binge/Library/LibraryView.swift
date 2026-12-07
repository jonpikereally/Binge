//
//  LibraryView.swift
//  Binge
//
//  The library browser in the main window: all shows → one show's seasons
//  and episodes, plus the Unsorted bucket. (Milestone 4 adds the Netflix-style
//  home rows in front of this.)
//

import AppKit
import SwiftData
import SwiftUI

/// Places in the library browser. Shows are identified by their key.
enum LibraryRoute: Hashable {
    case show(key: String)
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
                    ShowListView()
                }
            }
            .navigationDestination(for: LibraryRoute.self) { route in
                switch route {
                case .show(let key): ShowDetailView(showKey: key)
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
            Label("Add your TV shows", systemImage: "play.tv")
        } description: {
            Text("Choose a folder of shows on this Mac or your NAS. Binge sorts the files into shows, seasons and episodes using their folder and file names.")
        } actions: {
            Button("Add Folder…") {
                guard let url = FolderOpenPanel.chooseFolder() else { return }
                Task { await library.addFolder(url) }
            }
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
            Button("Play a single video instead…") {
                if let url = VideoOpenPanel.chooseVideo() { player.open(url) }
            }
            .buttonStyle(.link)
        }
        .navigationTitle(AppInfo.name)
    }
}

// MARK: - All shows

private struct ShowListView: View {
    @Environment(Library.self) private var library
    @Query private var shows: [Show]
    @Query(sort: \LibraryFolder.addedAt) private var folders: [LibraryFolder]
    @Query(filter: #Predicate<Episode> { $0.season == nil && !$0.isMissing })
    private var unsorted: [Episode]

    /// Shows with at least one episode file present, A–Z ignoring "The".
    private var visibleShows: [Show] {
        shows.filter { !$0.presentEpisodes.isEmpty }
            .sorted { $0.sortTitle.localizedStandardCompare($1.sortTitle) == .orderedAscending }
    }

    var body: some View {
        let visible = visibleShows
        List {
            let problems = folders.filter { library.status(of: $0.path).errorCode != nil }
            if !problems.isEmpty {
                Section {
                    ForEach(problems) { FolderProblemRow(folder: $0) }
                }
            }

            if !visible.isEmpty {
                Section("Shows (\(visible.count))") {
                    ForEach(visible) { show in
                        NavigationLink(value: LibraryRoute.show(key: show.key)) {
                            ShowRow(show: show)
                        }
                    }
                }
            }

            if !unsorted.isEmpty {
                Section {
                    NavigationLink(value: LibraryRoute.unsorted) {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Unsorted").font(.headline)
                                Text("\(unsorted.count) \(unsorted.count == 1 ? "file" : "files") Binge couldn't place")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: "questionmark.folder")
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
        }
        .overlay {
            if visible.isEmpty && unsorted.isEmpty {
                if library.isScanning {
                    ProgressView("Scanning your folders…")
                } else {
                    ContentUnavailableView("No shows found", systemImage: "tv.slash",
                                           description: Text("Binge didn't find any video files in your library folders. Check them in Settings → Library, or click Rescan."))
                }
            }
        }
        .navigationTitle(AppInfo.name)
        .toolbar { LibraryToolbar() }
    }
}

private struct ShowRow: View {
    @Environment(Library.self) private var library
    let show: Show

    var body: some View {
        let episodes = show.presentEpisodes
        let seasons = Set(episodes.compactMap(\.season).filter { $0 > 0 }).count
        let watched = episodes.filter(\.isWatched).count
        let watchedText = watched == 0 ? "" : watched == episodes.count ? " · all watched" : " · \(watched) watched"
        let playable = episodes.contains { library.isPlayable($0) }
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(show.displayTitle).font(.headline)
                Text("\(seasons) \(seasons == 1 ? "season" : "seasons") · \(episodes.count) \(episodes.count == 1 ? "episode" : "episodes")\(watchedText)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if !playable, let folderPath = episodes.first?.folderPath {
                UnavailableBadge(code: library.status(of: folderPath).errorCode ?? .folderOffline)
            }
        }
        .opacity(playable ? 1 : 0.55)
        .padding(.vertical, 2)
    }
}

// MARK: - Shared pieces

/// Rescan and Add Folder buttons, with a spinner while scanning.
struct LibraryToolbar: ToolbarContent {
    @Environment(Library.self) private var library

    var body: some ToolbarContent {
        ToolbarItemGroup {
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

            Button {
                guard let url = FolderOpenPanel.chooseFolder() else { return }
                Task { await library.addFolder(url) }
            } label: {
                Label("Add Folder", systemImage: "folder.badge.plus")
            }
            .help("Add a folder of TV shows (⇧⌘O)")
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
                if case .offline = status, folder.remountURL != nil {
                    Button("Connect") { library.connect(folder) }
                        .help("Ask Finder to mount the NAS share this folder is on.")
                }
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
