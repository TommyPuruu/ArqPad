import SwiftUI

/// Menu "/" dell'iPad: stesse voci e stesso ordine del Mac, righe più alte per le dita.
struct PadSlashMenu: View {
    @Environment(PadStore.self) private var store
    let state: PadSlashState

    var body: some View {
        let sections = store.slashSections(for: state.query)
        let items = sections.flatMap(\.kinds)
        Group {
            if items.isEmpty {
                Text("Nessun risultato")
                    .foregroundStyle(.secondary)
                    .padding(16)
                    .frame(width: 340, alignment: .leading)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(Array(sections.enumerated()), id: \.offset) { sectionIndex, section in
                                let offset = sections.prefix(sectionIndex).reduce(0) { $0 + $1.kinds.count }
                                if !section.title.isEmpty {
                                    Text(section.title)
                                        .font(.footnote.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                        .padding(.horizontal, 12)
                                        .padding(.top, sectionIndex > 0 ? 12 : 4)
                                        .padding(.bottom, 2)
                                }
                                ForEach(Array(section.kinds.enumerated()), id: \.offset) { i, kind in
                                    let index = offset + i
                                    Button { store.applySlash(kind) } label: {
                                        PadSlashRow(kind: kind, selected: index == state.selection)
                                    }
                                    .buttonStyle(.plain)
                                    .id(index)
                                }
                            }
                        }
                        .padding(8)
                    }
                    .frame(width: 340)
                    .frame(maxHeight: 340)
                    .fixedSize(horizontal: false, vertical: true)
                    .onChange(of: state.selection) { _, value in
                        withAnimation(.snappy) { proxy.scrollTo(value) }
                    }
                }
            }
        }
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
    }
}

struct PadSlashRow: View {
    let kind: BlockKind
    let selected: Bool

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if let option = kind.colorOption {
                    Text("A").font(.callout.weight(.semibold)).foregroundStyle(Color(option.text))
                        .frame(width: 28, height: 28)
                        .background(option.highlight, in: .rect(cornerRadius: 7))
                } else if let badge = kind.badge {
                    Text(badge).font(.callout.weight(.semibold))
                } else {
                    Image(systemName: kind.symbol).font(.body)
                }
            }
            .foregroundStyle(.secondary)
            .frame(width: 30, height: 30)
            Text(kind.title).lineLimit(1)
            Spacer(minLength: 8)
            if !kind.shortcutHint.isEmpty {
                Text(kind.shortcutHint).font(.callout).foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 46)
        .background(selected ? Color.primary.opacity(0.1) : .clear, in: .rect(cornerRadius: 12))
        .contentShape(Rectangle())
    }
}

// MARK: - Menu "@" delle menzioni

/// Pagine, date e promemoria da collegare nel testo, come il menu "@" del Mac.
struct PadMentionMenu: View {
    @Environment(PadStore.self) private var store
    let state: MentionState

    var body: some View {
        let items = store.mentionItems(for: state)
        Group {
            if items.isEmpty {
                Text("Nessun risultato").foregroundStyle(.secondary).padding(16).frame(width: 340, alignment: .leading)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(Array(items.enumerated()), id: \.element) { index, item in
                                if index == 0 || items[index - 1].section != item.section {
                                    Text(item.section)
                                        .font(.footnote.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                        .padding(.horizontal, 12)
                                        .padding(.top, index > 0 ? 12 : 4)
                                        .padding(.bottom, 2)
                                }
                                Button { store.applyMention(item) } label: { row(item, selected: index == state.selection) }
                                    .buttonStyle(.plain)
                                    .id(index)
                            }
                        }
                        .padding(8)
                    }
                    .frame(width: 340)
                    .frame(maxHeight: 340)
                    .fixedSize(horizontal: false, vertical: true)
                    .onChange(of: state.selection) { _, value in withAnimation(.snappy) { proxy.scrollTo(value) } }
                }
            }
        }
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
    }

    private func row(_ item: MentionItem, selected: Bool) -> some View {
        HStack(spacing: 12) {
            switch item {
            case .page(_, let icon, let title):
                PadIcon(icon: icon).frame(width: 30)
                Text(title).lineLimit(1)
            case .newSubpage(let title):
                Image(systemName: "plus").foregroundStyle(.secondary).frame(width: 30)
                Text(title.isEmpty ? "Aggiungi una nuova sottopagina" : "Nuova sottopagina \u{201C}\(title)\u{201D}").lineLimit(1)
            case .date(_, let label):
                Image(systemName: "calendar").foregroundStyle(.secondary).frame(width: 30)
                Text(label)
            case .reminder(_, let label):
                Image(systemName: "alarm").foregroundStyle(.secondary).frame(width: 30)
                Text("Ricordamelo: " + label)
            case .emoji:
                EmptyView()
            }
            Spacer(minLength: 8)
        }
        .padding(.horizontal, 10)
        .frame(height: 46)
        .background(selected ? Color(.tertiarySystemFill) : .clear, in: .rect(cornerRadius: 12))
        .contentShape(Rectangle())
    }
}

// MARK: - Modifica di formule e date nel testo

/// Formula dentro il testo: LaTeX sopra, anteprima sotto, come il riquadro del Mac.
struct PadInlineEquationEditor: View {
    @Environment(PadStore.self) private var store
    let block: Block
    let location: Int
    @State private var tex = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            TextField("Come in Typst, per esempio a/b o sqrt(x)", text: $tex, axis: .vertical)
                .font(.system(.body, design: .monospaced))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .lineLimit(1...4)
                .focused($focused)
                .padding(12)
                .background(.background.secondary, in: .rect(cornerRadius: 12))
                .onSubmit { store.finishAtomicEdit() }
            if !tex.isEmpty {
                PadMathView(tex: tex, display: false).frame(maxWidth: .infinity, minHeight: 40)
            }
            HStack {
                Spacer()
                Button("Fine") { store.finishAtomicEdit() }.buttonStyle(MainActionStyle())
            }
        }
        .padding(18)
        .frame(width: 420)
        .onAppear {
            tex = store.atomicFormat(in: block, at: location)?.equation ?? ""
            focused = true
        }
        .onChange(of: tex) { _, value in store.setAtomic(in: block, at: location) { $0.equation = value } }
    }
}

/// Data o promemoria dentro il testo: si cambia con il calendario.
struct PadMentionDateEditor: View {
    @Environment(PadStore.self) private var store
    let block: Block
    let location: Int
    let reminder: Bool
    @State private var date = Date()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if reminder {
                Label("Promemoria", systemImage: "bell.fill").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            }
            DatePicker("Data", selection: $date, displayedComponents: reminder ? [.date, .hourAndMinute] : [.date])
                .datePickerStyle(.graphical)
                .labelsHidden()
        }
        .padding(16)
        .frame(width: 360)
        .environment(\.locale, Locale(identifier: "it_IT"))
        .onAppear {
            if let raw = store.atomicFormat(in: block, at: location)?.mention {
                switch Mention(raw: raw) {
                case .date(let d), .reminder(let d): date = d
                default: break
                }
            }
        }
        .onChange(of: date) { _, value in
            store.setAtomic(in: block, at: location) { $0.mention = (reminder ? Mention.reminder(value) : Mention.date(value)).raw }
            if reminder, let page = block.page { Reminders.schedule(value, pageTitle: page.displayTitle, pageID: page.id) }
        }
    }
}
