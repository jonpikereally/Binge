//
//  ProfileModels.swift
//  Binge
//
//  The people who watch on this Mac or iPad (SwiftData). Everyone shares the
//  same library; each has their own progress, watched marks and audio and
//  subtitle choices.
//
//  Whoever is watching now has their progress on the Episode and Show records
//  themselves, where every screen reads it. Everyone else's is put away in
//  SavedProgress and SavedTracks records. Switching swaps the two in a single
//  save (see Profiles).
//

import Foundation
import SwiftData
import SwiftUI

@Model
final class Profile {
    @Attribute(.unique) var id: UUID
    var name: String
    /// A ProfileColor, by name.
    var colorName: String
    var createdAt: Date
    /// True for the one profile whose progress is on the episodes now. Kept in
    /// the library rather than in settings so it always changes together with
    /// the progress.
    var isActive: Bool

    /// What's put away while someone else is watching. Empty for the active profile.
    @Relationship(deleteRule: .cascade, inverse: \SavedProgress.profile)
    var savedProgress: [SavedProgress] = []
    @Relationship(deleteRule: .cascade, inverse: \SavedTracks.profile)
    var savedTracks: [SavedTracks] = []

    init(name: String, color: ProfileColor, isActive: Bool = false, createdAt: Date = .now) {
        self.id = UUID()
        self.name = name
        self.colorName = color.rawValue
        self.createdAt = createdAt
        self.isActive = isActive
    }

    var color: ProfileColor { ProfileColor(rawValue: colorName) ?? .red }

    /// The letter in the profile's circle.
    var initial: String { name.first.map { String($0).uppercased() } ?? "?" }
}

/// One person's progress in one episode, while someone else is watching.
@Model
final class SavedProgress {
    var profile: Profile?
    var episode: Episode?
    var positionMs: Int
    var isWatched: Bool
    var watchedAt: Date?
    var lastPlayedAt: Date?

    init(from episode: Episode) {
        positionMs = episode.positionMs
        isWatched = episode.isWatched
        watchedAt = episode.watchedAt
        lastPlayedAt = episode.lastPlayedAt
    }
}

/// One person's audio and subtitle choice for a show, while someone else is watching.
@Model
final class SavedTracks {
    var profile: Profile?
    var show: Show?
    var audio: String?
    var subtitle: String?

    init(from show: Show) {
        audio = show.preferredAudioTrack
        subtitle = show.preferredSubtitleTrack
    }
}

/// The colours a profile's circle can have.
enum ProfileColor: String, CaseIterable, Identifiable {
    case red, blue, green, orange, purple, teal, pink

    var id: String { rawValue }
    var label: String { rawValue.capitalized }

    var color: Color {
        switch self {
        case .red: .red
        case .blue: .blue
        case .green: .green
        case .orange: .orange
        case .purple: .purple
        case .teal: .teal
        case .pink: .pink
        }
    }
}
