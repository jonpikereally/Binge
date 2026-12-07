//
//  AboutSettingsView.swift
//  Binge for iPad
//
//  Settings → About on the iPad: the version, build number and build date
//  (the Mac shows them in Binge → About Binge), and the error list (the
//  Mac's Help → Binge Error List).
//

import SwiftUI

struct AboutSettingsView: View {
    @State private var showsErrorList = false

    var body: some View {
        Form {
            Section {
                LabeledContent("Version", value: AppInfo.version)
                LabeledContent("Build", value: "\(AppInfo.buildNumber) (\(AppInfo.commit))")
                LabeledContent("Built", value: AppInfo.buildDate)
                LabeledContent("Playback", value: "VLCKit \(AppInfo.vlcKitVersion), libVLC \(AppInfo.libVLCVersion)")
            } header: {
                Text("Binge for iPad")
            } footer: {
                Text("Updates come from Xcode or TestFlight, not from inside Binge. Playback by VLCKit (LGPL).")
            }

            Section {
                Button("Binge Error List") { showsErrorList = true }
                Link("Binge Error List Online", destination: ErrorHelp.publicListURL)
                Link("Binge on GitHub",
                     destination: URL(string: "https://github.com/jonpikereally/Binge") ?? ErrorHelp.publicListURL)
            } header: {
                Text("Help")
            } footer: {
                Text("Every error in Binge shows a code like BG-101. The list says what each one means and what to try.")
            }
        }
        .formStyle(.grouped)
        .sheet(isPresented: $showsErrorList) {
            NavigationStack {
                ErrorListView()
                    .navigationTitle("Binge Error List")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { showsErrorList = false }
                        }
                    }
            }
        }
    }
}
