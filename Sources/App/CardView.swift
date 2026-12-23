import SwiftUI
import WebKit

struct CardView: View {
    @Bindable var thread: ThreadModel
    var model: AppModel
    var number: Int
    @State private var reply = ""
    @State private var copied = false

    private var isPage: Bool { thread.provider.kind == .page }

    var body: some View {
        VStack(spacing: 0) {
            header
            Hairline()
            if let page = thread.page, thread.failure == nil {
                PageCard(page: page, thread: thread, model: model)
            } else {
                messages
            }
            Hairline()
            footer
        }
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Theme.line) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(thread.provider.name)
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 9) {
            ProviderBadge(provider: thread.provider)
            VStack(alignment: .leading, spacing: 0) {
                Text(thread.provider.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                CardStatus(thread: thread)
            }
            Spacer(minLength: 4)
            if thread.isRunning {
                IconButton(symbol: "stop.fill", help: "Stop") { thread.stop() }
            } else if isPage, thread.isAvailable {
                IconButton(symbol: "arrow.clockwise", help: "Reload the page") { thread.page?.reload() }
            } else if !isPage, thread.isAvailable, thread.lastAnswer != nil {
                IconButton(symbol: "arrow.clockwise", help: "Ask again") { model.retry(thread) }
            }
            if let answer = thread.lastAnswer {
                IconButton(symbol: copied ? "checkmark" : "doc.on.doc", help: "Copy the answer") {
                    model.copy(answer.text)
                    copied = true
                    Task { try? await Task.sleep(for: .seconds(1.5)); copied = false }
                }
            }
        }
        .padding(.leading, 12).padding(.trailing, 8)
        .frame(height: 48)
        .contentShape(Rectangle())
    }

    // MARK: Messages

    private var messages: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(thread.messages) { message in
                        MessageView(message: message, thread: thread, model: model).id(message.id)
                    }
                    ForEach(Array(thread.queued.enumerated()), id: \.offset) { _, text in
                        VStack(alignment: .trailing, spacing: 3) {
                            Question(text: text).opacity(0.6)
                            Text("Sends when this answer is done").font(.system(size: 11)).foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .scrollBounceBehavior(.basedOnSize)
            // Shows the new question at the top and then stays put, so reading isn't disturbed.
            .onChange(of: thread.messages.count) {
                guard let question = thread.messages.last(where: { $0.role == .user }) else { return }
                withAnimation(.smooth(duration: 0.3)) { proxy.scrollTo(question.id, anchor: .top) }
            }
        }
        .frame(maxHeight: .infinity)
    }

    // MARK: Footer

    private var footer: some View {
        let handoff = model.handoff(for: thread)
        let isUnavailable = handoff.step == .unavailable
        return VStack(alignment: .leading, spacing: 8) {
            if !isPage, thread.isAvailable {
                HStack(alignment: .bottom, spacing: 6) {
                    PromptField(text: $reply, placeholder: "Reply to \(thread.provider.name)", fontSize: 13, maxLines: 5,
                                focusRequest: model.focusedCard == thread.id ? model.focusCard : 0, onSubmit: send)
                    Button(action: send) {
                        Image(systemName: "arrow.up.circle.fill").font(.system(size: 18))
                            .foregroundStyle(reply.isEmpty ? AnyShapeStyle(.quaternary) : AnyShapeStyle(Color(hex: thread.provider.color)))
                    }
                    .buttonStyle(.plain).disabled(reply.isEmpty).accessibilityLabel("Send reply")
                }
                .padding(.horizontal, 11).padding(.vertical, 6)
                .background(Theme.well, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            } else if !thread.isAvailable {
                Text("This provider is switched off or was removed, so it can't be asked again.")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }
            HStack(alignment: .center, spacing: 9) {
                Button(handoff.label) { model.continueInApp(thread) }
                    .controlSize(.small).disabled(isUnavailable)
                    .fixedSize()
                Text(thread.cardNotice ?? handoff.explanation)
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                    .lineLimit(2).frame(minHeight: 30).help(thread.cardNotice ?? handoff.explanation)
                Spacer(minLength: 0)
            }
        }
        .padding(11)
    }

    private func send() {
        guard !reply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        model.send(reply, to: thread)
        reply = ""
    }
}

private struct CardStatus: View {
    var thread: ThreadModel

    var body: some View {
        HStack(spacing: 4) {
            if thread.isRunning, let start = thread.startedAt {
                Circle().fill(Color(hex: thread.provider.color)).frame(width: 6, height: 6)
                TimelineView(.periodic(from: start, by: 1)) { context in
                    Text("\(thread.isThinking ? "Thinking" : "Answering") · \(max(0, Int(context.date.timeIntervalSince(start)))) s")
                }
            } else if let failure = thread.failure {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                Text(failure.kind == .needsApproval ? "Needs your approval" : "Couldn't answer")
            } else if thread.provider.kind == .page {
                Text(thread.page?.isLoading == true ? "Loading its website" : "Its website. You're in control here.")
            } else if let last = thread.messages.last, last.role == .assistant {
                Text(last.stopped ? "Stopped" : last.seconds.map { String(format: "Done in %.1f s", $0) } ?? "Done")
            }
        }
        .font(.system(size: 11)).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
    }
}

private struct Question: View {
    var text: String

    var body: some View {
        let rightToLeft = Markdown.isRightToLeft(text)
        Text(verbatim: text)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .environment(\.layoutDirection, rightToLeft ? .rightToLeft : .leftToRight)
            .padding(.horizontal, 11).padding(.vertical, 7)
            .background(Theme.well, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .padding(.leading, 40)
            .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

private struct MessageView: View {
    var message: ChatMessage
    var thread: ThreadModel
    var model: AppModel

    private var isLast: Bool { thread.messages.last?.id == message.id }

    var body: some View {
        if message.role == .user {
            Question(text: message.text)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                if message.text.isEmpty, isLast, thread.isRunning {
                    ThinkingDots(color: Color(hex: thread.provider.color))
                } else if !message.text.isEmpty {
                    MarkdownView(text: message.text)
                }
                if let notice = message.notice { Label(notice, systemImage: "info.circle").font(.system(size: 12)).foregroundStyle(.secondary) }
                if message.stopped {
                    HStack {
                        Text("Stopped.").foregroundStyle(.secondary)
                        if isLast, thread.isAvailable { Button("Ask again") { model.retry(thread) }.controlSize(.small) }
                    }
                }
                if let failure = message.failure { FailureView(failure: failure, thread: thread, model: model, canAct: isLast && thread.isAvailable) }
            }
            .font(.system(size: 13))
            .environment(\.openURL, OpenURLAction { Markdown.isSafe($0) ? .systemAction : .discarded })
        }
    }
}

private struct ThinkingDots: View {
    var color: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 20, paused: reduceMotion)) { context in
            HStack(spacing: 5) {
                ForEach(0..<3, id: \.self) { index in
                    let phase = context.date.timeIntervalSinceReferenceDate * 3.4 - Double(index) * 0.7
                    Circle().fill(color).frame(width: 7, height: 7).opacity(reduceMotion ? 0.7 : 0.35 + 0.6 * max(0, sin(phase)))
                }
            }
        }
        .padding(.vertical, 5)
        .accessibilityLabel("Thinking")
    }
}

struct FailureView: View {
    var failure: ProviderFailure
    var thread: ThreadModel
    var model: AppModel
    var canAct: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label { Text(failure.message).fontWeight(.medium) } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
            Text(failure.advice).foregroundStyle(.secondary)
            if let command = failure.command {
                HStack {
                    Text(verbatim: command).font(.system(size: 12, design: .monospaced)).textSelection(.enabled)
                    Spacer()
                    Button("Copy") { model.copy(command) }.controlSize(.small)
                }
                .padding(.leading, 9).padding(.trailing, 5).padding(.vertical, 5)
                .background(Theme.code, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            if canAct {
                HStack {
                    switch failure.action {
                    case .signIn: Button("Sign In in Terminal") { model.perform(.signIn, for: thread) }.buttonStyle(.borderedProminent)
                    case .startOllama: Button("Start Ollama") { model.perform(.startOllama, for: thread) }.buttonStyle(.borderedProminent)
                    case .openSettings: Button("Open Settings") { model.perform(.openSettings, for: thread) }.buttonStyle(.borderedProminent)
                    case .retry, nil: EmptyView()
                    }
                    Button("Try Again") { model.retry(thread) }
                }
                .controlSize(.small)
            }
        }
        .font(.system(size: 13))
        .fixedSize(horizontal: false, vertical: true)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }
}

// MARK: - Website cards

private struct PageCard: View {
    var page: PageController
    var thread: ThreadModel
    var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            if let text = thread.pageFollowUp {
                HStack(spacing: 8) {
                    Text("To send this here, copy it and paste it into the page.").font(.system(size: 12)).lineLimit(2)
                    Spacer()
                    Button("Copy Message") { model.copy(text); thread.pageFollowUp = nil }.controlSize(.small).buttonStyle(.borderedProminent)
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(Color(hex: thread.provider.color).opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .padding(8)
            }
            if let problem = page.problem {
                VStack(spacing: 9) {
                    Image(systemName: "wifi.exclamationmark").font(.system(size: 26)).foregroundStyle(.secondary)
                    Text("The page couldn't be loaded").fontWeight(.medium)
                    Text(problem).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    Button("Reload") { page.reload() }
                }
                .font(.system(size: 13)).padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                WebPage(view: page.view)
            }
        }
        .frame(maxHeight: .infinity)
    }
}

private struct WebPage: NSViewRepresentable {
    var view: WKWebView
    func makeNSView(context: Context) -> WKWebView { view }
    func updateNSView(_ view: WKWebView, context: Context) {}
}
