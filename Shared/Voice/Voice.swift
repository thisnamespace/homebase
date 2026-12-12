import AVFoundation
import Foundation
import InglenookCore
import Observation
#if os(iOS)
import Speech
#endif

/// Reads answers aloud with the best voice installed on the device, or the one chosen in Settings.
/// Nothing is sent anywhere: the system's synthesiser makes the audio on the device.
///
/// Each sentence is made into audio with `AVSpeechSynthesizer.write(_:toBufferCallback:)` and played
/// through an `AVAudioEngine`, so the speaking mark can follow the loudness of what is actually playing,
/// and so a short pause can sit between sentences. If the engine can't start, or the synthesiser gives
/// no audio, the answer is spoken by the synthesiser directly and the mark follows the word timings.
@MainActor
final class AnswerSpeaker: NSObject, AVSpeechSynthesizerDelegate {
    static let shared = AnswerSpeaker()
    private let synthesizer = AVSpeechSynthesizer()
    private let playback = SpeechPlayback()
    /// Goes up with every answer and every stop, so late callbacks from an earlier answer do nothing.
    private var generation = 0
    /// Audio played so far in this answer, so a failure on the first sentence can fall back.
    private var playedAudio = false
    /// The last utterance when speaking directly; its end is the end of the answer.
    private var lastDirect: ObjectIdentifier?
    private var speakingDirectly = false

    /// Called when an answer has been read out in full, so a hands-free conversation can listen again.
    var onFinish: (() -> Void)? {
        didSet { VoicePresence.shared.handsFree = onFinish != nil }
    }

    /// A little under the system's default, which hurries through times and names.
    static let rate = AVSpeechUtteranceDefaultSpeechRate * 0.94

    override init() {
        super.init()
        synthesizer.delegate = self
        playback.onLevel = { level in
            Task { @MainActor in VoicePresence.shared.heard(level) }
        }
    }

    /// - Parameter identifier: the voice saved in the vault, or nil for the best one installed.
    func speak(_ text: String, voice identifier: String? = nil) {
        stop()
        let sentences = SpeechPacing.sentences(in: text)
        guard !sentences.isEmpty else { return }
        let voice = VoiceLibrary.voice(saved: identifier)
        VoicePresence.shared.startedSpeaking()
        #if os(iOS)
        // The audio session switches off the main thread; the answer starts once it has.
        let generation = generation
        Task {
            try? await AudioSessionSwitch.activate(.playback, mode: .spokenAudio, options: .duckOthers)
            write(sentences[...], voice: voice, generation: generation)
        }
        #else
        write(sentences[...], voice: voice, generation: generation)
        #endif
    }

    func stop() {
        generation += 1
        playedAudio = false
        speakingDirectly = false
        lastDirect = nil
        if synthesizer.isSpeaking { synthesizer.stopSpeaking(at: .immediate) }
        playback.stop()
        VoicePresence.shared.stoppedSpeaking()
    }

    private static func utterance(_ text: String, voice: AVSpeechSynthesisVoice?) -> AVSpeechUtterance {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        utterance.rate = rate
        return utterance
    }

    // MARK: Through the audio engine

    private func write(_ rest: ArraySlice<SpeechPacing.Sentence>, voice: AVSpeechSynthesisVoice?, generation: Int) {
        guard generation == self.generation, let sentence = rest.first else { return }
        let callback = Self.bufferCallback(playback: playback) { [weak self] played in
            Task { @MainActor in
                self?.made(sentence, rest: rest, voice: voice, played: played, generation: generation)
            }
        }
        synthesizer.write(Self.utterance(sentence.text, voice: voice), toBufferCallback: callback)
    }

    /// Off the main actor: the synthesiser calls this on its own queue. Hands each buffer to the engine,
    /// and reports once the empty buffer that ends the sentence arrives.
    nonisolated private static func bufferCallback(
        playback: SpeechPlayback,
        done: @escaping @Sendable (_ played: Bool) -> Void
    ) -> AVSpeechSynthesizer.BufferCallback {
        let progress = SentenceProgress()
        let epoch = playback.epoch
        return { buffer in
            guard let pcm = buffer as? AVAudioPCMBuffer else { return }
            if pcm.frameLength > 0 {
                if playback.play(pcm, epoch: epoch) { progress.played = true }
            } else if progress.finish() {
                done(progress.played)
            }
        }
    }

    private func made(
        _ sentence: SpeechPacing.Sentence, rest: ArraySlice<SpeechPacing.Sentence>,
        voice: AVSpeechSynthesisVoice?, played: Bool, generation: Int
    ) {
        guard generation == self.generation else { return }
        if !played && !playedAudio {
            // Nothing came out of the engine: say the whole answer the plain way instead.
            speakDirectly(rest, voice: voice)
            return
        }
        playedAudio = playedAudio || played
        let next = rest.dropFirst()
        playback.pause(seconds: sentence.pauseAfter) { [weak self] in
            guard next.isEmpty else { return }
            Task { @MainActor in self?.finished(generation) }
        }
        write(next, voice: voice, generation: generation)
    }

    private func finished(_ generation: Int) {
        guard generation == self.generation else { return }
        stop()
        #if os(iOS)
        // Lets music or a podcast that was ducked come back up.
        AudioSessionSwitch.deactivate()
        #endif
        onFinish?()
    }

    // MARK: Directly, if the engine can't be used

    private func speakDirectly(_ rest: ArraySlice<SpeechPacing.Sentence>, voice: AVSpeechSynthesisVoice?) {
        playback.stop()
        speakingDirectly = true
        for sentence in rest {
            let utterance = Self.utterance(sentence.text, voice: voice)
            utterance.postUtteranceDelay = sentence.pauseAfter
            synthesizer.speak(utterance)
            lastDirect = ObjectIdentifier(utterance)
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, willSpeakRangeOfSpeechString characterRange: NSRange, utterance: AVSpeechUtterance) {
        Task { @MainActor in
            if self.speakingDirectly { VoicePresence.shared.pulse() }
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in
            guard self.speakingDirectly, id == self.lastDirect else { return }
            self.finished(self.generation)
        }
    }
}

/// Whether a sentence produced any audio, and whether its end has been reported. Touched only
/// on the synthesiser's queue, one sentence at a time.
private final class SentenceProgress: @unchecked Sendable {
    var played = false
    private var ended = false

    func finish() -> Bool {
        defer { ended = true }
        return !ended
    }
}

/// Plays the synthesiser's audio and measures how loud it is as it plays.
private final class SpeechPlayback: @unchecked Sendable {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let lock = NSLock()
    /// The float format the player is connected with.
    private var format: AVAudioFormat?
    private var converter: AVAudioConverter?
    /// Called on the audio thread with the level, from 0 to 1, of each stretch as it plays.
    var onLevel: (@Sendable (Double) -> Void)?

    init() {
        engine.attach(player)
    }

    /// Goes up with every stop, so audio still arriving for a stopped answer is dropped.
    private var currentEpoch = 0
    var epoch: Int {
        lock.lock()
        defer { lock.unlock() }
        return currentEpoch
    }

    /// Queues a buffer from the synthesiser. False if it couldn't be played.
    func play(_ buffer: AVAudioPCMBuffer, epoch: Int) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard epoch == currentEpoch else { return true }
        guard let target = AVAudioFormat(standardFormatWithSampleRate: buffer.format.sampleRate,
                                         channels: buffer.format.channelCount) else { return false }
        if format != target {
            player.stop()
            if engine.isRunning { engine.stop() }
            player.removeTap(onBus: 0)
            let onLevel = onLevel
            let measure: AVAudioNodeTapBlock = { buffer, _ in onLevel?(SpeechPlayback.level(of: buffer)) }
            #if os(iOS)
            do {
                try engine.connectNode(player, to: engine.mainMixerNode, format: target)
                try player.installTapReportingErrors(onBus: 0, bufferSize: 1024, format: target, block: measure)
            } catch {
                return false
            }
            #else
            engine.connect(player, to: engine.mainMixerNode, format: target)
            player.installTap(onBus: 0, bufferSize: 1024, format: target, block: measure)
            #endif
            format = target
            converter = nil
        }
        guard let audio = convert(buffer, to: target) else { return false }
        do {
            if !engine.isRunning {
                engine.prepare()
                try engine.start()
            }
        } catch {
            return false
        }
        player.scheduleBuffer(audio)
        if !player.isPlaying {
            #if os(iOS)
            do { try player.playAudio() } catch { return false }
            #else
            player.play()
            #endif
        }
        return true
    }

    /// Queues silence, then calls `done` once everything before it has been heard.
    func pause(seconds: Double, done: @escaping @Sendable () -> Void) {
        lock.lock()
        defer { lock.unlock() }
        guard let format, engine.isRunning else {
            done()
            return
        }
        let frames = AVAudioFrameCount(max(1, seconds * format.sampleRate))
        guard let silence = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else {
            done()
            return
        }
        silence.frameLength = frames
        if let channels = silence.floatChannelData {
            for channel in 0..<Int(format.channelCount) {
                channels[channel].update(repeating: 0, count: Int(frames))
            }
        }
        player.scheduleBuffer(silence, completionCallbackType: .dataPlayedBack) { _ in done() }
    }

    func stop() {
        lock.lock()
        defer { lock.unlock() }
        currentEpoch += 1
        player.stop()
        if engine.isRunning { engine.stop() }
    }

    private func convert(_ buffer: AVAudioPCMBuffer, to target: AVAudioFormat) -> AVAudioPCMBuffer? {
        if buffer.format == target { return buffer }
        if converter == nil || converter?.inputFormat != buffer.format {
            converter = AVAudioConverter(from: buffer.format, to: target)
        }
        guard let converter,
              let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: buffer.frameLength) else { return nil }
        do {
            try converter.convert(to: output, from: buffer)
            return output
        } catch {
            return nil
        }
    }

    private static func level(of buffer: AVAudioPCMBuffer) -> Double {
        guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
        let count = Int(buffer.frameLength)
        var sum: Float = 0
        for index in 0..<count { sum += samples[index] * samples[index] }
        return SpeechPacing.level(rms: Double((sum / Float(count)).squareRoot()))
    }
}

/// The voices installed on this device, best first for the user's language.
@MainActor
enum VoiceLibrary {
    static var language: String { AVSpeechSynthesisVoice.currentLanguageCode() }

    static func installed() -> [VoiceOption] {
        AVSpeechSynthesisVoice.speechVoices()
            .filter { !$0.voiceTraits.contains(.isNoveltyVoice) }
            .map { voice in
                let quality: VoiceQuality = switch voice.quality {
                case .premium: .premium
                case .enhanced: .enhanced
                default: .standard
                }
                return VoiceOption(id: voice.identifier, name: voice.name, language: voice.language,
                                   quality: quality, isPersonal: voice.voiceTraits.contains(.isPersonalVoice))
            }
    }

    static func ranked() -> [VoiceOption] {
        VoiceRanking.ranked(installed(), language: language)
    }

    static func voice(saved identifier: String?) -> AVSpeechSynthesisVoice? {
        if let choice = VoiceRanking.choose(saved: identifier, from: installed(), language: language),
           let voice = AVSpeechSynthesisVoice(identifier: choice.id) {
            return voice
        }
        return AVSpeechSynthesisVoice(language: language)
    }

    static var personalVoiceStatus: AVSpeechSynthesizer.PersonalVoiceAuthorizationStatus {
        AVSpeechSynthesizer.personalVoiceAuthorizationStatus
    }

    /// Asks once. A Personal Voice the user made then appears in the list, still only on the device.
    static func requestPersonalVoice() async -> AVSpeechSynthesizer.PersonalVoiceAuthorizationStatus {
        await withCheckedContinuation { continuation in
            AVSpeechSynthesizer.requestPersonalVoiceAuthorization { continuation.resume(returning: $0) }
        }
    }
}

/// What the speaking mark shows: whether Inglenook is speaking or listening, how loud, and whether
/// the tile is out or tucked to its tab.
@MainActor
@Observable
final class VoicePresence {
    static let shared = VoicePresence()
    /// How long after the voice stops the tile tucks away.
    static let tuckDelay = Duration.milliseconds(2500)

    private(set) var speaking = false
    /// From 0 to 1, while speaking.
    private(set) var level = 0.0
    /// The hands-free microphone is listening.
    var listening = false {
        didSet { if listening != oldValue { settle() } }
    }
    /// A hands-free conversation is going, so the tile stays out between turns.
    var handsFree = false {
        didSet { if handsFree != oldValue { settle() } }
    }
    /// The tile is out. Otherwise only its tab shows.
    private(set) var expanded = false
    private var hiddenByUser = false
    private var tuck: Task<Void, Never>?
    private var fade: Task<Void, Never>?

    func startedSpeaking() {
        speaking = true
        level = 0
        // A new answer brings the tile out, even if the last one was hidden.
        hiddenByUser = false
        settle()
    }

    func stoppedSpeaking() {
        guard speaking else { return }
        speaking = false
        level = 0
        settle()
    }

    func heard(_ level: Double) {
        if speaking { self.level = level }
    }

    /// A word began, when the level can't be measured from the audio.
    func pulse() {
        guard speaking else { return }
        level = 0.75
        fade?.cancel()
        fade = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(160))
            guard !Task.isCancelled else { return }
            self?.level = 0.2
        }
    }

    /// The chevron. Never stops the voice.
    func hide() {
        hiddenByUser = true
        tuck?.cancel()
        expanded = false
    }

    /// A tap on the tab.
    func show() {
        hiddenByUser = false
        expanded = true
        settle()
    }

    private func settle() {
        tuck?.cancel()
        if speaking || listening || handsFree {
            if !hiddenByUser { expanded = true }
            return
        }
        guard expanded else { return }
        tuck = Task { [weak self] in
            try? await Task.sleep(for: Self.tuckDelay)
            guard !Task.isCancelled else { return }
            self?.expanded = false
        }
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
    /// How long Inglenook waits for you to start before it stops listening.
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
        VoicePresence.shared.listening = true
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
        AudioSessionSwitch.deactivate()
        if phase == .listening { phase = .idle }
        VoicePresence.shared.listening = false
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

    private func startAudio(onBuffer: @escaping @Sendable (AVAudioPCMBuffer) -> Void) async throws {
        try await AudioSessionSwitch.activate(.record, mode: .measurement, options: .duckOthers)
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        input.removeTap(onBus: 0)
        try input.installTapReportingErrors(onBus: 0, bufferSize: 4096, format: format) { buffer, _ in onBuffer(buffer) }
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
        try await startAudio { buffer in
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
        try await startAudio { buffer in request.append(buffer) }
        startedListening()
        finish = {
            request.endAudio()
            // Gives the recogniser a moment to deliver its last words before the task ends.
            try? await Task.sleep(for: .milliseconds(400))
            task.finish()
        }
    }
}

/// Switches the shared audio session with Apple's asynchronous calls, which don't block the main
/// thread. Each switch waits for the one before, so a stop followed at once by a start never lands
/// the other way round, and the category only changes while the session is inactive.
@MainActor
enum AudioSessionSwitch {
    private static var last: Task<Void, Never>?

    static func activate(
        _ category: AVAudioSession.Category, mode: AVAudioSession.Mode,
        options: AVAudioSession.CategoryOptions
    ) async throws {
        let previous = last
        let switching = Task { () throws -> Void in
            await previous?.value
            let session = AVAudioSession.sharedInstance()
            // Changing the category of an active session blocks too, so only change it when it differs.
            if session.category != category || session.mode != mode || session.categoryOptions != options {
                try session.setCategory(category, mode: mode, options: options)
            }
            _ = try await session.activate()
        }
        last = Task { _ = try? await switching.value }
        try await switching.value
    }

    /// Lets music or a podcast that was ducked come back up.
    static func deactivate() {
        let previous = last
        last = Task {
            await previous?.value
            _ = try? await AVAudioSession.sharedInstance().deactivate(options: .notifyOthersOnDeactivation)
        }
    }
}

extension AVAudioNode {
    /// iOS 27's tap, which reports why it couldn't be installed. Its Swift form isn't in the SDK
    /// yet, so this calls the Objective-C method directly.
    func installTapReportingErrors(
        onBus bus: AVAudioNodeBus, bufferSize: AVAudioFrameCount, format: AVAudioFormat?,
        block: @escaping AVAudioNodeTapBlock
    ) throws {
        // Swift imports the error in the middle as a throw, with `error: ()` holding its place.
        try __installTap(onBus: bus, bufferSize: bufferSize, format: format, error: (), block: block)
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
