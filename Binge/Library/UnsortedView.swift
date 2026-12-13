//
//  UnsortedView.swift
//  Binge
//
//  Video files Binge couldn't place in a show, grouped by folder. Click one to
//  play it (from where you left off), or Fix… to give it a show, season and
//  episode by hand.
//

import SwiftData
import SwiftUI

struct UnsortedView: View {
    @Environment(Library.self) private var library
    @Environment(PlayerController.self) private var player
    @Environment(WatchProgress.self) private var watch
    @Query(filter: #Predicate<Episode> { $0.season == nil && !$0.isMissing }, sort: \Episode.path)
    private var files: [Episode]
    @State private var fixing: Episode?

    var body: some View {
        List {
            if !files.isEmpty {
                Section {
                    Text("Binge couldn't tell which movie or episode these files are from their names. Click **Fix…** to set them by hand, or rename the files (for example “Show Name S01E02.mkv”) and rescan.")
                        .foregroundStyle(.secondary)
                }
            }
            ForEach(groups, id: \.name) { group in
                Section(group.name) {
                    ForEach(group.files) { file in
                        row(for: file)
                    }
                }
            }
            MiniPlayerSpace()
        }
        .overlay {
            if files.isEmpty {
                ContentUnavailableView("Nothing unsorted", systemImage: "checkmark.circle",
                                       description: Text("Every video file in your library has a show, season and episode."))
            }
        }
        .navigationTitle("Unsorted")
        .toolbar { LibraryToolbar() }
        .sheet(item: $fixing) { EpisodeInfoSheet(episode: $0) }
    }

    private func row(for file: Episode) -> some View {
        let playable = library.isPlayable(file)
        return HStack {
            Button {
                watch.play(file, with: player)
            } label: {
                HStack {
                    Image(systemName: "film")
                        .foregroundStyle(.secondary)
                    Text(file.fileName)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    WatchStateLabel(episode: file)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(playable ? (file.isInProgress ? "Resume this file" : "Play this file") : "")
            .contextMenu { WatchMenuItems(episode: file) }

            if !playable {
                UnavailableBadge(code: library.status(of: file.folderPath).errorCode ?? .folderOffline)
            }
            Button("Fix…") { fixing = file }
                .help("Set the show, season and episode for this file")
        }
        .opacity(playable ? 1 : 0.55)
    }

    /// Files grouped by where they are, e.g. "TV / Movies".
    private var groups: [(name: String, files: [Episode])] {
        let grouped = Dictionary(grouping: files) { file -> String in
            let folderName = (file.folderPath as NSString).lastPathComponent
            let inside = (LibraryPath.relative(file.path, to: file.folderPath) as NSString).deletingLastPathComponent
            return inside.isEmpty ? folderName : "\(folderName) / \(inside)"
        }
        return grouped.map { (name: $0.key, files: $0.value) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

/// Sets an episode's show, season, number and title by hand.
struct EpisodeInfoSheet: View {
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @Query private var shows: [Show]
    let episode: Episode

    @State private var isMovie: Bool
    @State private var showName: String
    @State private var season: Int
    @State private var number: Int
    @State private var title: String

    init(episode: Episode) {
        self.episode = episode
        _isMovie = State(initialValue: episode.show?.isMovie ?? false)
        _showName = State(initialValue: episode.show?.displayTitle ?? "")
        _season = State(initialValue: episode.season ?? 1)
        _number = State(initialValue: episode.number ?? 1)
        _title = State(initialValue: episode.title ?? "")
    }

    private var canSave: Bool {
        !showName.trimmingCharacters(in: .whitespaces).isEmpty && season >= 0 && number >= 0
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Form {
                Section {
                    LabeledContent("File") {
                        Text(episode.fileName)
                            .lineLimit(2)
                            .truncationMode(.middle)
                            .textSelection(.enabled)
                    }
                }
                Section {
                    Picker("This is", selection: $isMovie) {
                        Text("An episode").tag(false)
                        Text("A movie or special").tag(true)
                    }
                    LabeledContent(isMovie ? "Title" : "Show") {
                        HStack {
                            TextField(isMovie ? "Title" : "Show", text: $showName,
                                      prompt: Text(isMovie ? "e.g. The Matrix (1999)" : "e.g. The Office"))
                                .labelsHidden()
                            Menu {
                                ForEach(shows.filter { $0.isMovie == isMovie }.sorted { $0.sortTitle.localizedStandardCompare($1.sortTitle) == .orderedAscending }) { show in
                                    Button(show.displayTitle) { showName = show.displayTitle }
                                }
                            } label: {
                                Image(systemName: "list.bullet")
                            }
                            .menuStyle(.borderlessButton)
                            .fixedSize()
                            .help("Pick one already in your library")
                            .disabled(!shows.contains { $0.isMovie == isMovie })
                        }
                    }
                    if !isMovie {
                        numberField("Season", value: $season, note: "0 for Specials")
                        numberField("Episode", value: $number, note: nil)
                        TextField("Episode title", text: $title, prompt: Text("Optional"))
                    }
                }
            }
            .formStyle(.grouped)

            HStack {
                if episode.isManual {
                    Button("Use File Name Again") {
                        library.clearManualInfo(for: episode)
                        dismiss()
                    }
                    .help("Forget these details and go back to what Binge works out from the file name.")
                }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save") {
                    if isMovie {
                        // A part or extra already in a movie stays one.
                        let wasMovie = episode.show?.isMovie == true
                        library.setManualInfo(for: episode, showName: showName,
                                              season: wasMovie ? season : 1, number: wasMovie ? number : 1,
                                              title: wasMovie ? title : nil, isMovie: true)
                    } else {
                        library.setManualInfo(for: episode, showName: showName, season: season,
                                              number: number, title: title)
                    }
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!canSave)
            }
            .padding([.horizontal, .bottom], 20)
        }
        .frame(width: 460)
    }

    private func numberField(_ label: String, value: Binding<Int>, note: String?) -> some View {
        LabeledContent(label) {
            HStack {
                TextField(label, value: value, format: .number)
                    .labelsHidden()
                    .frame(width: 70)
                Stepper(label, value: value, in: 0...9999)
                    .labelsHidden()
                if let note {
                    Text(note).foregroundStyle(.secondary)
                }
                Spacer()
            }
        }
    }
}
