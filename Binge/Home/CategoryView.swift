//
//  CategoryView.swift
//  Binge
//
//  Everything in one category ("Movies", "Comedy Specials"…) as a poster
//  grid, with a search box, a genre filter and a choice of order. Home shows
//  a row of each category that leads here.
//
//  A ScrollView rather than a List like HomeView: only there does LazyVGrid
//  make just the cards in view. In a List row it makes hundreds at once, and
//  giving each line its own row stutters as the rows come in.
//

import SwiftData
import SwiftUI

/// Sorting and filtering a category. Apart from the view so it can be tested.
@MainActor
enum CategoryRules {
    enum Order: String, CaseIterable, Identifiable {
        case title = "A–Z"
        case newest = "Newest First"
        case oldest = "Oldest First"
        case added = "Recently Added"
        var id: String { rawValue }
    }

    /// What's in the library now, by category, in the order Home shows them.
    static func grouped(_ shows: [Show], isPresent: (Show) -> Bool = { $0.isPresent }) -> [(name: String, shows: [Show])] {
        Dictionary(grouping: shows.filter(isPresent), by: \.categoryName)
            .sorted { MediaCategory.inOrder($0.key, $1.key) }
            .map { ($0.key, sorted($0.value, by: .title)) }
    }

    static func sorted(_ shows: [Show], by order: Order) -> [Show] {
        let byTitle = shows.sorted { $0.sortTitle.localizedStandardCompare($1.sortTitle) == .orderedAscending }
        // Swift's sort keeps equal items in order, so ties stay A–Z.
        return switch order {
        case .title: byTitle
        case .newest: byTitle.sorted { ($0.year ?? .min) > ($1.year ?? .min) }
        case .oldest: byTitle.sorted { ($0.year ?? .max) < ($1.year ?? .max) }
        case .added: byTitle.sorted { $0.addedAt > $1.addedAt }
        }
    }

    static func genres(of show: Show) -> [String] {
        (show.genres ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// Titles with every word of `search` somewhere in their title, year,
    /// cast or director, and the genre if one's picked.
    static func matching(_ shows: [Show], search: String, genre: String?) -> [Show] {
        let words = ShowName.normalized(search).split(separator: " ")
        return shows.filter { show in
            if let genre, !genres(of: show).contains(genre) { return false }
            guard !words.isEmpty else { return true }
            let text = ShowName.normalized([show.displayTitle, show.cast, show.director].compactMap { $0 }.joined(separator: " "))
            return words.allSatisfy { text.contains($0) }
        }
    }
}

struct CategoryView: View {
    @Environment(Library.self) private var library
    let category: String
    @Binding var path: [LibraryRoute]

    @Query private var shows: [Show]
    @State private var search = ""
    @State private var genre: String?
    @AppStorage("categoryOrder") private var order = CategoryRules.Order.title

    var body: some View {
        let all = shows.filter { $0.categoryName == category && library.card(for: $0).isPresent }
        let genres = Set(all.flatMap(CategoryRules.genres)).sorted()
        let shown = CategoryRules.sorted(CategoryRules.matching(all, search: search, genre: genre), by: order)

        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(spacing: 12) {
                    TextField("Search", text: $search, prompt: Text("Search \(category)"))
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 280)
                        .help("Search titles, years, cast and directors")
                    if !genres.isEmpty {
                        Picker("Genre", selection: $genre) {
                            Text("All Genres").tag(String?.none)
                            ForEach(genres, id: \.self) { Text($0).tag(Optional($0)) }
                        }
                        .labelsHidden()
                        .fixedSize()
                        .help("Show one genre")
                    }
                    Picker("Order", selection: $order) {
                        ForEach(CategoryRules.Order.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                    .help("Choose the order")
                    Spacer(minLength: 0)
                    Text(shown.count == all.count ? "\(all.count)" : "\(shown.count) of \(all.count)")
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }

                if shown.isEmpty && !all.isEmpty {
                    ContentUnavailableView("Nothing matches", systemImage: "magnifyingglass",
                                           description: Text("Try a different search or genre."))
                } else {
                    ShowGrid(shows: shown, path: $path)
                }
                MiniPlayerSpace()
            }
            .padding(.horizontal, HomeView.margin)
            .padding(.vertical, 14)
        }
        .overlay {
            if all.isEmpty {
                ContentUnavailableView("Nothing in \(category) right now", systemImage: "film.stack",
                                       description: Text("A rescan may have moved its titles. Go back to see the rest."))
            }
        }
        .navigationTitle(category)
        .toolbar { LibraryToolbar() }
    }
}

/// Poster cards in a grid, made as they scroll into view. Only for use
/// straight inside a ScrollView.
struct ShowGrid: View {
    let shows: [Show]
    @Binding var path: [LibraryRoute]

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 190), spacing: 18, alignment: .top)],
                  alignment: .leading, spacing: 22) {
            ForEach(shows) { ShowCardButton(show: $0, path: $path) }
        }
    }
}

/// The same grid for a List (Home, when there's only one category): each line
/// of cards is its own row.
struct ShowGridRows: View {
    let shows: [Show]
    /// How many cards fit across (measuresPosterColumns); 0 until that's known.
    let columns: Int
    @Binding var path: [LibraryRoute]

    private nonisolated static let spacing: CGFloat = 18
    private nonisolated static let cardWidth: ClosedRange<CGFloat> = 150...190

    var body: some View {
        if columns > 0 {
            ForEach(Self.lines(of: shows.count, columns: columns), id: \.lowerBound) { line in
                HStack(alignment: .top, spacing: Self.spacing) {
                    ForEach(shows[line]) { show in
                        ShowCardButton(show: show, path: $path)
                            .frame(maxWidth: Self.cardWidth.upperBound)
                    }
                    // Keeps the last line's cards as wide as the others.
                    ForEach(line.count..<max(columns, line.count), id: \.self) { _ in
                        Color.clear.frame(maxWidth: Self.cardWidth.upperBound).frame(height: 0)
                            .accessibilityHidden(true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, HomeView.margin)
                .homeRow(spacing: 11)
            }
        }
    }

    /// How many cards fit across a list this wide.
    nonisolated static func columns(width: CGFloat) -> Int {
        guard width > 0 else { return 0 }
        return max(1, Int((width - 2 * HomeView.margin + spacing) / (cardWidth.lowerBound + spacing)))
    }

    /// Which shows are on each line.
    nonisolated static func lines(of count: Int, columns: Int) -> [Range<Int>] {
        guard columns > 0 else { return [] }
        return stride(from: 0, to: count, by: columns).map { $0..<min($0 + columns, count) }
    }
}

extension View {
    /// Keeps `columns` at how many poster cards fit across this list.
    func measuresPosterColumns(_ columns: Binding<Int>) -> some View {
        onGeometryChange(for: Int.self) { ShowGridRows.columns(width: $0.size.width) } action: { columns.wrappedValue = $0 }
    }
}

/// A button rather than a NavigationLink: inside a List row, links aren't
/// separate accessibility elements, so VoiceOver couldn't reach a show.
struct ShowCardButton: View {
    let show: Show
    @Binding var path: [LibraryRoute]

    var body: some View {
        Button { path.append(.show(key: show.key)) } label: {
            ShowCard(show: show)
        }
        .buttonStyle(.plain)
        .help("Open \(show.displayTitle)")
        .accessibilityLabel(show.displayTitle)
    }
}
