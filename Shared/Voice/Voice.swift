import AVFoundation
import Foundation
import Observation
#if os(iOS)
import Speech
#endif

/// Reads answers aloud with a voice installed on the device. Nothing is sent anywhere.
@MainActor
final class AnswerSpeaker: NSObject, AVSpeechSynthesizerDelegate {
    static let shared = AnswerSpeaker()
    private let synthesizer = AVSpeechSynthesizer()
    /// Called when an answer has been read out in full, so a hands-free conversation can listen again.
    var onFinish: (() -> Void)?

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.onFinish?() }
    }

    func speak(_ text: String) {
        stop()
        guard !text.isEmpty else { return }
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: .duckOthers)
        try? AVAudioSession.sharedInstance().setActive(true)
        #endif
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: AVSpeechSynthesisVoice.currentLanguageCode())
        synthesizer.speak(utterance)
    }

    func stop() {
        if synthesizer.isSpeaking { synthesizer.stopSpeaking(at: .immediate) }
    }
}

#if os(iOS)
/// Turns speech into text for Ask, on the device only. On iOS 26 and later it uses
/// `SpeechAnalyzer`, which never uses a server. Before that it uses `SFSpeechRecognizer` with
/// on-device recognition required, and refuses rather than fall back to Apple's servers.
@MainActor
@Observable
final class SpeechInput {
    enum Phase: Equatable {
        case idle, listening
        /// iOS 26 and later: Apple's speech model for this language isn't on the device yet.
        case needsModel
        case downloading
        case unavailable(String)
    }

    private(set) var phase = Phase.idle
    /// What's been heard so far in this session.
    private(set) var text = ""

    /// How long a pause after speaking ends your turn.
    static let pauseToSend = Duration.milliseconds(1500)
    /// How long Homebase waits for you to start before it stops listening.
    static let silenceToEnd = Duration.seconds(8)
    /// You paused after saying something: your turn is over.
    var onPause: (() -> Void)?
    /// Nothing was said after listening began.
    var onSilence: (() -> Void)?
    private var timer: Task<Void, Never>?

    private func heard(_ words: String) {
        text = words
        guard !words.isEmpty else { return }
        timer?.cancel()
        timer = Task { [weak self] in
            try? await Task.sleep(for: Self.pauseToSend)
            guard let self, !Task.isCancelled, self.phase == .listening, !self.text.isEmpty else { return }
            self.onPause?()
        }
    }

    private func startedListening() {
        phase = .listening
        timer?.cancel()
        timer = Task { [weak self] in
            try? await Task.sleep(for: Self.silenceToEnd)
            guard let self, !Task.isCancelled, self.phase == .listening, self.text.isEmpty else { return }
            self.onSilence?()
        }
    }

    private let engine = AVAudioEngine()
    private var finish: (() async -> Void)?

    static let noOnDevice = "This iPhone can't turn speech into text on the device, and Inglenook won't send your voice to Apple's servers. Type your question instead."
    static let noMicrophone = "Microphone access is off for Inglenook. Turn it on in the Settings app, under Privacy & Security, Microphone."

    func start() async {
        guard phase != .listening else { return }
        text = ""
        guard await AVAudioApplication.requestRecordPermission() else {
            phase = .unavailable(Self.noMicrophone)
            return
        }
        do {
            if #available(iOS 26, *) {
                try await startAnalyzer()
            } else {
                try await startRecognizer()
            }
        } catch {
            await stop()
            phase = .unavailable("Listening stopped: \(error.localizedDescription)")
        }
    }

    func stop() async {
        timer?.cancel()
        timer = nil
        let finishing = finish
        finish = nil
        await finishing?()
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus: 0)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        if phase == .listening { phase = .idle }
    }

    /// Called only after the user agrees. Apple's system downloads the model; no audio or text is sent.
    func downloadModel() async {
        guard #available(iOS 26, *) else { return }
        phase = .downloading
        do {
            guard let locale = await DictationTranscriber.supportedLocale(equivalentTo: .current) else {
                phase = .unavailable(Self.noOnDevice)
                return
            }
            let transcriber = DictationTranscriber(locale: locale, preset: .progressiveShortDictation)
            if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
                try await request.downloadAndInstall()
            }
            phase = .idle
        } catch {
            phase = .unavailable("The speech model didn't download: \(error.localizedDescription)")
        }
    }

    func dismissProblem() {
        if case .unavailable = phase { phase = .idle }
        if phase == .needsModel { phase = .idle }
    }

    private func startAudio(onBuffer: @escaping @Sendable (AVAudioPCMBuffer) -> Void) throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.record, mode: .measurement, options: .duckOthers)
        try session.setActive(true, options: .notifyOthersOnDeactivation)
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 4096, format: format) { buffer, _ in onBuffer(buffer) }
        engine.prepare()
        try engine.start()
    }

    // MARK: iOS 26 and later

    @available(iOS 26, *)
    private func startAnalyzer() async throws {
        guard let locale = await DictationTranscriber.supportedLocale(equivalentTo: .current) else {
            phase = .unavailable(Self.noOnDevice)
            return
        }
        let transcriber = DictationTranscriber(locale: locale, preset: .progressiveShortDictation)
        switch await AssetInventory.status(forModules: [transcriber]) {
        case .installed:
            break
        case .supported, .downloading:
            phase = .needsModel
            return
        default:
            phase = .unavailable(Self.noOnDevice)
            return
        }
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else {
            phase = .needsModel
            return
        }

        let analyzer = SpeechAnalyzer(modules: [transcriber])
        let (inputs, feed) = AsyncStream.makeStream(of: AnalyzerInput.self)
        let converter = BufferConverter(to: format)
        try startAudio { buffer in
            if let converted = converter.convert(buffer) { feed.yield(AnalyzerInput(buffer: converted)) }
        }
        try await analyzer.start(inputSequence: inputs)
        startedListening()

        let results = Task { [weak self] in
            var settled = ""
            do {
                for try await result in transcriber.results {
                    let words = String(result.text.characters)
                    if result.isFinal {
                        settled += words
                        self?.heard(settled)
                    } else {
                        self?.heard(settled + words)
                    }
                }
            } catch {}
        }
        finish = {
            feed.finish()
            try? await analyzer.finalizeAndFinishThroughEndOfInput()
            await results.value
        }
    }

    // MARK: iOS 18 to 25

    private func startRecognizer() async throws {
        let status = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
        }
        guard status == .authorized else {
            phase = .unavailable("Speech recognition is off for Inglenook. Turn it on in the Settings app, under Privacy & Security.")
            return
        }
        guard let recognizer = SFSpeechRecognizer(locale: .current), recognizer.supportsOnDeviceRecognition else {
            phase = .unavailable(Self.noOnDevice)
            return
        }
        let request = SFSpeechAudioBufferRecognitionRequest()
        // The line that keeps audio on the phone. Without it iOS may use Apple's servers.
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        let task = recognizer.recognitionTask(with: request) { [weak self] result, _ in
            guard let words = result?.bestTranscription.formattedString else { return }
            Task { @MainActor in self?.heard(words) }
        }
        try startAudio { buffer in request.append(buffer) }
        startedListening()
        finish = {
            request.endAudio()
            // Gives the recogniser a moment to deliver its last words before the task ends.
            try? await Task.sleep(for: .milliseconds(400))
            task.finish()
        }
    }
}

/// Converts microphone audio to the format the speech model needs. Used only on the audio thread.
private final class BufferConverter: @unchecked Sendable {
    private let format: AVAudioFormat
    private var converter: AVAudioConverter?

    init(to format: AVAudioFormat) {
        self.format = format
    }

    func convert(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        if buffer.format == format { return buffer }
        if converter == nil || converter?.inputFormat != buffer.format {
            converter = AVAudioConverter(from: buffer.format, to: format)
            converter?.primeMethod = .none
        }
        guard let converter else { return nil }
        let ratio = format.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up))
        guard let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return nil }
        var supplied = false
        var error: NSError?
        converter.convert(to: output, error: &error) { _, status in
            if supplied {
                status.pointee = .noDataNow
                return nil
            }
            supplied = true
            status.pointee = .haveData
            return buffer
        }
        return error == nil ? output : nil
    }
}
#endif
