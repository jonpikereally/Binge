//
//  HomeView.swift
//  Binge
//
//  The home screen: any folder problems, then Continue Watching, Next Up,
//  the All Shows grid and the Unsorted link. Which episodes go in each row is
//  decided in HomeRows.
//
//  It's a List (with the list look switched off) rather than a ScrollView:
//  pushing a show's page, itself a List, from a ScrollView left a gap the
//  height of the toolbar above the page (macOS 26 SwiftUI).
//

import SwiftData
import SwiftUI

struct HomeView: View {
    @Environment(Library.self) private var library
    /// The library browser's path, so a card can open its show's page.
    @Binding var path: [LibraryRoute]

    @Query private var shows: [Show]
    @Query(sort: \LibraryFolder.addedAt) private var folders: [LibraryFolder]
    @Query(filter: #Predicate<Episode> { $0.positionMs > 0 && !$0.isMissing })
    private var partway: [Episode]
    @Query(filter: #Predicate<Episode> { $0.season == nil && !$0.isMissing })
    private var unsorted: [Episode]

    /// Shows with at least one episode file present, A–Z ignoring "The".
    private var visibleShows: [Show] {
        shows.filter { !$0.presentEpisodes.isEmpty }
            .sorted { $0.sortTitle.localizedStandardCompare($1.sortTitle) == .orderedAscending }
    }

    var body: some View {
        let visible = visibleShows
        let continueWatching = HomeRows.continueWatching(from: partway)
        let nextUp = HomeRows.nextUp(from: visible)
        let seriesProblems = library.seriesFileProblems
        let problems = folders.filter { library.status(of: $0.path).errorCode != nil }

        List {
            if !problems.isEmpty || !seriesProblems.isEmpty {
                VStack(spacing: 8) {
                    ForEach(problems) { folder in
                        FolderProblemRow(folder: folder)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 4)
                            .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
                    }
                    ForEach(seriesProblems, id: \.path) { problem in
                        SeriesFileProblemRow(path: problem.path, message: problem.message)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 4)
                            .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
                    }
                }
                .padding(.horizontal, Self.margin)
                .homeRow()
            }

            if !continueWatching.isEmpty {
                EpisodeRowSection(title: "Continue Watching", episodes: continueWatching, path: $path)
                    .homeRow()
            }
            if !nextUp.isEmpty {
                EpisodeRowSection(title: "Next Up", episodes: nextUp, path: $path)
                    .homeRow()
            }

            if !visible.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    SectionTitle(text: "All Shows", count: visible.count)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 190), spacing: 18, alignment: .top)],
                              alignment: .leading, spacing: 22) {
                        ForEach(visible) { show in
                            // A button rather than a NavigationLink: inside a
                            // List row, links aren't separate accessibility
                            // elements, so VoiceOver couldn't reach a show.
                            Button { path.append(.show(key: show.key)) } label: {
                                ShowCard(show: show)
                            }
                            .buttonStyle(.plain)
                            .help("Open \(show.displayTitle)")
                            .accessibilityLabel(show.displayTitle)
                        }
                    }
                }
                .padding(.horizontal, Self.margin)
                .homeRow()
            }

            if !unsorted.isEmpty {
                NavigationLink(value: LibraryRoute.unsorted) {
                    Label("Unsorted: \(unsorted.count) \(unsorted.count == 1 ? "file" : "files") Binge couldn't place",
                          systemImage: "questionmark.folder")
                }
                .linkButtonStyle()
                .padding(.horizontal, Self.margin)
                .help("Give these files a show, season and episode by hand")
                .homeRow()
            }
            MiniPlayerSpace()
        }
        .listStyle(.plain)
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

    /// Space at the left and right of the rows.
    static let margin: CGFloat = 24
}

/// A titled row of episode cards that scrolls sideways.
private struct EpisodeRowSection: View {
    let title: String
    let episodes: [Episode]
    @Binding var path: [LibraryRoute]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(text: title)
                .padding(.horizontal, HomeView.margin)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 18) {
                    ForEach(episodes) { episode in
                        EpisodeCard(episode: episode, onGoToShow: episode.show.map { show in
                            { path.append(.show(key: show.key)) }
                        })
                    }
                }
                .padding(.horizontal, HomeView.margin)
                .padding(.bottom, 10)   // room for the scroll bar
            }
        }
    }
}

private struct SectionTitle: View {
    let text: String
    var count: Int?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(text).font(.title2.weight(.bold))
            if let count {
                Text("\(count)").font(.title3).foregroundStyle(.secondary)
            }
        }
    }
}

private extension View {
    /// A home screen section as a List row, without the list's own look.
    func homeRow() -> some View {
        self
            .listRowInsets(EdgeInsets(top: 14, leading: 0, bottom: 14, trailing: 0))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .selectionDisabled()
    }
}
