import HomebaseCore
import SwiftUI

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
                        LabeledContent("Brain", value: model.vault.brain.kind.name)
                    }
                } footer: {
                    Text(model.vault.brain.kind.leavesDevice
                         ? "This brain runs off the device. It only sees the sources you share with it below."
                         : "Runs on this device. Nothing is sent anywhere.")
                }

                Section("Connections") {
                    ForEach(ConnectorManifest.all) { manifest in
                        NavigationLink {
                            ConnectorView(manifest: manifest)
                        } label: {
                            LabeledContent(manifest.name, value: status(for: manifest))
                        }
                    }
                }

                Section {
                    NavigationLink("People") { PeopleView() }
                    NavigationLink("Memory") { MemoryView() }
                    NavigationLink("Sent log") { LedgerView() }
                } footer: {
                    Text(hostsText)
                }

                Section {
                    Button("Lock now") { model.lock() }
                    Button("Erase all Homebase data", role: .destructive) { confirmErase = true }
                }
            }
            .navigationTitle("Settings")
            .confirmationDialog("Erase everything Homebase has stored on this device?", isPresented: $confirmErase, titleVisibility: .visible) {
                Button("Erase", role: .destructive) { model.eraseEverything() }
            } message: {
                Text("Your calendars and reminders are not touched. Grants, skills, memory, the sent log and brain keys are deleted.")
            }
        }
    }

    private func status(for manifest: ConnectorManifest) -> String {
        if manifest.status == .planned { return "Coming later" }
        return model.vault.policy.grant(for: manifest.id).access.label
    }

    private var hostsText: String {
        let hosts = model.vault.networkGuard.allowedHosts.sorted()
        return hosts.isEmpty
            ? "Homebase may not contact any server right now."
            : "Homebase may contact only: \(hosts.joined(separator: ", "))."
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
                Text(footer(for: brain.kind))
            }

            if brain.kind != .onDevice {
                Section("Model") {
                    TextField("Model", text: Binding(
                        get: { brain.model },
                        set: { value in model.update { $0.brain.model = value } }))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
            }

            if brain.kind == .ollama {
                Section("Ollama address on your network") {
                    TextField("192.168.1.20:11434", text: Binding(
                        get: { brain.ollamaHost },
                        set: { value in model.update { $0.brain.ollamaHost = value } }))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                }
            }

            if brain.kind.needsAPIKey {
                Section {
                    SecureField("API key", text: $apiKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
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
                    Text("Kept in this device's Keychain only. It's sent to \(brain.hosts.joined(separator: ", ")) with each question, and nowhere else.")
                }
            }
        }
        .navigationTitle("Brain")
        .onAppear { saved = model.apiKeys.key(for: brain.kind.rawValue) != nil }
        .onChange(of: brain.kind) { _, kind in saved = model.apiKeys.key(for: kind.rawValue) != nil }
    }

    private func footer(for kind: BrainKind) -> String {
        switch kind {
        case .onDevice:
            return OnDeviceBrain.isAvailable
                ? "Apple's model on this device. Free, and nothing leaves the device."
                : OnDeviceBrain.unavailableReason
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

    var body: some View {
        let grant = model.vault.policy.grant(for: manifest.id)
        let ready = manifest.status == .ready
        Form {
            Section("What it does") {
                LabeledContent("Reads", value: manifest.reads)
                LabeledContent("Writes", value: manifest.writes)
                LabeledContent("Sends to", value: manifest.hosts.isEmpty
                               ? (manifest.userSuppliedHost ? "Your own network only" : "Nothing. It stays on this device")
                               : manifest.hosts.joined(separator: ", "))
            }

            Section {
                Picker("Homebase may", selection: Binding(
                    get: { grant.access },
                    set: { access in
                        var next = grant
                        next.access = access
                        Task { await model.setGrant(next, for: manifest.id) }
                    })) {
                    ForEach(AccessLevel.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .disabled(!ready)

                if grant.access == .readWrite {
                    Toggle("Ask before every change", isOn: Binding(
                        get: { grant.confirmWrites },
                        set: { value in
                            var next = grant
                            next.confirmWrites = value
                            Task { await model.setGrant(next, for: manifest.id) }
                        }))
                }
            } footer: {
                Text(ready ? "Off means Homebase doesn't read it at all." : "This connection is planned for a later version.")
            }

            Section {
                Picker("A cloud brain may see", selection: Binding(
                    get: { grant.cloudVisibility },
                    set: { visibility in
                        var next = grant
                        next.cloudVisibility = visibility
                        Task { await model.setGrant(next, for: manifest.id) }
                    })) {
                    ForEach(CloudVisibility.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .disabled(!ready || grant.access == .off)
            } footer: {
                Text("Applies to Claude, ChatGPT, Gemini and Ollama. Apple's on-device brain sees what Homebase can read, because it never leaves the device.")
            }
        }
        .navigationTitle(manifest.name)
    }
}

struct PeopleView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let calendars = model.sources.calendars()
        Form {
            if calendars.isEmpty {
                Text("Turn on Calendars or Reminders in Connections first.").foregroundStyle(.secondary)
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
                Text("Type a family member's name next to each calendar or list. Clashes and briefings use these names.")
            }
        }
        .navigationTitle("People")
    }
}

struct MemoryView: View {
    @Environment(AppModel.self) private var model
    @State private var newFact = ""

    var body: some View {
        Form {
            Section {
                TextField("Add a fact, such as who drives on Tuesdays", text: $newFact)
                Button("Remember") {
                    let text = newFact.trimmingCharacters(in: .whitespaces)
                    guard !text.isEmpty else { return }
                    model.update { $0.memory.append(MemoryItem(text: text, origin: .user)) }
                    newFact = ""
                }
            }
            Section {
                ForEach(model.vault.memory) { item in
                    VStack(alignment: .leading) {
                        Text(item.text)
                        Text(item.origin == .brain ? "Saved by the brain" : "Added by you")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .onDelete { offsets in
                    model.update { $0.memory.remove(atOffsets: offsets) }
                }
            } footer: {
                Text("The brain only sees memory if Memory is switched on in Connections.")
            }
        }
        .navigationTitle("Memory")
    }
}

struct LedgerView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        List {
            if model.vault.ledger.isEmpty {
                ContentUnavailableView("Nothing sent", systemImage: "checkmark.shield",
                                       description: Text("Homebase hasn't sent anything off this device."))
            }
            ForEach(model.vault.ledger) { record in
                VStack(alignment: .leading, spacing: 4) {
                    Text(record.host).font(.headline)
                    Text("\(record.purpose), \(record.bytesSent) bytes")
                    Text(record.sources.isEmpty ? "No sources shared" : "Shared: " + record.sources.map { ConnectorManifest.manifest(for: $0).name }.joined(separator: ", "))
                        .font(.footnote).foregroundStyle(.secondary)
                    Text(record.date, format: .dateTime).font(.footnote).foregroundStyle(.secondary)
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
