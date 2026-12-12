import SwiftUI

struct AskView: View {
    @State private var chat = Chat.shared
    @State private var router = Router.shared
    @FocusState private var typing: Bool

    private let starters = [
        "Plan a walk: Aesop on Madison, Sant Ambroeus and a good wine shop",
        "Lunch near me, 10 minutes' walk at most",
        "When's the next downtown train?",
        "Anything good on this weekend?"
    ]

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    if chat.messages.isEmpty {
                        intro
                    }
                    ForEach(chat.messages) { message in
                        bubble(message).id(message.id)
                    }
                    if chat.isThinking {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text(chat.status).font(.subheadline).foregroundStyle(.secondary)
                        }
                        .id("thinking")
                        .transition(.opacity)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .animation(.snappy, value: chat.messages.count)
            }
            .scrollDismissesKeyboard(.interactively)
            .defaultScrollAnchor(.bottom)
            .onChange(of: chat.messages.count) {
                if let id = chat.messages.last?.id { withAnimation { proxy.scrollTo(id, anchor: .bottom) } }
            }
            .onChange(of: chat.isThinking) { _, on in
                if on { withAnimation { proxy.scrollTo("thinking", anchor: .bottom) } }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { inputBar }
        .toolbar {
            if !chat.messages.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { chat.reset() } label: { Image(systemName: "square.and.pencil") }
                        .accessibilityLabel("New chat")
                }
            }
        }
        .onChange(of: typing) { _, on in if on { router.detent = .large } }
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !KeyStore.hasClaudeKey {
                Button { router.sheet = .settings } label: {
                    Label("Add your Claude key in Settings to use Ask.", systemImage: "key.fill")
                        .font(.subheadline)
                }
            }
            Text("Ask for a walk, a place, a train or something to do. Stroll can add places to your walk for you.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            ForEach(starters, id: \.self) { s in
                Button { chat.send(s) } label: {
                    Text(s)
                        .font(.subheadline.weight(.medium))
                        .multilineTextAlignment(.leading)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.background.secondary))
                }
                .buttonStyle(.plain)
                .disabled(!KeyStore.hasClaudeKey)
            }
        }
        .padding(.top, 4)
    }

    @ViewBuilder
    private func bubble(_ message: ChatMessage) -> some View {
        switch message.role {
        case .ian:
            HStack {
                Spacer(minLength: 48)
                Text(message.text)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .foregroundStyle(.white)
                    .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.accent))
                    .textSelection(.enabled)
            }
        case .claude:
            Text(Self.markdown(message.text))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        case .action:
            HStack(spacing: 10) {
                Image(systemName: icon(for: message.button))
                    .foregroundStyle(Theme.accent)
                Text(message.text)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(2)
                Spacer(minLength: 0)
                if let button = message.button {
                    Button("Show") { show(button) }
                        .font(.subheadline.weight(.semibold))
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                }
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.accent.opacity(0.1)))
        }
    }

    private func icon(for button: ChatButton?) -> String {
        switch button {
        case .showWalk: "figure.walk"
        case .showSubway: "tram.fill"
        case .showWeekend: "sparkles"
        case nil: "exclamationmark.circle"
        }
    }

    private func show(_ button: ChatButton) {
        typing = false
        switch button {
        case .showWalk: router.show(.walk, detent: .medium)
        case .showSubway: router.show(.subway, detent: .medium)
        case .showWeekend: router.show(.weekend, detent: .medium)
        }
    }

    private var inputBar: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField("Ask Stroll", text: $chat.draft, axis: .vertical)
                .lineLimit(1...5)
                .focused($typing)
                .padding(.horizontal, 16)
                .padding(.vertical, 11)
            Button {
                if chat.isThinking { chat.stop() } else { chat.send() }
            } label: {
                Image(systemName: chat.isThinking ? "stop.fill" : "arrow.up")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(canSend || chat.isThinking ? Theme.accent : Color.secondary.opacity(0.4)))
            }
            .disabled(!canSend && !chat.isThinking)
            .padding(5)
            .accessibilityLabel(chat.isThinking ? "Stop" : "Send")
        }
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    private var canSend: Bool {
        KeyStore.hasClaudeKey && !chat.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    static func markdown(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(text)
    }
}
