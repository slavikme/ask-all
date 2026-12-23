import SwiftUI

/// Three separate pieces of glass: the prompt bar, the providers and tools below it, and the tray with the answers.
struct PanelView: View {
    @Bindable var model: AppModel

    /// Width of the prompt bar, which keeps its place while the tray grows around it.
    static let barWidth: CGFloat = 720
    /// Clear space around the glass, so its shadow isn't cut off by the window's edge.
    static let margin: CGFloat = 28
    static let traySpacing: CGFloat = 12

    var body: some View {
        VStack(spacing: 10) {
            VStack(spacing: 10) {
                PromptBar(model: model)
                Shelf(model: model)
                Notices(model: model)
            }
            .frame(maxWidth: Self.barWidth)
            if model.isExpanded {
                Tray(model: model).transition(.asymmetric(insertion: .opacity.combined(with: .scale(scale: 0.97, anchor: .top)), removal: .identity))
            }
        }
        .animation(.spring(duration: 0.38, bounce: 0.16), value: model.isExpanded)
        .padding(Self.margin)
    }
}

private struct PromptBar: View {
    @Bindable var model: AppModel

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 30, style: .continuous) }

    private var placeholder: String {
        if model.providers.isEmpty { return "Turn on a provider in Settings first" }
        return model.threads.isEmpty ? "Ask everyone" : "Follow up with everyone"
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 14) {
            PrismMark(isActive: model.isBusy).frame(width: 34, height: 30).padding(.bottom, 4)
            PromptField(text: $model.draft, placeholder: placeholder, fontSize: 23, focusRequest: model.focusMain,
                        onSubmit: model.submit, onTab: completeMention, onRecall: model.recall)
                .padding(.bottom, 3)
            SendButton(isEmpty: model.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, isBusy: model.isBusy,
                       send: model.submit, stop: model.stopAll)
        }
        .padding(.leading, 20).padding(.trailing, 12).padding(.vertical, 12)
        .glass(in: shape)
        .overlay { SpectrumEdge(shape: shape, isActive: model.isBusy) }
    }

    private func completeMention() -> Bool {
        guard let text = Targeting.complete(model.draft, providers: model.providers) else { return false }
        model.draft = text
        return true
    }
}

/// Sends the prompt. While answers arrive and nothing is typed, it stops them instead.
private struct SendButton: View {
    var isEmpty: Bool
    var isBusy: Bool
    var send: () -> Void
    var stop: () -> Void

    var body: some View {
        let stops = isBusy && isEmpty
        Button(action: stops ? stop : send) {
            Image(systemName: stops ? "stop.fill" : "arrow.up")
                .font(.system(size: stops ? 13 : 16, weight: .bold))
                .contentTransition(.symbolEffect(.replace))
                .foregroundStyle(isEmpty && !stops ? AnyShapeStyle(.tertiary) : AnyShapeStyle(Theme.onInk))
                .frame(width: 36, height: 36)
                .background(isEmpty && !stops ? Theme.well : Theme.ink, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(PressStyle())
        .disabled(isEmpty && !stops)
        .animation(.smooth(duration: 0.2), value: isEmpty)
        .help(stops ? "Stop all (⌘.)" : "Send (Return)")
        .accessibilityLabel(stops ? "Stop all" : "Send")
    }
}

/// Who gets the prompt on the left, tools on the right.
private struct Shelf: View {
    var model: AppModel

    var body: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 10) {
                if !model.providers.isEmpty {
                    ViewThatFits(in: .horizontal) {
                        chips
                        ScrollView(.horizontal) { chips.padding(.trailing, 20) }
                            .scrollIndicators(.never)
                            .mask { HStack(spacing: 0) { Color.black; LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 28) } }
                    }
                    .clipShape(Capsule())
                    .glass(in: Capsule())
                }
                Spacer(minLength: 0)
                HStack(spacing: 2) {
                    if !model.threads.isEmpty, model.screen == .chat {
                        IconButton(symbol: "square.on.square", help: "Copy all answers (⇧⌘C)") { model.copyAll() }
                        IconButton(symbol: "square.and.pencil", help: "New chat (⌘N)") { model.newChat() }
                        IconButton(symbol: model.isPinned ? "pin.fill" : "pin", help: "Keep open when you click elsewhere", isOn: model.isPinned) { model.isPinned.toggle() }
                    }
                    IconButton(symbol: "clock.arrow.circlepath", help: "History (⌘Y)", isOn: model.screen == .history) {
                        if model.screen == .history { model.screen = .chat } else { model.showHistory() }
                    }
                    IconButton(symbol: "gearshape", help: "Settings (⌘,)") { model.openSettings() }
                }
                .padding(4)
                .glass(in: Capsule())
                .fixedSize()
            }
        }
    }

    private var chips: some View {
        HStack(spacing: 2) { ForEach(model.providers) { MentionChip(provider: $0, model: model) } }.padding(4)
    }
}

private struct Notices: View {
    var model: AppModel

    var body: some View {
        let texts = [model.warning, model.settingsProblem.map { "Using your last good settings. \($0)" }].compactMap { $0 }
        if !texts.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(texts, id: \.self) { text in
                    Label { Text(text) } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
                        .font(.system(size: 12.5, weight: .medium))
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 11)
            .glass(in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
    }
}

private struct Tray: View {
    var model: AppModel

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 30, style: .continuous)
        Group {
            if model.screen == .history {
                HistoryView(model: model).frame(maxWidth: PanelView.barWidth)
            } else {
                CardRow(model: model)
            }
        }
        .clipShape(shape)
        .glass(in: shape)
    }
}

/// Shows who will receive the prompt. Clicking adds or removes an @mention.
private struct MentionChip: View {
    var provider: ProviderConfig
    var model: AppModel
    @State private var isHovered = false

    var body: some View {
        let ids = model.target.providerIDs
        let receives = ids?.contains(provider.id) ?? true
        let color = Color(hex: provider.color)
        Button { model.toggleMention(provider) } label: {
            HStack(spacing: 6) {
                Circle().fill(color.gradient).frame(width: 9, height: 9)
                Text(provider.name).font(.system(size: 12.5, weight: .medium))
            }
            .padding(.horizontal, 11).frame(height: 28)
            .background(ids != nil && receives ? color.opacity(0.24) : isHovered ? Theme.well : .clear, in: Capsule())
            .opacity(receives ? 1 : 0.45)
            .contentShape(Capsule())
        }
        .buttonStyle(PressStyle())
        .onHover { isHovered = $0 }
        .animation(.smooth(duration: 0.18), value: ids)
        .help("Send only to \(provider.name) (@\(provider.id))")
        .accessibilityLabel("\(provider.name), \(receives ? "will be asked" : "won't be asked")")
    }
}

private struct CardRow: View {
    var model: AppModel
    @State private var position = ScrollPosition(edge: .leading)
    @State private var offset: CGFloat = 0
    @State private var limit: CGFloat = 0
    @State private var dragStart: CGFloat?

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: PanelView.traySpacing) {
                ForEach(Array(model.threads.enumerated()), id: \.element.id) { index, thread in
                    CardView(thread: thread, model: model, number: index + 1)
                        .frame(width: CGFloat(model.settings.cardWidth))
                        .id(thread.id)
                }
            }
            .padding(PanelView.traySpacing)
            .scrollTargetLayout()
        }
        .scrollPosition($position)
        .scrollIndicators(.automatic)
        .onScrollGeometryChange(for: [CGFloat].self) {
            [$0.contentOffset.x, max(0, $0.contentSize.width - $0.containerSize.width)]
        } action: { _, value in
            offset = value[0]
            limit = value[1]
        }
        // Dragging works on headers and gaps. Inside an answer, dragging selects text.
        .gesture(
            DragGesture(minimumDistance: 5, coordinateSpace: .global)
                .onChanged { drag in
                    if dragStart == nil { dragStart = offset }
                    position.scrollTo(x: min(max(0, dragStart! - drag.translation.width), limit))
                }
                .onEnded { drag in
                    let target = min(max(0, (dragStart ?? offset) - drag.predictedEndTranslation.width), limit)
                    dragStart = nil
                    withAnimation(.smooth(duration: 0.35)) { position.scrollTo(x: target) }
                })
        .onChange(of: model.focusCard) {
            if let id = model.focusedCard { withAnimation(.smooth(duration: 0.3)) { position.scrollTo(id: id, anchor: .center) } }
        }
    }
}

struct HistoryView: View {
    var model: AppModel
    @State private var search = ""
    @State private var isConfirmingClear = false

    private var shown: [ConversationRecord] {
        guard !search.isEmpty else { return model.savedConversations }
        return model.savedConversations.filter { record in
            record.threads.contains { $0.messages.contains { $0.text.localizedCaseInsensitiveContains(search) } }
        }
    }

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                TextField("Search past chats", text: $search).textFieldStyle(.roundedBorder)
                Button("Clear History…") { isConfirmingClear = true }.disabled(model.savedConversations.isEmpty)
            }
            if shown.isEmpty {
                ContentUnavailableView(
                    search.isEmpty ? "No past chats" : "Nothing found", systemImage: "clock",
                    description: Text(!search.isEmpty ? "No message contains “\(search)”." : model.settings.history.enabled
                        ? "Chats you have here are saved on this Mac only." : "History is turned off in Settings."))
            } else {
                ScrollView {
                    LazyVStack(spacing: 4) { ForEach(shown) { HistoryRow(record: $0, model: model) } }
                }
            }
        }
        .padding(18)
        .frame(maxHeight: .infinity)
        .confirmationDialog("Delete all past chats?", isPresented: $isConfirmingClear) {
            Button("Delete All", role: .destructive) { try? model.clearHistory() }
        } message: {
            Text("This removes \(Branding.name)'s copies. Claude Code, Grok Build and the websites keep their own history.")
        }
    }
}

private struct HistoryRow: View {
    var record: ConversationRecord
    var model: AppModel
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 10) {
            Button { model.open(record) } label: {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: record.title.replacingOccurrences(of: "\n", with: " ")).font(.system(size: 13, weight: .medium)).lineLimit(1)
                        Text(record.updatedAt.formatted(.relative(presentation: .named))).font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    HStack(spacing: 4) {
                        ForEach(record.threads, id: \.providerID) { thread in
                            ProviderBadge(provider: model.settings.providers.first { $0.id == thread.providerID }
                                ?? ProviderConfig(id: thread.providerID, name: thread.providerName, kind: thread.kind, enabled: false), size: 18)
                                .help(thread.providerName)
                        }
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            IconButton(symbol: "trash", help: "Delete this chat") { model.delete(record) }.opacity(isHovered ? 1 : 0.35)
        }
        .padding(.leading, 12).padding(.trailing, 6).padding(.vertical, 7)
        .background(isHovered ? Theme.well : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .onHover { isHovered = $0 }
    }
}
