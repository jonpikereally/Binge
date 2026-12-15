//
//  HomeView.swift
//  Binge
//
//  The home screen: any folder problems, then Continue Watching, Next Up,
//  a row for each category (Movies, TV Shows…) and the Unsorted link. With
//  only one category, its whole grid is here instead. Which episodes go in
//  each row is decided in HomeRows.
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
    @Query(filter: #Predicate<Episode> { $0.isWatched && !$0.isMissing })
    private var watched: [Episode]
    @Query(filter: #Predicate<Episode> { $0.season == nil && !$0.isMissing })
    private var unsorted: [Episode]

    @State private var columns = 0

    var body: some View {
        let groups = CategoryRules.grouped(shows) { library.card(for: $0).isPresent }
        let continueWatching = HomeRows.continueWatching(from: partway)
        let nextUp = HomeRows.nextUp(after: watched)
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
                    ForEach(seriesProblems) { problem in
                        SeriesFileProblemRow(problem: problem)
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

            if groups.count == 1 {
                // Only one kind of thing: all of it, right here.
                SectionTitle(text: groups[0].name == MediaCategory.tv ? "All Shows" : groups[0].name,
                             count: groups[0].shows.count)
                    .padding(.horizontal, Self.margin)
                    .homeRow()
                ShowGridRows(shows: groups[0].shows, columns: columns, path: $path)
            } else {
                ForEach(groups, id: \.name) { group in
                    CategoryRowSection(name: group.name, shows: group.shows, path: $path)
                        .homeRow()
                }
            }

            if !unsorted.isEmpty {
                NavigationLink(value: LibraryRoute.unsorted) {
                    Label("Unsorted: \(unsorted.count) \(unsorted.count == 1 ? "file" : "files") Binge couldn't place",
                          systemImage: "questionmark.folder")
                }
                .linkButtonStyle()
                .padding(.horizontal, Self.margin)
                .help("Say what these files are by hand")
                .homeRow()
            }
            MiniPlayerSpace()
        }
        .listStyle(.plain)
        .measuresPosterColumns($columns)
        .overlay {
            if groups.isEmpty && unsorted.isEmpty {
                if library.isScanning {
                    ProgressView("Scanning your folders…")
                } else {
                    ContentUnavailableView("Nothing found", systemImage: "tv.slash",
                                           description: Text("Binge didn't find any video files in your library folders. Check them in Settings → Library, or click Rescan."))
                }
            }
        }
        .navigationTitle(AppInfo.name)
        .toolbar { LibraryToolbar() }
    }

    /// Space at the left and right of the rows.
    nonisolated static let margin: CGFloat = 24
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

/// The start of a category, A–Z, with a way to all of it.
private struct CategoryRowSection: View {
    let name: String
    let shows: [Show]
    @Binding var path: [LibraryRoute]

    /// About two screens' worth.
    private static let limit = 24

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button { path.append(.category(name)) } label: {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    SectionTitle(text: name, count: shows.count)
                    Spacer()
                    Text("See All").foregroundStyle(Color.accentColor)
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(Color.accentColor)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, HomeView.margin)
            .help("See everything in \(name)")
            .accessibilityLabel("\(name), \(shows.count), see all")
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 18) {
                    ForEach(shows.prefix(Self.limit)) { show in
                        ShowCardButton(show: show, path: $path).frame(width: 150)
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

extension View {
    /// A home screen section as a List row, without the list's own look.
    /// `spacing` is the space above and below it.
    func homeRow(spacing: CGFloat = 14) -> some View {
        self
            .listRowInsets(EdgeInsets(top: spacing, leading: 0, bottom: spacing, trailing: 0))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .selectionDisabled()
    }
}
