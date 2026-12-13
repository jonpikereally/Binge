//
//  SettingsView.swift
//  Binge
//
//  Binge → Settings… (⌘,) on the Mac; the gear button on the iPad.
//    Library   the folders Binge scans
//    Profiles  who watches here (Profiles/ProfileViews.swift)
//    Playback  when an episode counts as watched, and autoplaying the next one
//    Artwork   the TMDB key and the artwork cache (ArtworkSettingsView.swift)
//    About     iPad only: version, build and the error list, which the Mac
//              has in its Binge and Help menus (AboutSettingsView.swift)
//

import SwiftData
import SwiftUI

struct SettingsView: View {
    /// Remembered, and set by the profile menu to open the Profiles tab.
    @AppStorage(SettingsTab.key) private var tab = SettingsTab.library

    var body: some View {
        TabView(selection: $tab) {
            LibrarySettingsView()
                .tabItem { Label("Library", systemImage: "folder") }
                .tag(SettingsTab.library)
            ProfilesSettingsView()
                .tabItem { Label("Profiles", systemImage: "person.2") }
                .tag(SettingsTab.profiles)
            PlaybackSettingsView()
                .tabItem { Label("Playback", systemImage: "play.rectangle") }
                .tag(SettingsTab.playback)
            ArtworkSettingsView()
                .tabItem { Label("Artwork", systemImage: "photo.on.rectangle") }
                .tag(SettingsTab.artwork)
            #if os(iOS)
            AboutSettingsView()
                .tabItem { Label("About", systemImage: "info.circle") }
                .tag(SettingsTab.about)
            #endif
        }
        #if os(macOS)
        .frame(width: 600, height: 540)
        #endif
    }
}

private struct LibrarySettingsView: View {
    @Environment(Library.self) private var library
    #if os(macOS)
    @Environment(\.openWindow) private var openWindow
    #endif
    @Query(sort: \LibraryFolder.addedAt) private var folders: [LibraryFolder]
    @State private var selection: PersistentIdentifier?
    @State private var removing: LibraryFolder?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            #if os(macOS)
            Text("Binge looks for TV shows in these folders when it opens, when a NAS share connects, and when you click Rescan.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            #else
            Text("Binge looks for TV shows in these folders when it opens, each time you come back to it, and when you tap Rescan. Swipe a folder left to remove it.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            #endif

            List(selection: $selection) {
                ForEach(folders) { folder in
                    FolderSettingsRow(folder: folder)
                        #if os(iOS)
                        .swipeActions {
                            Button("Remove…", role: .destructive) { removing = folder }
                        }
                        .contextMenu {
                            Button("Remove…", role: .destructive) { removing = folder }
                        }
                        #endif
                }
            }
            .overlay {
                if folders.isEmpty {
                    Text("No library folders yet. \(Platform.deviceName == "iPad" ? "Tap" : "Click") Add Folder… to choose one.")
                        .foregroundStyle(.secondary)
                }
            }

            HStack {
                AddFolderButton { url in
                    Task {
                        let added = await library.addFolder(url)
                        #if os(macOS)
                        // Errors show in the main window, so bring it forward if there's one.
                        if !added { openWindow(id: WindowID.main) }
                        #else
                        _ = added
                        #endif
                    }
                } label: {
                    Text("Add Folder…")
                }
                #if os(macOS)
                Button("Remove…") {
                    removing = folders.first { $0.persistentModelID == selection }
                }
                .disabled(selection == nil)
                #endif
                Spacer()
                if library.isScanning {
                    ProgressView().controlSize(.small)
                    Text("Scanning…").foregroundStyle(.secondary)
                }
                Button("Rescan Now") { Task { await library.rescan() } }
                    .disabled(library.isScanning || folders.isEmpty)
            }
        }
        .padding(20)
        .confirmationDialog(
            "Remove “\(removing?.name ?? "")” from your library?",
            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
            presenting: removing
        ) { folder in
            Button("Remove Folder", role: .destructive) {
                library.removeFolder(folder)
                selection = nil
            }
        } message: { _ in
            Text("Its shows disappear from Binge. The files themselves aren't touched, and if you add the folder again later its shows come back as they were.")
        }
    }
}

/// When an episode counts as watched. ProgressRules reads these values.
private struct PlaybackSettingsView: View {
    @AppStorage(ProgressRules.percentKey) private var percent = ProgressRules.standard.watchedPercent
    @AppStorage(ProgressRules.minutesKey) private var minutesLeft = ProgressRules.standard.watchedMinutesLeft
    @AppStorage(PlaybackSettings.autoplayKey) private var autoplay = true
    @AppStorage(PlaybackSettings.clickToPauseKey) private var clickToPause = true
    @AppStorage(PlaybackSettings.doubleClickToPauseKey) private var doubleClickToPause = false

    var body: some View {
        Form {
            Section {
                Stepper(value: $percent, in: ProgressRules.percentRange) {
                    LabeledContent("When this much has played", value: "\(percent)%")
                }
                Stepper(value: $minutesLeft, in: ProgressRules.minutesRange) {
                    LabeledContent("Or when this much is left",
                                   value: minutesLeft == 0 ? "Off" : "\(minutesLeft) min")
                }
            } header: {
                Text("Mark an episode watched")
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Whichever comes first. The time-left rule skips end credits; it only counts once at least half the episode has played. Watched episodes start from the beginning next time; anything else resumes where you stopped.")
                    Text("Changes apply the next time you watch. Episodes already marked stay as they are.")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }

            Section {
                Toggle("Play the next episode automatically", isOn: $autoplay)
            } header: {
                Text("Next episode")
            } footer: {
                Text(autoplay
                     ? "When an episode ends, the next one in the show starts after a \(PlaybackSettings.countdownSeconds)-second countdown you can cancel."
                     : "When an episode ends, Binge offers the next one and waits for you.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                #if os(macOS)
                Toggle("Click the video to play or pause", isOn: $clickToPause)
                Toggle("Double-click the video to play or pause", isOn: $doubleClickToPause)
                #else
                Toggle("Tap the video to play or pause", isOn: $clickToPause)
                Toggle("Double-tap the video to play or pause", isOn: $doubleClickToPause)
                #endif
            } header: {
                Text("Player")
            } footer: {
                Text(clickToPauseFooter)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            // Only one of the two at a time, or a double-click would pause
            // on the first click and play again on the second.
            .onChange(of: clickToPause) { _, on in if on { doubleClickToPause = false } }
            .onChange(of: doubleClickToPause) { _, on in if on { clickToPause = false } }

            Section {
                HStack {
                    Spacer()
                    Button("Restore Defaults") {
                        percent = ProgressRules.standard.watchedPercent
                        minutesLeft = ProgressRules.standard.watchedMinutesLeft
                        autoplay = true
                        clickToPause = true
                        doubleClickToPause = false
                    }
                    .disabled(percent == ProgressRules.standard.watchedPercent
                              && minutesLeft == ProgressRules.standard.watchedMinutesLeft
                              && autoplay && clickToPause && !doubleClickToPause)
                }
            }
        }
        .formStyle(.grouped)
    }
}

private extension PlaybackSettingsView {
    var clickToPauseFooter: String {
        #if os(macOS)
        if doubleClickToPause {
            return "A double-click on the video plays or pauses it, and a single click shows the controls. Full screen is the button in the controls, or F."
        }
        return clickToPause
            ? "A click on the video plays or pauses it. Double-click is full screen; Space also plays and pauses."
            : "A click on the video only shows the controls. Double-click is full screen; Space or the ▶︎ button plays and pauses."
        #else
        if doubleClickToPause {
            return "A double-tap on the video plays or pauses it, and a single tap shows the controls."
        }
        return clickToPause
            ? "A tap on the video plays or pauses it and shows the controls."
            : "A tap on the video only shows the controls; the ▶︎ button plays and pauses."
        #endif
    }
}

private struct FolderSettingsRow: View {
    @Environment(Library.self) private var library
    @Environment(ErrorCenter.self) private var errors
    let folder: LibraryFolder
    @State private var copied = false

    var body: some View {
        let status = library.status(of: folder.path)
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: folder.remountURL != nil ? "externaldrive.connected.to.line.below" : "folder")
                .font(.title2)
                .foregroundStyle(.secondary)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(folder.name).font(.headline)
                Text(folder.path)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                statusLine(status)
                    .font(.caption)
            }
            Spacer()
            #if os(macOS)
            if case .offline = status, folder.remountURL != nil {
                Button("Connect") { library.connect(folder) }
                    .help("Ask Finder to mount the NAS share this folder is on.")
            }
            Button(copied ? "Copied" : "Copy AI Instructions") {
                copied = MediaCatalogGuide.copy(folder: folder.path, errors: errors)
            }
            .help("Paste these to an AI assistant that can read the folder. It lists your movies, shows, specials and documentaries in a binge.json for Binge. Then Rescan (⌘R)")
            .task(id: copied) {
                guard copied else { return }
                try? await Task.sleep(for: .seconds(4))
                copied = false
            }
            #endif
        }
        .padding(.vertical, 3)
    }

    @ViewBuilder
    private func statusLine(_ status: FolderStatus) -> some View {
        switch status {
        case .notScanned:
            Text("Not scanned yet").foregroundStyle(.secondary)
        case .scanning:
            Text("Scanning…").foregroundStyle(.secondary)
        case .online(let count, let unreadable):
            let scanned = folder.lastScanAt.map { " · scanned \($0.formatted(date: .omitted, time: .shortened))" } ?? ""
            if unreadable > 0 {
                problem("\(count) videos · \(unreadable) couldn't be read", code: .filesUnreadable)
            } else {
                Text("\(count) \(count == 1 ? "video" : "videos")\(scanned)").foregroundStyle(.secondary)
            }
        case .offline(let looksEmpty):
            problem(looksEmpty ? "Empty, treated as not connected" : "Not connected", code: .folderOffline)
        case .notReadable:
            problem("Binge isn't allowed to read it", code: .folderNotReadable)
        case .failed:
            problem("Couldn't scan it", code: .scanFailed)
        case .accessLost:
            problem("Add it again to give Binge access", code: .folderAccessLost)
        }
    }

    private func problem(_ text: String, code: ErrorCode) -> some View {
        Label("\(text) · \(code.rawValue)", systemImage: "exclamationmark.triangle.fill")
            .foregroundStyle(.orange)
            .help(ErrorHelp.tooltip(for: code))
    }
}
