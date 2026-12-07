//
//  ErrorListView.swift
//  Binge
//
//  Help → Binge Error List: every code from ErrorCatalog.swift, grouped by
//  area, searchable, with the code the user came from highlighted.
//

import AppKit
import SwiftUI

struct ErrorListView: View {
    @Environment(ErrorCenter.self) private var errors
    @State private var search = ""
    @State private var copied = false

    private var matchingCodes: [ErrorCode] {
        let query = search.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return ErrorCode.allCases }
        return ErrorCode.allCases.filter { code in
            [code.rawValue, code.title, code.meaning, code.fix]
                .contains { $0.localizedCaseInsensitiveContains(query) }
        }
    }

    var body: some View {
        ScrollViewReader { proxy in
            List {
                Section {
                    Text("Every error in Binge shows a code like BG-101. Find it here to see what it means and what to try.")
                    Text("To get help from an AI assistant: click **Copy Error Details** on the error, paste that in, then click **Copy Whole List** above and paste this list too.")
                        .foregroundStyle(.secondary)
                    Link("This list is also online: \(ErrorHelp.publicListURL.absoluteString)", destination: ErrorHelp.publicListURL)
                        .help("Opens the public Binge error list on GitHub in your browser.")
                }

                ForEach(ErrorArea.allCases) { area in
                    let codes = matchingCodes.filter { $0.area == area }
                    if !codes.isEmpty {
                        Section(area.name) {
                            ForEach(codes) { code in
                                ErrorListRow(code: code, isHighlighted: code == errors.highlightedCode)
                                    .id(code)
                            }
                        }
                    }
                }
            }
            .searchable(text: $search, placement: .toolbar, prompt: "Search codes or words")
            .toolbar {
                Button(copied ? "Copied" : "Copy Whole List") {
                    let pasteboard = NSPasteboard.general
                    pasteboard.clearContents()
                    pasteboard.setString(ErrorHelp.listAsText, forType: .string)
                    copied = true
                }
                .help("Copies every code with its meaning and fix as plain text.")
            }
            .onAppear { scrollToHighlight(proxy) }
            .onChange(of: errors.highlightedCode) { scrollToHighlight(proxy) }
        }
        .frame(minWidth: 560, minHeight: 400)
    }

    private func scrollToHighlight(_ proxy: ScrollViewProxy) {
        guard let code = errors.highlightedCode else { return }
        search = ""
        // Centre it: anchoring to the top tucks the row under its section header.
        withAnimation { proxy.scrollTo(code, anchor: .center) }
    }
}

private struct ErrorListRow: View {
    let code: ErrorCode
    let isHighlighted: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Text(code.rawValue)
                .font(.body.monospaced().bold())
                .textSelection(.enabled)
                .frame(width: 70, alignment: .leading)
            VStack(alignment: .leading, spacing: 4) {
                Text(code.title).bold()
                Text(code.meaning)
                    .fixedSize(horizontal: false, vertical: true)
                Text("What to try: \(code.fix)")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .textSelection(.enabled)
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 6)
        .background(
            isHighlighted ? Color.accentColor.opacity(0.18) : .clear,
            in: RoundedRectangle(cornerRadius: 6)
        )
    }
}
