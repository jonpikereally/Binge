//
//  Profiles.swift
//  Binge
//
//  Who's watching: adds, renames, removes and switches profiles.
//
//  There's always at least one profile. The first time this version opens,
//  it makes one called "Me", which keeps all the progress already in the library.
//
//  Switching closes the player first (saving the place for whoever was
//  watching), then puts their progress away and brings the other person's
//  out, all in one save. If that save fails, nothing changes (BG-302).
//

import Foundation
import SwiftData

@MainActor
@Observable
final class Profiles {
    /// Everyone, in the order they were added.
    private(set) var all: [Profile] = []
    /// Who's watching now. Nil only if the library couldn't be read.
    private(set) var active: Profile?
    /// True from launch until someone is picked, when there's more than one
    /// profile: the window shows "Who's watching?".
    private(set) var needsChoice = false

    /// Closes the player, so the place is saved for the right person.
    @ObservationIgnored var closePlayer: () -> Void = {}

    /// Held on to because its container has to outlive the profiles read from it.
    @ObservationIgnored private let library: Library
    private var context: ModelContext { library.context }
    @ObservationIgnored private let errors: ErrorCenter

    static let firstName = "Me"
    static let maxNameLength = 30

    init(library: Library, errors: ErrorCenter) {
        self.library = library
        self.errors = errors
        change("Setting up profiles") {
            let existing = try fetchAll()
            if existing.isEmpty {
                context.insert(Profile(name: Self.firstName, color: .red, isActive: true))
            } else if !existing.contains(where: \.isActive) {
                existing.first?.isActive = true
            }
        }
        needsChoice = all.count > 1
    }

    // MARK: - Switching

    /// Makes `profile` the one who's watching. Returns false if it couldn't be saved.
    @discardableResult
    func choose(_ profile: Profile) -> Bool {
        if profile.persistentModelID != active?.persistentModelID {
            closePlayer()
            guard change("Switching to \(profile.name)", { try swap(to: profile) }) else { return false }
        }
        needsChoice = false
        return true
    }

    /// Puts the current progress away under the active profile and brings out `profile`'s.
    private func swap(to profile: Profile) throws {
        let current = try fetchAll().first(where: \.isActive)

        for episode in try context.fetch(FetchDescriptor<Episode>()) where episode.hasWatchHistory {
            if let current {
                let saved = SavedProgress(from: episode)
                context.insert(saved)
                saved.episode = episode
                saved.profile = current
            }
            episode.positionMs = 0
            episode.isWatched = false
            episode.watchedAt = nil
            episode.lastPlayedAt = nil
        }
        for show in try context.fetch(FetchDescriptor<Show>())
        where show.preferredAudioTrack != nil || show.preferredSubtitleTrack != nil {
            if let current {
                let saved = SavedTracks(from: show)
                context.insert(saved)
                saved.show = show
                saved.profile = current
            }
            show.preferredAudioTrack = nil
            show.preferredSubtitleTrack = nil
        }

        for saved in Array(profile.savedProgress) {
            if let episode = saved.episode {
                episode.positionMs = saved.positionMs
                episode.isWatched = saved.isWatched
                episode.watchedAt = saved.watchedAt
                episode.lastPlayedAt = saved.lastPlayedAt
            }
            context.delete(saved)
        }
        for saved in Array(profile.savedTracks) {
            if let show = saved.show {
                show.preferredAudioTrack = saved.audio
                show.preferredSubtitleTrack = saved.subtitle
            }
            context.delete(saved)
        }

        current?.isActive = false
        profile.isActive = true
    }

    // MARK: - Adding, changing and removing

    /// Whether a name can be used: not empty, and not someone else's.
    func isNameAvailable(_ name: String, for profile: Profile? = nil) -> Bool {
        let cleaned = Self.clean(name)
        guard !cleaned.isEmpty else { return false }
        return !all.contains {
            $0.persistentModelID != profile?.persistentModelID
                && $0.name.localizedCaseInsensitiveCompare(cleaned) == .orderedSame
        }
    }

    /// Adds someone, starting with nothing watched. Doesn't switch to them.
    @discardableResult
    func add(name: String) -> Bool {
        guard isNameAvailable(name) else { return false }
        let used = Set(all.map(\.color))
        let color = ProfileColor.allCases.first { !used.contains($0) }
            ?? ProfileColor.allCases[all.count % ProfileColor.allCases.count]
        return change("Adding a profile") {
            context.insert(Profile(name: Self.clean(name), color: color))
        }
    }

    @discardableResult
    func rename(_ profile: Profile, to name: String) -> Bool {
        guard isNameAvailable(name, for: profile) else { return false }
        return change("Renaming a profile") { profile.name = Self.clean(name) }
    }

    @discardableResult
    func setColor(_ color: ProfileColor, for profile: Profile) -> Bool {
        change("Changing a profile's colour") { profile.colorName = color.rawValue }
    }

    /// Removes someone and their progress for good. The last profile can't be
    /// removed; removing whoever is watching switches to the first one left.
    @discardableResult
    func remove(_ profile: Profile) -> Bool {
        guard let other = all.first(where: { $0.persistentModelID != profile.persistentModelID }) else { return false }
        let wasActive = profile.persistentModelID == active?.persistentModelID
        if wasActive { closePlayer() }
        let removed = change("Removing a profile") {
            if wasActive { try swap(to: other) }
            context.delete(profile)
        }
        if removed, all.count < 2 { needsChoice = false }
        return removed
    }

    // MARK: - Helpers

    private static func clean(_ name: String) -> String {
        String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxNameLength))
    }

    private func fetchAll() throws -> [Profile] {
        try context.fetch(FetchDescriptor<Profile>(sortBy: [SortDescriptor(\.createdAt)]))
    }

    /// Makes a change and saves it, or undoes it and reports BG-302.
    @discardableResult
    private func change(_ what: String, _ work: () throws -> Void) -> Bool {
        defer { library.cardsChanged() }
        do {
            // Anything waiting to be saved goes first, so undoing this
            // change can't undo that too.
            if context.hasChanges { try context.save() }
            try work()
            try context.save()
            let profiles = try fetchAll()
            all = profiles
            active = profiles.first(where: \.isActive)
            return true
        } catch {
            context.rollback()
            errors.report(.profileSaveFailed, detail: "\(what) failed: \(error)")
            return false
        }
    }
}
