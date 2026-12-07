//
//  ErrorSheet.swift
//  Binge
//
//  The sheet that shows one error: code, what happened, details, what to try.
//  Every piece of text has a tooltip pointing at the Error List.
//

import SwiftUI

struct ErrorSheet: View {
    let error: BingeError

    @Environment(ErrorCenter.self) private var errors
    #if os(macOS)
    @Environment(\.openWindow) private var openWindow
    #else
    @State private var showsList = false
    #endif
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false

    var body: some View {
        let tip = ErrorHelp.tooltip(for: error.code)

        #if os(macOS)
        content(tip: tip)
            .frame(width: 480)
        #else
        ScrollView {
            content(tip: tip)
        }
        .sheet(isPresented: $showsList) {
            NavigationStack {
                ErrorListView()
                    .navigationTitle("Binge Error List")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { showsList = false }
                        }
                    }
            }
        }
        #endif
    }

    private func content(tip: String) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 34))
                    .foregroundStyle(.yellow)
                    .help(tip)
                VStack(alignment: .leading, spacing: 3) {
                    Text(error.code.title)
                        .font(.headline)
                        .help(tip)
                    Text("Error code \(error.code.rawValue)")
                        .font(.subheadline.monospaced())
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .help(tip)
                }
            }

            Text(error.code.meaning)
                .fixedSize(horizontal: false, vertical: true)
                .help(tip)

            if !error.detail.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Details")
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                        .help(tip)
                    Text(error.detail)
                        .font(.callout.monospaced())
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
                        .help(tip)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("What to try")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                    .help(tip)
                Text(error.code.fix)
                    .fixedSize(horizontal: false, vertical: true)
                    .help(tip)
            }

            HStack {
                Button("Open Error List") {
                    errors.highlightedCode = error.code
                    #if os(macOS)
                    openWindow(id: WindowID.errorList)
                    #else
                    showsList = true
                    #endif
                }
                .help("Opens Help → Binge Error List at \(error.code.rawValue).")

                Button(copied ? "Copied" : "Copy Error Details") {
                    Clipboard.copy(error.copyableDetails)
                    copied = true
                }
                .help("Copies the code, details, app version and \(Platform.systemName) version, ready to paste into an AI assistant.")

                Spacer()

                Button("OK") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.top, 4)
        }
        .padding(20)
    }
}
