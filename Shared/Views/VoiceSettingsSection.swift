import AVFoundation
import InglenookCore
import SwiftUI

/// Settings, Brain, Voice: reading answers aloud, and which of the voices on this device reads them.
struct VoiceSettingsSection: View {
    @Environment(AppModel.self) private var model
    @State private var voices: [VoiceOption] = []
    @State private var personalVoice = AVSpeechSynthesizer.PersonalVoiceAuthorizationStatus.notDetermined

    static let sample = "Swimming is at half past five on Tuesday. Ella's party is on Saturday afternoon."

    private var chosen: Binding<String> {
        Binding(
            get: { model.vault.voice.identifier ?? "" },
            set: { id in model.update { $0.voice.identifier = id.isEmpty ? nil : id } })
    }

    var body: some View {
        Section {
            Toggle("Read answers aloud", isOn: Binding(
                get: { model.vault.readAnswersAloud },
                set: { value in model.update { $0.readAnswersAloud = value } }))
            Picker("Voice", selection: chosen) {
                Text(automaticTitle).tag("")
                ForEach(voices) { voice in
                    Text(title(for: voice)).tag(voice.id)
                }
                // A saved voice that has since been deleted still has a row, so the picker has a match.
                if let saved = model.vault.voice.identifier, !voices.contains(where: { $0.id == saved }) {
                    Text("Not on this device").tag(saved)
                }
            }
            Button("Play sample") {
                AnswerSpeaker.shared.speak(Self.sample, voice: model.vault.voice.identifier)
            }
            if personalVoice == .notDetermined {
                Button("Use my Personal Voice") {
                    Task {
                        personalVoice = await VoiceLibrary.requestPersonalVoice()
                        reload()
                    }
                }
            }
        } header: {
            Text("Voice")
        } footer: {
            FooterText(footer)
        }
        .task {
            reload()
            // A voice downloaded in the Settings app shows up here without leaving the screen.
            for await _ in NotificationCenter.default.notifications(named: AVSpeechSynthesizer.availableVoicesDidChangeNotification) {
                reload()
            }
        }
    }

    private func reload() {
        voices = VoiceLibrary.ranked()
        personalVoice = VoiceLibrary.personalVoiceStatus
    }

    private var automaticTitle: String {
        guard let best = voices.first else { return "Best on this device" }
        return "Best on this device (\(best.name))"
    }

    private func title(for voice: VoiceOption) -> String {
        let kind = voice.isPersonal ? "Personal Voice" : voice.quality.name
        let ownRegion = voice.language.caseInsensitiveCompare(VoiceLibrary.language) == .orderedSame
        guard !ownRegion, let place = Locale.current.localizedString(forIdentifier: voice.language) else {
            return "\(voice.name), \(kind)"
        }
        return "\(voice.name), \(kind), \(place)"
    }

    private var footer: String {
        #if os(iOS)
        let download = "For a more natural voice, download an Enhanced or Premium one in the Settings app: Accessibility, Read & Speak, Voices."
        #else
        let download = "For a more natural voice, download an Enhanced or Premium one in System Settings: Accessibility, Read & Speak."
        #endif
        let personal = personalVoice == .denied
            ? " Personal Voice is off for Inglenook. Turn it on in the Settings app, under Accessibility, Personal Voice."
            : ""
        return "Spoken by a voice on this device, and speaking to Ask is turned into text on this device too: no audio leaves it. \(download)\(personal)"
    }
}
