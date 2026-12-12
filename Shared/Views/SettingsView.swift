import InglenookCore
import SwiftUI
#if os(macOS)
import AppKit
#endif

/// Every source, each with its own switch. Off until the user turns it on (AGENTS.md rule 3).
struct ConnectionsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Form {
            Section {
                ForEach(ConnectorManifest.all) { manifest in
                    NavigationLink {
                        ConnectorView(manifest: manifest)
                    } label: {
                        ValueRow(manifest.name, value: status(for: manifest))
                    }
                }
            }
        }
        .navigationTitle("Connections")
    }

    private func status(for manifest: ConnectorManifest) -> String {
        if manifest.status == .planned { return "Coming later" }
        return manifest.label(for: model.vault.policy.grant(for: manifest.id).access)
    }
}

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var confirmErase = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NavigationLink {
                        BrainSettingsView()
                    } label: {
                        ValueRow("Brain", value: model.vault.brain.kind.name)
                    }
                } footer: {
                    FooterText(model.vault.brain.kind.leavesDevice
                         ? "This brain runs off the device. It only sees the sources you share with it in Connections."
                         : "Runs on this device. Nothing is sent anywhere.")
                }

                Section {
                    NavigationLink {
                        SkillsView()
                    } label: {
                        ValueRow("Skills", value: skillsSummary)
                    }
                } footer: {
                    FooterText("Routines the brain proposed. None runs until you approve it.")
                }

                // One row rather than every source, so Settings fits on one iPad screen and reads at a glance.
                Section {
                    NavigationLink {
                        ConnectionsView()
                    } label: {
                        ValueRow("Connections", value: connectionsSummary)
                    }
                } footer: {
                    FooterText("What Inglenook may read and change, and what each brain may see.")
                }

                #if os(macOS)
                Section {
                    Toggle("Let AI apps on this Mac use Inglenook", isOn: Binding(
                        get: { model.vault.localConnectorEnabled },
                        set: { on in model.update { $0.localConnectorEnabled = on } }))
                    Text(connectorStatus)
                    NavigationLink("Connect Claude Desktop") { ConnectorHelpView() }
                } header: {
                    Text("AI apps on this Mac")
                } footer: {
                    FooterText("Claude Desktop, or any app that supports MCP connectors, can then read the sources in Connections at their cloud brain setting, using your normal plan. Anything it proposes waits for you under Today. It only works while Inglenook is open and unlocked.")
                }
                #endif

                Section {
                    NavigationLink {
                        BriefingSettingsView()
                    } label: {
                        ValueRow("Briefing", value: model.vault.briefing.level.label)
                    }
                } footer: {
                    FooterText("The morning notification, the widget and what Siri may read out.")
                }

                Section {
                    NavigationLink("People") { PeopleView() }
                    NavigationLink("What Inglenook knows") { KnowsView() }
                    NavigationLink("Sent log") { LedgerView() }
                    NavigationLink("Done without asking") { ActionLogView() }
                } footer: {
                    FooterText(hostsText)
                }

                Section {
                    Button("Lock now") { model.lock() }
                    Button { confirmErase = true } label: { Label("Erase all Inglenook data", systemImage: "trash") }
                }
            }
            .navigationTitle("Settings")
            .confirmationDialog("Erase everything Inglenook has stored on this device?", isPresented: $confirmErase, titleVisibility: .visible) {
                Button("Erase", role: .destructive) { model.eraseEverything() }
            } message: {
                Text("Your calendars and reminders are not touched. Grants, skills, memory, the sent log and brain keys are deleted.")
            }
        }
    }

    #if os(macOS)
    private var connectorStatus: String {
        if let error = model.connectorError { return error }
        if !model.vault.localConnectorEnabled { return "Off" }
        return model.connectorRunning ? "On: AI apps on this Mac can connect now" : "Starting"
    }
    #endif

    private var skillsSummary: String {
        let skills = model.vault.skills
        let waiting = skills.filter { $0.status == .proposed }.count
        if waiting > 0 { return "\(waiting) waiting for approval" }
        let running = skills.filter { $0.status == .approved }.count
        return running == 0 ? "None running" : "\(running) running"
    }

    private var connectionsSummary: String {
        let on = ConnectorManifest.all.filter {
            $0.status != .planned && model.vault.policy.grant(for: $0.id).access != .off
        }.count
        return on == 0 ? "All off" : "\(on) on"
    }

    private var hostsText: String {
        let hosts = model.vault.networkGuard.allowedHosts.sorted()
        return hosts.isEmpty
            ? "Inglenook may not contact any server right now."
            : "Inglenook may contact only: \(hosts.joined(separator: ", "))."
    }
}

struct BrainSettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var apiKey = ""
    @State private var saved = false

    var body: some View {
        let brain = model.vault.brain
        Form {
            Section {
                Picker("Brain", selection: Binding(
                    get: { brain.kind },
                    set: { kind in model.update { $0.brain = BrainSettings(kind: kind, ollamaHost: $0.brain.ollamaHost) } }
                )) {
                    ForEach(BrainKind.allCases, id: \.self) { Text($0.name).tag($0) }
                }
            } footer: {
                FooterText(footer(for: brain.kind))
            }

            if !brain.kind.runsOnAppleModels {
                Section("Model") {
                    TextField("Model", text: Binding(
                        get: { brain.model },
                        set: { value in model.update { $0.brain.model = value } }))
                        .plainInput()
                }
            }

            if brain.kind == .ollama {
                Section("Ollama address on your network") {
                    TextField("192.168.1.20:11434", text: Binding(
                        get: { brain.ollamaHost },
                        set: { value in model.update { $0.brain.ollamaHost = value } }))
                        .plainInput()
                        .urlKeyboard()
                }
            }

            if brain.kind.needsAPIKey {
                Section {
                    if brain.kind == .gemini {
                        Label(ConsentBook.geminiFreeTierWarning, systemImage: "exclamationmark.triangle")
                    }
                    SecureField("API key", text: $apiKey)
                        .plainInput()
                    Button(saved ? "Saved" : "Save key") {
                        model.apiKeys.set(apiKey, for: brain.kind.rawValue)
                        apiKey = ""
                        saved = true
                    }
                    .disabled(apiKey.isEmpty)
                    Button("Remove key", role: .destructive) {
                        model.apiKeys.set(nil, for: brain.kind.rawValue)
                        saved = false
                    }
                } header: {
                    Text("Your key")
                } footer: {
                    FooterText("Kept in this device's Keychain only. It's sent to \(brain.hosts.joined(separator: ", ")) with each question, and nowhere else.")
                }
            }

            // Gap 2 in docs/privacy-tiers.md: what this brain gets, from the same rules as the consent sheet.
            if let summary = ConsentBook.summary(policy: model.vault.policy, settings: brain) {
                Section {
                    if summary.shares.isEmpty {
                        Text("Only what you ask. No source is shared with it yet.")
                    }
                    ForEach(summary.shares) { share in
                        ValueRow(share.name, value: share.visibility.label)
                    }
                } header: {
                    Text("What \(summary.recipient) gets")
                } footer: {
                    FooterText("Your question, family names and today's date go too. Change what it sees in Settings, Connections.")
                }
            }

            if !model.vault.cloudConsents.isEmpty {
                Section {
                    ForEach(model.vault.cloudConsents, id: \.brain) { consent in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(consent.brain.name)
                                Text("Agreed \(consent.agreedAt.formatted(date: .abbreviated, time: .omitted))")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Take back") { model.withdrawConsent(for: consent.brain) }
                                .accessibilityLabel("Take back sending to \(consent.brain.name)")
                        }
                    }
                } header: {
                    Text("Agreed to send to")
                } footer: {
                    FooterText("Taking it back means the next question asks you again before anything goes.")
                }
            }

            VoiceSettingsSection()
        }
        .navigationTitle("Brain")
        .onAppear { saved = model.apiKeys.key(for: brain.kind.rawValue) != nil }
        .onChange(of: brain.kind) { _, kind in saved = model.apiKeys.key(for: kind.rawValue) != nil }
    }

    private func footer(for kind: BrainKind) -> String {
        switch kind {
        case .onDevice:
            return OnDeviceBrain.status.message
        case .privateCloud:
            return PrivateCloudBrain.status == .ready ? PrivateCloudStatus.ready.message : PrivateCloudBrain.unavailableReason
        case .claude, .openAI, .gemini:
            return "Uses your own API key and is billed by the provider. Questions, plus the sources you share with it, go to that company's servers."
        case .ollama:
            return "A model you run on a computer at home. Questions go over your home network only."
        }
    }
}

struct ConnectorView: View {
    @Environment(AppModel.self) private var model
    let manifest: ConnectorManifest
    @State private var newShortcut = ""

    /// The changes the brain may propose for this source, each with its own approval choice.
    private var writeTools: [ToolDescriptor] {
        // Remembering a fact follows the learning switches in What Inglenook knows instead.
        ToolDescriptor.all.filter { $0.connector == manifest.id && $0.effect == .write && $0.id != MemoryItem.saveTool }
    }

    var body: some View {
        let grant = model.vault.policy.grant(for: manifest.id)
        let ready = manifest.status == .ready
        Form {
            Section("What it does") {
                ValueRow("Reads", value: manifest.reads)
                ValueRow("Writes", value: manifest.writes)
                ValueRow("Sends to", value: sendsTo)
            }

            Section {
                Picker("Inglenook may", selection: Binding(
                    get: { grant.access },
                    set: { access in
                        var next = grant
                        next.access = access
                        Task { await model.setGrant(next, for: manifest.id) }
                    })) {
                    ForEach(manifest.accessChoices, id: \.self) { Text(manifest.label(for: $0)).tag($0) }
                }
                .disabled(!ready)
            } footer: {
                FooterText(!ready ? "This connection is planned for a later version."
                           : manifest.actsOnly ? "On lets the brain propose this. Each one waits for your Confirm, and nothing goes until you tap Send."
                           : "Off means Inglenook doesn't read it at all.")
            }

            if grant.access == .readWrite && !writeTools.isEmpty {
                Section {
                    ForEach(writeTools) { tool in
                        Picker(tool.summary, selection: Binding(
                            get: { grant.approval(for: tool.id) },
                            set: { choice in
                                var next = grant
                                next.approvals[tool.id] = choice == .ask ? nil : choice
                                Task { await model.setGrant(next, for: manifest.id) }
                            })) {
                            // Deletes and anything that leaves the house always ask (rule 4).
                            ForEach(tool.mayRunWithoutAsking ? Approval.allCases : [.ask, .never], id: \.self) {
                                Text($0.label).tag($0)
                            }
                        }
                    }
                    if writeTools.contains(where: { grant.approval(for: $0.id) == .allowAndTell }) {
                        Toggle("Cloud brains may too", isOn: Binding(
                            get: { grant.cloudMayAct },
                            set: { value in
                                var next = grant
                                next.cloudMayAct = value
                                Task { await model.setGrant(next, for: manifest.id) }
                            }))
                    }
                } header: {
                    Text("When the brain proposes a change")
                } footer: {
                    FooterText(manifest.actsOnly
                               ? "Anything that leaves the house always waits for you. After Confirm, it goes only when you tap Send."
                               : "Allow and tell me makes the change, then shows it in Ask with Undo for 5 minutes. It applies to Apple's on-device model unless you let cloud brains too. Deletes, anything from an email, skills and AI apps on a Mac always wait for you.")
                }
            }

            if manifest.id == .memory {
                Section {
                    FooterText("What Inglenook learns, and from where, is set in Settings, What Inglenook knows. You can see, change and delete every fact there.")
                }
            }

            if manifest.id == .capture {
                Section {
                    FooterText("When it's on, Capture is a button at the top of Today. Paste text, choose a photo or drop something on it, and Inglenook proposes the events and reminders it finds. Each waits for your tap, and adding them needs Calendars or Reminders set to read and write. With Apple's model as your brain, it reads each capture too, on this device. A cloud brain sees a capture only if you allow it below, and only after you tap Ask on the Capture sheet and see what goes.")
                }
            }

            if manifest.id == .capture {
                Section {
                    Text("1. In Shortcuts, make a new shortcut and add the action Read this in Inglenook.")
                    #if os(macOS)
                    Text("2. Open the shortcut's details, turn on Use as Quick Action, then Share Menu. Let it receive images, PDFs and text.")
                    #else
                    Text("2. Open the shortcut's details and turn on Show in Share Sheet. Let it receive images, PDFs and text.")
                    #endif
                    Text("3. Check that the action's File is set to Shortcut Input.")
                } header: {
                    Text("Share to Inglenook")
                } footer: {
                    FooterText("Then, in Photos, Safari or Files, share and choose your shortcut. Inglenook opens, and once you unlock it, Capture shows what it found. Nothing is read before you unlock, and nothing is kept.")
                }
            }

            if manifest.id == .shortcuts && grant.access > .off {
                shortcutList
            }

            if manifest.id == .photos && grant.access > .off {
                Section {
                    NavigationLink("Clean up") { PhotoCleanupView() }
                    NavigationLink("Find") { PhotoFindView() }
                } footer: {
                    FooterText("Clean up finds old screenshots, extra burst shots, near-duplicates and blurry shots. Find looks photos up by date, type, things in them and words. You choose what goes.")
                }
            }

            if (manifest.id == .calendar || manifest.id == .reminders) && grant.access > .off {
                Section {
                    NavigationLink("Tidy") { TidyView() }
                } footer: {
                    FooterText("Duplicate events, unused calendars, reminders ticked off over a year ago and empty lists. You choose what goes.")
                }
            }

            // A source that only acts reads nothing, so there's nothing for a cloud brain to see.
            if !manifest.actsOnly {
                Section {
                    Picker("A cloud brain may see", selection: Binding(
                        get: { grant.cloudVisibility },
                        set: { visibility in
                            var next = grant
                            next.cloudVisibility = visibility
                            Task { await model.setGrant(next, for: manifest.id) }
                        })) {
                        ForEach(manifest.cloudVisibilityChoices, id: \.self) { Text(manifest.label(for: $0)).tag($0) }
                    }
                    .disabled(!ready || grant.access == .off)
                } footer: {
                    if manifest.onlyForYourKey(grant.cloudVisibility) {
                        FooterText("\(manifest.label(for: grant.cloudVisibility)) goes only to Claude, ChatGPT or Gemini on your own key, because you chose that account. Private Cloud Compute, Ollama, the Claude app and AI apps on the Mac still get \(manifest.label(for: manifest.maxCloudVisibility).lowercased()). Apple's on-device brain sees what Inglenook can read.")
                    } else {
                        FooterText("Applies to every brain that leaves the device: Claude, ChatGPT, Gemini, Private Cloud Compute and Ollama. Apple's on-device brain sees what Inglenook can read, because it never leaves the device.")
                    }
                }
            }
        }
        .navigationTitle(manifest.name)
    }

    private var sendsTo: String {
        if let through = manifest.leavesDeviceThrough { return "Only what you send yourself, through \(through)" }
        if !manifest.hosts.isEmpty { return manifest.hosts.joined(separator: ", ") }
        return manifest.userSuppliedHost ? "Your own network only" : "Nothing. It stays on this device"
    }

    /// The Shortcuts Inglenook may open, by name. Data, never code (rule 5).
    private var shortcutList: some View {
        let names = model.vault.policy.allowedShortcuts
        return Section {
            ForEach(names, id: \.self) { name in
                HStack {
                    Text(name)
                    #if os(macOS)
                    Spacer()
                    Button(role: .destructive) {
                        setShortcuts(names.filter { $0 != name })
                    } label: {
                        Label("Remove \(name)", systemImage: "minus.circle")
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    #endif
                }
            }
            .onDelete { offsets in
                var next = names
                next.remove(atOffsets: offsets)
                setShortcuts(next)
            }
            TextField("Name, as in the Shortcuts app", text: $newShortcut)
                .plainInput()
                .onSubmit(addShortcut)
            Button("Add Shortcut", action: addShortcut)
                .disabled(newShortcut.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        } header: {
            Text("Shortcuts it may open")
        } footer: {
            FooterText("Inglenook opens only these, by name, and tells the brain only these names. Spell each one as it is in the Shortcuts app.")
        }
    }

    private func addShortcut() {
        let name = newShortcut.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        setShortcuts(model.vault.policy.allowedShortcuts + [name])
        newShortcut = ""
    }

    private func setShortcuts(_ names: [String]) {
        model.update { $0.policy.setAllowedShortcuts(names) }
    }
}

struct PeopleView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let calendars = model.sources.calendars()
        Form {
            if calendars.isEmpty {
                Text("Turn on Calendars or Reminders in Connections first.")
            }
            Section {
                ForEach(calendars) { calendar in
                    TextField(calendar.title, text: Binding(
                        get: { model.vault.personTags[calendar.id] ?? "" },
                        set: { name in
                            model.update { vault in
                                let trimmed = name.trimmingCharacters(in: .whitespaces)
                                vault.personTags[calendar.id] = trimmed.isEmpty ? nil : trimmed
                            }
                        }), prompt: Text("Who is \(calendar.title) for?"))
                }
            } footer: {
                FooterText("Type a family member's name next to each calendar or list. Clashes and briefings use these names.")
            }
        }
        .navigationTitle("People")
        // Names feed the briefing, so bring the widget and notifications up to date.
        .onDisappear { Task { await model.refresh() } }
    }
}

/// What may show outside Inglenook's lock, and when the morning notification arrives.
struct BriefingSettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let briefing = model.vault.briefing
        Form {
            Section {
                Picker("Show", selection: Binding(
                    get: { briefing.level },
                    set: { level in Task { await model.setBriefing(level: level, hour: briefing.hour, minute: briefing.minute) } }
                )) {
                    ForEach(BriefingLevel.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                if briefing.level != .off {
                    DatePicker("Morning notification", selection: Binding(
                        get: { Calendar.current.date(bySettingHour: briefing.hour, minute: briefing.minute, second: 0, of: Date()) ?? Date() },
                        set: { date in
                            let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                            Task { await model.setBriefing(level: briefing.level, hour: parts.hour ?? 7, minute: parts.minute ?? 0) }
                        }
                    ), displayedComponents: .hourAndMinute)
                }
                if model.notificationsDenied {
                    Label("Notifications are off for Inglenook in the Settings app, so there's no morning notification. The widget and Siri still work.",
                          systemImage: "bell.slash")
                }
            } footer: {
                FooterText(explanation(for: briefing.level))
            }

            Section {
                ForEach(NudgeKind.allCases, id: \.self) { kind in
                    Toggle(kind.label, isOn: Binding(
                        get: { model.vault.nudges.isOn(kind) },
                        set: { on in Task { await model.setNudge(kind, on: on) } }
                    ))
                }
            } header: {
                Text("Nudges")
            } footer: {
                FooterText(nudgeExplanation(for: briefing.level))
            }

            if model.vault.policy.grant(for: .calendar).access < .read {
                Section {
                    Text("Calendars are off in Connections, so there's nothing to brief on yet.")
                }
            } else if let preview = model.briefingPreview {
                Section("Today's briefing") {
                    Text(preview.title).font(.headline)
                    ForEach(Array(preview.lines.enumerated()), id: \.offset) { _, line in
                        Text(line)
                    }
                }
            }

            Section("Siri") {
                Text("\u{201C}What's on today in Inglenook\u{201D} reads the briefing at the level above.")
                Text("\u{201C}Add a family event in Inglenook\u{201D} opens Inglenook, which works the event out and asks you to confirm it.")
                Text("\u{201C}What's left to do in Inglenook\u{201D} reads what's due today and overdue, at the level above, when Reminders are on.")
                Text("\u{201C}Add a chore in Inglenook\u{201D} opens To do with the chore filled in, for you to check and add.")
            }
        }
        .navigationTitle("Briefing")
    }

    private func nudgeExplanation(for level: BriefingLevel) -> String {
        let what = "A clash that wasn't there before, chores past their date, or a birthday in the next 3 days with nothing else planned. "
            + "Each comes once, at the morning notification time, and is worked out when you open Inglenook."
        switch level {
        case .off:
            return what + " With Show set to Off, no nudge is sent."
        case .summary:
            return what + " At counts only, no titles or names."
        case .details:
            return what + " With titles and names, as in the briefing."
        }
    }

    private func explanation(for level: BriefingLevel) -> String {
        switch level {
        case .off:
            return "Off: nothing about your family shows outside Inglenook's lock. No notification, and the widget and Siri show nothing."
        case .summary:
            return "Counts only, such as \u{201C}3 events, 1 clash\u{201D}. No titles or names are kept or shown outside the lock."
        case .details:
            return "Titles, times and names show in the notification and on the widget, and Siri reads them out, without unlocking Inglenook. iOS holds the next 7 mornings' notifications until they're due. Your iPhone's own lock still applies."
        }
    }
}

/// Settings, What Inglenook knows (rule 6): every fact it keeps, with where it came from, to edit
/// or delete, and a learning switch for each source. Calendar, reminder, email and photo contents
/// are never copied in: only the fact.
struct KnowsView: View {
    @Environment(AppModel.self) private var model
    @State private var newFact = ""

    var body: some View {
        let memory = model.vault.policy.grant(for: .memory)
        Form {
            Section {
                TextField("Add a fact, such as who drives on Tuesdays", text: $newFact)
                Button("Remember") {
                    let text = newFact.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !text.isEmpty else { return }
                    model.update { $0.memory.append(MemoryItem(text: text, origin: .user)) }
                    newFact = ""
                }
                .disabled(newFact.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            Section {
                if model.vault.memory.isEmpty {
                    Text("Nothing yet")
                        .foregroundStyle(.secondary)
                }
                ForEach(model.vault.memory) { item in
                    NavigationLink {
                        FactEditor(item: item)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.text)
                            Text("\(item.provenance). \(item.createdAt.formatted(date: .abbreviated, time: .omitted))")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .onDelete { offsets in
                    model.update { $0.memory.remove(atOffsets: offsets) }
                }
            } header: {
                Text("Facts")
            } footer: {
                FooterText(memory.access >= .read
                    ? "Tap a fact to change or delete it. Brains see these as Memory in Connections allows."
                    : "Memory is off in Connections, so no brain sees these and none can add to them.")
            }

            Section {
                ForEach(LearningSource.allCases, id: \.self) { source in
                    Picker(source.name, selection: Binding(
                        get: { model.vault.policy.learning.mode(for: source) },
                        set: { mode in model.update { $0.policy.learning.set(mode, for: source) } }
                    )) {
                        ForEach(source.modes, id: \.self) { Text($0.label).tag($0) }
                    }
                }
                if model.vault.policy.learning.mode(for: .ask) == .learnAndShow {
                    Toggle("Cloud brains may learn without asking", isOn: Binding(
                        get: { memory.cloudMayAct },
                        set: { value in
                            var next = memory
                            next.cloudMayAct = value
                            Task { await model.setGrant(next, for: .memory) }
                        }))
                }
            } header: {
                Text("Learning from")
            } footer: {
                FooterText("Ask me puts each new fact under Waiting for you. Learn and show me saves it, then shows it in Ask with Undo. Only your own questions can learn without asking, and only with Apple's on-device brain unless you let cloud brains too. Learning keeps the fact, never the event, email or photo it came from. It needs Memory set to read and write in Connections.")
            }
        }
        .navigationTitle("What Inglenook knows")
    }
}

/// Changes or deletes one fact. Saving a learned fact's new words marks it as edited by you.
struct FactEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let item: MemoryItem
    @State private var text = ""

    var body: some View {
        Form {
            Section {
                TextField("Fact", text: $text, axis: .vertical)
            } footer: {
                FooterText("\(item.provenance). \(item.createdAt.formatted(date: .long, time: .omitted)).")
            }
            Section {
                Button("Save") {
                    let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !words.isEmpty else { return }
                    model.update { vault in
                        guard let index = vault.memory.firstIndex(where: { $0.id == item.id }) else { return }
                        vault.memory[index].text = words
                        if vault.memory[index].origin == .brain { vault.memory[index].edited = true }
                    }
                    dismiss()
                }
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || text == item.text)
                Button("Delete", role: .destructive) {
                    model.update { $0.memory.removeAll { $0.id == item.id } }
                    dismiss()
                }
            }
        }
        .navigationTitle("Fact")
        .onAppear { text = item.text }
    }
}

struct LedgerView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        List {
            if model.vault.ledger.isEmpty {
                EmptyState(title: "Nothing sent", systemImage: "checkmark.shield",
                           message: "Inglenook hasn't sent anything off this device.")
            }
            ForEach(model.vault.ledger) { record in
                VStack(alignment: .leading, spacing: 4) {
                    Text(record.host).font(.headline)
                    Text("\(record.purpose), \(record.bytesSent) bytes")
                    Text(record.sources.isEmpty ? "No sources shared" : "Shared: " + record.sources.map { ConnectorManifest.manifest(for: $0).name }.joined(separator: ", "))
                        .font(.footnote)
                    Text(record.date, format: .dateTime).font(.footnote)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .navigationTitle("Sent log")
        .toolbar {
            if !model.vault.ledger.isEmpty {
                Button("Clear") { model.update { $0.clearLedger() } }
            }
        }
    }
}

#if os(macOS)
/// Steps for adding Inglenook to Claude Desktop. The helper is built from the repository for now.
struct ConnectorHelpView: View {
    static let config = """
    {
      "mcpServers": {
        "inglenook": {
          "command": "/usr/local/bin/inglenook-mcp"
        }
      }
    }
    """

    var body: some View {
        Form {
            Section("1. Install the helper") {
                Text("In a copy of the Inglenook repository, run:")
                Text("swift build -c release --product inglenook-mcp\nsudo cp .build/release/inglenook-mcp /usr/local/bin/")
                    .font(.body.monospaced())
                    .textSelection(.enabled)
            }
            Section("2. Add it to Claude Desktop") {
                Text("In Claude Desktop, open Settings, Developer, Edit Config, and add:")
                Text(Self.config)
                    .font(.body.monospaced())
                    .textSelection(.enabled)
                Button("Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(Self.config, forType: .string)
                }
            }
            Section("3. Restart Claude Desktop") {
                Text("Keep Inglenook open and unlocked. The first time, macOS may ask whether Claude can use data from Inglenook: that's the helper reaching the connector inside Inglenook's sandbox.")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Connect Claude Desktop")
    }
}
#endif

/// Changes made under "Allow and tell me". Like the Sent log: what happened, never what it was about.
struct ActionLogView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        List {
            if model.vault.actionLog.isEmpty {
                EmptyState(title: "Nothing yet", systemImage: "checkmark.circle",
                           message: "Every change the brain makes without asking is listed here. Choose which changes may run without asking in Settings, Connections.")
            }
            ForEach(model.vault.actionLog) { record in
                VStack(alignment: .leading, spacing: 4) {
                    Text(record.summary).font(.headline)
                    Text(record.undone ? "\(record.by). Undone" : record.by)
                    Text(record.date, format: .dateTime).font(.footnote)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .navigationTitle("Done without asking")
        .toolbar {
            if !model.vault.actionLog.isEmpty {
                Button("Clear") { model.clearActionLog() }
            }
        }
    }
}
