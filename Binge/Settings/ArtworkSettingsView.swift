//
//  ArtworkSettingsView.swift
//  Binge
//
//  Settings → Artwork: the TMDB key (checked with TMDB, then kept in the
//  Keychain), the latest artwork problem, and the artwork cache.
//
//  The key field never shows the saved key: reading it would make macOS ask
//  for Keychain access just for opening Settings.
//

import SwiftUI

struct ArtworkSettingsView: View {
    @Environment(Artwork.self) private var artwork
    @State private var keyText = ""
    @State private var isChecking = false
    /// The result of the last Save Key or Remove Key click.
    @State private var keyProblem: BingeError?
    @State private var justSaved = false
    @State private var cacheSize: Int64?

    private static let apiSettings = URL(string: "https://www.themoviedb.org/settings/api")!

    var body: some View {
        Form {
            Section {
                SecureField("TMDB key", text: $keyText,
                            prompt: Text(artwork.hasKey ? "Saved. Paste a new key to replace it." : "API Key or API Read Access Token"))
                    .onSubmit(saveKey)
                    .onChange(of: keyText) { justSaved = false }
                HStack(alignment: .firstTextBaseline) {
                    keyStatus
                        .font(.caption)
                    Spacer()
                    if isChecking {
                        ProgressView().controlSize(.small)
                    }
                    if artwork.hasKey {
                        Button("Remove Key") {
                            keyProblem = artwork.removeKey()
                            justSaved = false
                        }
                        .help("Delete the key from your Keychain. Artwork already saved from TMDB stays.")
                    }
                    Button("Save Key", action: saveKey)
                        .disabled(keyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isChecking)
                        .help("Check the key with TMDB, then keep it in your Keychain")
                }
            } header: {
                Text("TMDB posters and episode stills")
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    Text("With a key, Binge uses TMDB's posters and episode stills. Without one, and for shows TMDB doesn't have, it uses a frame from the video file. A free key comes from your themoviedb.org account, under Settings → API: the API Key and the API Read Access Token both work. Binge keeps it in your Keychain.")
                    Link("Open TMDB's API settings", destination: Self.apiSettings)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }

            if let problem = artwork.lastProblem {
                Section {
                    ProblemLine(error: problem)
                } header: {
                    Text("Latest problem")
                } footer: {
                    Text("Meanwhile Binge uses frames from your video files.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                LabeledContent("Saved artwork",
                               value: cacheSize.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? "…")
                HStack {
                    Spacer()
                    Button("Refresh All Artwork") {
                        artwork.refreshAll()
                        Task { cacheSize = await artwork.cacheSize() }
                    }
                    .help("Forget every saved poster, still and TMDB match, and fetch them again")
                }
            } header: {
                Text("Artwork cache")
            } footer: {
                Text("Refresh if a show has the wrong poster after you rename its folder, or to pick up new artwork from TMDB.\n\nThis product uses the TMDB API but is not endorsed or certified by TMDB.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .formStyle(.grouped)
        .task(id: artwork.generation) { cacheSize = await artwork.cacheSize() }
    }

    @ViewBuilder
    private var keyStatus: some View {
        if let keyProblem {
            ProblemLine(error: keyProblem)
        } else if justSaved {
            Label("Key checked with TMDB and saved", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
        } else if artwork.hasKey {
            Text("A key is saved in your Keychain.").foregroundStyle(.secondary)
        } else {
            Text("No key: Binge uses frames from your video files.").foregroundStyle(.secondary)
        }
    }

    private func saveKey() {
        let key = keyText
        guard !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !isChecking else { return }
        isChecking = true
        keyProblem = nil
        Task {
            keyProblem = await artwork.saveKey(key)
            isChecking = false
            if keyProblem == nil {
                keyText = ""
                justSaved = true
            }
        }
    }
}

/// "TMDB didn't accept your API key · BG-501" with the Error List tooltip,
/// and a Details button for the error sheet (Copy Error Details, Open Error List).
private struct ProblemLine: View {
    @Environment(ErrorCenter.self) private var errors
    let error: BingeError

    var body: some View {
        HStack(spacing: 8) {
            Label("\(error.code.title) · \(error.code.rawValue)", systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .help("\(error.detail.isEmpty ? "" : error.detail + "\n\n")\(ErrorHelp.tooltip(for: error.code))")
            Button("Details") { errors.show(error) }
                .controlSize(.small)
                .help("Show this error's details, with Copy Error Details and a link to the Error List.")
        }
    }
}
