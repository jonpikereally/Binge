//
//  MediaTracks.swift
//  Binge
//
//  Audio and subtitle tracks, and how a remembered choice is found again in
//  the next episode's file.
//
//  Binge remembers your last audio and subtitle choice per show (on the Show
//  record). Track numbers differ from file to file, so the choice is kept by
//  the name VLC gives the track, such as "Commentary - [French]" or
//  "Track 1 - [English]", and matched in the next file by:
//    1. the same name;
//    2. the same title, when the track has a real title ("Commentary");
//    3. the same language ("[English]").
//  If nothing matches, VLC's own default is left alone.
//

import Foundation

/// One audio or subtitle track as VLC lists it.
struct MediaTrack: Identifiable, Equatable, Sendable {
    /// VLC's id for the track, used to select it. -1 is "off" for subtitles.
    let id: Int32
    let name: String
}

/// What to pick when a show's next episode starts.
struct TrackPreference: Equatable, Sendable {
    /// The audio track's name, or nil to leave VLC's default.
    var audio: String?
    /// The subtitle track's name, `TrackPreference.subtitlesOff`, or nil to
    /// leave VLC's default.
    var subtitle: String?

    /// Stored in place of a name when you turned subtitles off.
    static let subtitlesOff = ""

    var isEmpty: Bool { audio == nil && subtitle == nil }
}

enum TrackMatcher {
    /// The track in `tracks` that best matches a remembered `name`, or nil.
    static func match(_ name: String, in tracks: [MediaTrack]) -> MediaTrack? {
        if let exact = tracks.first(where: { $0.name == name }) { return exact }

        let wanted = parts(of: name)
        if let title = wanted.title,
           let sameTitle = tracks.first(where: { parts(of: $0.name).title == title }) {
            return sameTitle
        }
        if let language = wanted.language,
           let sameLanguage = tracks.first(where: { parts(of: $0.name).language == language }) {
            return sameLanguage
        }
        return nil
    }

    /// Splits "Commentary - [French]" into a title and a language, both in
    /// lower case. VLC's made-up titles ("Track 2") don't count as titles.
    static func parts(of name: String) -> (title: String?, language: String?) {
        var title = name
        var language: String?
        if let open = name.range(of: "[", options: .backwards),
           let close = name.range(of: "]", options: .backwards), open.upperBound <= close.lowerBound {
            language = String(name[open.upperBound..<close.lowerBound])
            title = String(name[..<open.lowerBound])
        }
        title = title.trimmingCharacters(in: .whitespaces)
        if title.hasSuffix("-") { title = String(title.dropLast()).trimmingCharacters(in: .whitespaces) }

        let isPlaceholder = title.isEmpty
            || title.range(of: #"^(track|audio|subtitle|subtitles) ?\d*$"#, options: [.regularExpression, .caseInsensitive]) != nil
        return (isPlaceholder ? nil : title.lowercased(),
                language.map { $0.trimmingCharacters(in: .whitespaces).lowercased() }.flatMap { $0.isEmpty ? nil : $0 })
    }
}
