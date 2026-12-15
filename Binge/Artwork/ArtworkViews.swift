//
//  ArtworkViews.swift
//  Binge
//
//  A show's poster and an episode's still, as views. Each shows a coloured
//  tile with the show's name (the colour worked out from the name, so it's
//  the same every time) until Artwork finds a picture, then fades the
//  picture in. Frame-grab posters keep the show's name along the bottom.
//
//  The caller sets the shape: `.aspectRatio(2 / 3, contentMode: .fit)` for
//  posters, 16 / 9 for stills, plus any clipping.
//

#if os(macOS)
import AppKit
#else
import UIKit
#endif
import SwiftUI

/// A show's poster.
struct ShowPoster: View {
    @Environment(Artwork.self) private var artwork
    let show: Show
    var titleFont: Font = .title3

    @State private var loaded: ArtworkImage?

    var body: some View {
        // Remembered pictures show at once, so scrolling back doesn't flash the placeholder.
        let picture = loaded ?? artwork.rememberedPoster(for: show)
        ArtworkPlaceholder(title: show.title, seed: show.key, titleFont: titleFont, showsTitle: picture == nil)
            .overlay {
                if let loaded = picture {
                    ArtworkPicture(image: loaded.image)
                        .overlay(alignment: .bottom) {
                            if loaded.source == .frame { FrameTitle(title: show.title, font: titleFont) }
                        }
                        .transition(.opacity)
                }
            }
            .animation(.easeIn(duration: 0.25), value: loaded != nil)
            .task(id: LoadKey(id: "\(show.key)|\(show.posterPath ?? "")", generation: artwork.generation)) {
                loaded = await artwork.poster(for: show)
            }
    }
}

/// An episode's still.
struct EpisodeStill: View {
    @Environment(Artwork.self) private var artwork
    let episode: Episode
    var titleFont: Font = .headline

    @State private var loaded: ArtworkImage?

    var body: some View {
        let picture = loaded ?? artwork.rememberedStill(for: episode)
        ArtworkPlaceholder(title: episode.show?.title ?? "Unsorted",
                           seed: episode.show?.key ?? episode.folderPath, titleFont: titleFont, showsTitle: picture == nil)
            .overlay {
                if let loaded = picture {
                    ArtworkPicture(image: loaded.image)
                        .transition(.opacity)
                }
            }
            .animation(.easeIn(duration: 0.25), value: loaded != nil)
            .task(id: LoadKey(id: episode.path, generation: artwork.generation)) {
                loaded = await artwork.still(for: episode)
            }
    }
}

/// What a view's artwork task depends on: when either changes, it loads again.
private struct LoadKey: Hashable {
    let id: String
    let generation: Int
}

/// The picture, filling the frame it's given.
private struct ArtworkPicture: View {
    let image: PlatformImage

    var body: some View {
        Color.clear
            .overlay {
                Image(platformImage: image)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
            }
            .clipped()
            .accessibilityHidden(true)
    }
}

/// The show's name over the bottom of a frame-grab poster.
private struct FrameTitle: View {
    let title: String
    let font: Font

    var body: some View {
        Text(title)
            .font(font.weight(.bold))
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .lineLimit(2)
            .minimumScaleFactor(0.6)
            .padding(.horizontal, 8)
            .padding(.top, 28)
            .padding(.bottom, 10)
            .frame(maxWidth: .infinity)
            .background(LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .top, endPoint: .bottom))
            .shadow(color: .black.opacity(0.4), radius: 2, y: 1)
    }
}

// MARK: - Placeholder artwork

/// A coloured tile standing in for a show's poster or an episode still.
struct ArtworkPlaceholder: View {
    let title: String
    /// Used to pick the colour; the show's key, so each show keeps its colour.
    let seed: String
    var titleFont: Font = .title3
    /// False under a picture: text that shrinks to fit is slow to lay out.
    var showsTitle = true

    var body: some View {
        let hue = Self.hue(for: seed)
        LinearGradient(
            colors: [Color(hue: hue, saturation: 0.55, brightness: 0.55),
                     Color(hue: (hue + 0.07).truncatingRemainder(dividingBy: 1), saturation: 0.65, brightness: 0.25)],
            startPoint: .topLeading, endPoint: .bottomTrailing
        )
        .overlay {
            if showsTitle {
                Text(title)
                    .font(titleFont.weight(.bold))
                    .foregroundStyle(.white.opacity(0.92))
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .minimumScaleFactor(0.6)
                    .padding(12)
                    .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
            }
        }
    }

    /// A hue from 0 to 1 that depends only on the text. (Swift's own
    /// hashValue changes every launch, so it can't be used here.)
    static func hue(for seed: String) -> Double {
        var hash: UInt32 = 2_166_136_261   // FNV-1a
        for byte in seed.utf8 {
            hash = (hash ^ UInt32(byte)) &* 16_777_619
        }
        return Double(hash % 360) / 360
    }
}

