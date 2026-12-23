import SwiftUI

struct MarkdownView: View {
    var text: String

    var body: some View { MarkdownBlocks(blocks: Markdown.parse(text)) }
}

struct MarkdownBlocks: View {
    var blocks: [MarkdownBlock]

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in view(for: block) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func view(for block: MarkdownBlock) -> some View {
        switch block {
        case .heading(let level, let text):
            Prose(text: text).font(.system(size: level == 1 ? 18 : level == 2 ? 16 : 14, weight: .semibold)).padding(.top, 3)
        case .paragraph(let text):
            Prose(text: text)
        case .code(let language, let text):
            CodeBlock(language: language, text: text)
        case .list(let items):
            let rightToLeft = items.first.map { Markdown.isRightToLeft($0.text) } ?? false
            VStack(alignment: .leading, spacing: 5) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        // The invisible mark puts the dot of "1." on the correct side in Hebrew and Arabic.
                        Text(verbatim: rightToLeft ? "\u{200F}\(item.marker)" : item.marker).foregroundStyle(.secondary).monospacedDigit().frame(minWidth: 12, alignment: .trailing)
                        Text(Markdown.inline(item.text)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.leading, CGFloat(item.level) * 16)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .environment(\.layoutDirection, rightToLeft ? .rightToLeft : .leftToRight)
        case .quote(let blocks):
            AnyView(MarkdownBlocks(blocks: blocks))
                .foregroundStyle(.secondary)
                .padding(.leading, 12)
                .overlay(alignment: .leading) { Capsule().fill(Theme.line).frame(width: 3) }
                .environment(\.layoutDirection, Markdown.isRightToLeft(blocks) ? .rightToLeft : .leftToRight)
        case .table(let header, let rows):
            MarkdownTable(header: header, rows: rows)
        case .rule:
            Divider().padding(.vertical, 3)
        }
    }
}

/// A run of text that follows its own writing direction.
private struct Prose: View {
    var text: String

    var body: some View {
        Text(Markdown.inline(text))
            .textSelection(.enabled)
            .lineSpacing(2.5)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .environment(\.layoutDirection, Markdown.isRightToLeft(text) ? .rightToLeft : .leftToRight)
    }
}

private struct CodeBlock: View {
    var language: String
    var text: String
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(language.isEmpty ? "code" : language).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                Button(copied ? "Copied" : "Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                    copied = true
                    Task { try? await Task.sleep(for: .seconds(1.5)); copied = false }
                }
                .buttonStyle(.plain).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 11).padding(.top, 7).padding(.bottom, 3)
            // Long lines wrap, so a sideways swipe always moves the row of cards.
            Text(verbatim: text)
                .font(.system(size: 12, design: .monospaced))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 11).padding(.bottom, 10)
        }
        .background(Theme.code, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Theme.line) }
        .environment(\.layoutDirection, .leftToRight)
    }
}

private struct MarkdownTable: View {
    var header: [String]
    var rows: [[String]]

    var body: some View {
        Grid(alignment: .topLeading, horizontalSpacing: 14, verticalSpacing: 7) {
            GridRow { cells(header).fontWeight(.semibold) }
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                Divider()
                GridRow { cells(row) }
            }
        }
        .font(.system(size: 12))
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .environment(\.layoutDirection, Markdown.isRightToLeft([.table(header: header, rows: rows)]) ? .rightToLeft : .leftToRight)
        .background(Theme.well, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    private func cells(_ texts: [String]) -> some View {
        ForEach(Array(texts.enumerated()), id: \.offset) { _, text in
            Text(Markdown.inline(text)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        }
    }
}
