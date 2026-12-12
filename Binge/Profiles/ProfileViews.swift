//
//  ProfileViews.swift
//  Binge
//
//  "Who's watching?" when Binge opens, the profile menu in the toolbar, and
//  Settings → Profiles.
//

import SwiftUI

/// Settings tabs, so other screens can open Settings on the right one.
enum SettingsTab: String {
    case library, profiles, playback, artwork, about
    static let key = "settings.tab"
}

/// A coloured circle with the profile's initial.
struct ProfileAvatar: View {
    let profile: Profile
    var size: CGFloat = 28

    var body: some View {
        Circle()
            .fill(profile.color.color.gradient)
            .frame(width: size, height: size)
            .overlay {
                Text(profile.initial)
                    .font(.system(size: size * 0.45, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
            }
            .accessibilityHidden(true)
    }
}

/// Shown when Binge opens and there's more than one profile.
struct ProfilePickerView: View {
    @Environment(Profiles.self) private var profiles

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 36) {
                    Text("Who's watching?")
                        .font(.largeTitle.weight(.bold))
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 130, maximum: 160), spacing: 24)], spacing: 28) {
                        ForEach(profiles.all) { profile in
                            Button { profiles.choose(profile) } label: {
                                VStack(spacing: 12) {
                                    ProfileAvatar(profile: profile, size: 104)
                                    Text(profile.name)
                                        .font(.title3)
                                        .lineLimit(1)
                                }
                                .frame(maxWidth: .infinity)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help("Watch as \(profile.name)")
                            .accessibilityLabel(profile.name)
                        }
                    }
                    // Keeps a few profiles together in the middle.
                    .frame(maxWidth: CGFloat(min(profiles.all.count, 4)) * 170)
                }
                .padding(40)
                .frame(maxWidth: .infinity)
            }
            .defaultScrollAnchor(.center)
            .navigationTitle(AppInfo.name)
            // Also keeps the window's toolbar the same height as the
            // library's, so the library isn't offset when it appears.
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    ManageProfilesButton(title: "Manage Profiles", systemImage: "person.2")
                }
            }
        }
    }
}

/// The toolbar's menu: who's watching, and switching to someone else.
struct ProfileMenu: View {
    @Environment(Profiles.self) private var profiles

    var body: some View {
        Menu {
            Section("Who's watching?") {
                ForEach(profiles.all) { profile in
                    Toggle(profile.name, isOn: Binding(
                        get: { profile.persistentModelID == profiles.active?.persistentModelID },
                        set: { _ in profiles.choose(profile) }
                    ))
                }
            }
            Divider()
            ManageProfilesButton(title: "Add or Edit Profiles…", systemImage: "person.badge.plus")
        } label: {
            Label(profiles.active?.name ?? "Profiles", systemImage: "person.crop.circle")
                .labelStyle(.titleAndIcon)
        }
        .help("Watching as \(profiles.active?.name ?? "nobody"). Switch to someone else, or add a profile")
    }
}

/// Opens Settings on the Profiles tab.
struct ManageProfilesButton: View {
    let title: String
    let systemImage: String
    @AppStorage(SettingsTab.key) private var tab = SettingsTab.library
    #if os(macOS)
    @Environment(\.openSettings) private var openSettings
    #else
    @Environment(SettingsSheet.self) private var settingsSheet
    #endif

    var body: some View {
        Button {
            tab = .profiles
            #if os(macOS)
            openSettings()
            #else
            settingsSheet.isShown = true
            #endif
        } label: {
            Label(title, systemImage: systemImage)
        }
        .help("Add, rename or remove the people who watch here")
    }
}

// MARK: - Settings → Profiles

struct ProfilesSettingsView: View {
    @Environment(Profiles.self) private var profiles
    #if os(macOS)
    @Environment(\.openWindow) private var openWindow
    #endif
    @State private var newName = ""
    @State private var removing: Profile?

    var body: some View {
        Form {
            Section {
                ForEach(profiles.all) { profile in
                    ProfileSettingsRow(profile: profile, onRemove: { removing = profile }, showErrors: showErrors)
                }
            } header: {
                Text("Profiles")
            } footer: {
                Text("Everyone shares the same library. Each person has their own Continue Watching, Next Up, watched marks, and audio and subtitle choices. With more than one profile, Binge asks who's watching when it opens. Profiles have no passwords, and each Mac or iPad keeps its own.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Section {
                HStack {
                    TextField("Name", text: $newName, prompt: Text("Name"))
                        .labelsHidden()
                        .onSubmit(add)
                    Button("Add Profile", action: add)
                        .disabled(!profiles.isNameAvailable(newName))
                }
            } header: {
                Text("Add someone")
            } footer: {
                if !newName.trimmingCharacters(in: .whitespaces).isEmpty, !profiles.isNameAvailable(newName) {
                    Text("There's already a profile with that name.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .confirmationDialog(
            "Remove “\(removing?.name ?? "")”?",
            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
            presenting: removing
        ) { profile in
            Button("Remove Profile", role: .destructive) { showErrors(profiles.remove(profile)) }
        } message: { _ in
            Text("Their watch progress and watched marks are deleted for good. Your shows and everyone else's progress stay.")
        }
    }

    private func add() {
        guard profiles.isNameAvailable(newName) else { return }
        let added = profiles.add(name: newName)
        if added { newName = "" }
        showErrors(added)
    }

    /// Errors show in the Mac's main window, so bring it forward after one.
    private func showErrors(_ worked: Bool) {
        #if os(macOS)
        if !worked { openWindow(id: WindowID.main) }
        #endif
    }
}

private struct ProfileSettingsRow: View {
    @Environment(Profiles.self) private var profiles
    let profile: Profile
    var onRemove: () -> Void
    var showErrors: (Bool) -> Void

    @State private var name = ""
    @FocusState private var isEditing: Bool

    var body: some View {
        let isActive = profile.persistentModelID == profiles.active?.persistentModelID

        HStack(spacing: 12) {
            Menu {
                ForEach(ProfileColor.allCases) { color in
                    Toggle(color.label, isOn: Binding(
                        get: { profile.color == color },
                        set: { _ in showErrors(profiles.setColor(color, for: profile)) }
                    ))
                }
            } label: {
                ProfileAvatar(profile: profile)
            }
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Change the colour")
            .accessibilityLabel("Colour for \(profile.name)")

            TextField("Name", text: $name, prompt: Text("Name"))
                .labelsHidden()
                .focused($isEditing)
                .onSubmit(commitName)
                .onChange(of: isEditing) { _, editing in if !editing { commitName() } }

            if isActive {
                Text("Watching now")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Button("Switch") { showErrors(profiles.choose(profile)) }
                    .buttonStyle(.borderless)
                    .help("Watch as \(profile.name). Anything playing stops, with its place saved")
            }

            Button(role: .destructive, action: onRemove) {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .disabled(profiles.all.count < 2)
            .help(profiles.all.count < 2 ? "Binge needs at least one profile" : "Remove \(profile.name)")
            .accessibilityLabel("Remove \(profile.name)")
        }
        .onAppear { name = profile.name }
    }

    /// Saves the new name, or puts the old one back if it can't be used.
    private func commitName() {
        if name != profile.name, profiles.isNameAvailable(name, for: profile) {
            showErrors(profiles.rename(profile, to: name))
        }
        name = profile.name
    }
}
