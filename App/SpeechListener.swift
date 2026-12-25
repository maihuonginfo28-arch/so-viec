import AVFoundation
import Speech

/// Nghe tiếng Việt và trả chữ dần dần. Tự dừng khi người nói im lặng 2 giây.
@MainActor
final class SpeechListener: ObservableObject {
    @Published private(set) var text = ""
    @Published private(set) var isListening = false
    @Published var problem: String?

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "vi-VN"))
    private var microphone: Microphone?
    private var task: SFSpeechRecognitionTask?
    private var silence: Task<Void, Never>?
    private var onFinish: ((String) -> Void)?
    /// Kết quả của lần nghe cũ đến muộn sẽ bị bỏ qua.
    private var session = 0

    func start(onFinish: @escaping (String) -> Void) async {
        guard !isListening else { return }
        problem = nil
        text = ""
        guard await Self.askPermission() else {
            problem = "Chưa có quyền dùng micro hoặc nhận dạng giọng nói. Mở Cài đặt > Ứng dụng > Sổ Việc để cho phép."
            return
        }
        guard let recognizer, recognizer.isAvailable else {
            problem = "Chưa nhận dạng được tiếng Việt lúc này. Hãy kiểm tra mạng rồi thử lại, hoặc gõ câu lệnh."
            return
        }
        guard !isListening else { return }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.taskHint = .dictation
        request.contextualStrings = ["báo giá", "xưởng", "container", "gỗ sồi", "EUDR", "nhắc tôi", "đặt lịch", "lịch hẹn"]
        do {
            microphone = try Microphone(feeding: request)
        } catch {
            problem = "Không mở được micro. Hãy tắt cuộc gọi hoặc ứng dụng khác đang dùng micro rồi thử lại."
            return
        }
        self.onFinish = onFinish
        isListening = true
        session += 1
        let current = session
        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            let heard = result?.bestTranscription.formattedString
            let ended = (result?.isFinal ?? false) || error != nil
            Task { @MainActor in self?.receive(heard, ended: ended, session: current) }
        }
        waitForSilence(seconds: 8)
    }

    private func receive(_ heard: String?, ended: Bool, session: Int) {
        guard isListening, session == self.session else { return }
        if let heard, !heard.isEmpty, heard != text {
            text = heard
            waitForSilence(seconds: 2)
        }
        if ended { finish() }
    }

    private func waitForSilence(seconds: Double) {
        silence?.cancel()
        silence = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.finish()
        }
    }

    func finish() {
        guard isListening else { return }
        close()
        let callback = onFinish
        onFinish = nil
        if text.isEmpty {
            problem = "Chưa nghe được gì. Hãy bấm micro và nói lại."
        } else {
            callback?(text)
        }
    }

    #if DEBUG
    /// Chỉ dùng khi thử app: iPhone giả lập không có người nói, nên cho sẵn câu nghe được.
    func pretend(_ sentence: String) {
        text = sentence
        isListening = true
    }
    #endif

    func cancel() {
        guard isListening else { return }
        close()
        onFinish = nil
    }

    private func close() {
        isListening = false
        silence?.cancel()
        microphone?.stop()
        microphone = nil
        task?.cancel()
        task = nil
    }

    private nonisolated static func askPermission() async -> Bool {
        let speech = await withCheckedContinuation { done in
            SFSpeechRecognizer.requestAuthorization { done.resume(returning: $0 == .authorized) }
        }
        guard speech else { return false }
        return await AVAudioApplication.requestRecordPermission()
    }
}

/// Tách riêng khỏi MainActor vì âm thanh được gửi về trên luồng khác.
private final class Microphone {
    private let engine = AVAudioEngine()
    private let request: SFSpeechAudioBufferRecognitionRequest

    init(feeding request: SFSpeechAudioBufferRecognitionRequest) throws {
        self.request = request
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.record, mode: .measurement, options: .duckOthers)
        try session.setActive(true, options: .notifyOthersOnDeactivation)
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
            throw NSError(domain: "SoViec.Microphone", code: 1)
        }
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in request.append(buffer) }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
            throw error
        }
    }

    func stop() {
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        request.endAudio()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

@MainActor
enum Speaker {
    private static let synthesizer = AVSpeechSynthesizer()

    static func say(_ text: String) {
        stop()
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: .duckOthers)
        let u = AVSpeechUtterance(string: text)
        u.voice = AVSpeechSynthesisVoice(language: "vi-VN")
        synthesizer.speak(u)
    }

    static func stop() { synthesizer.stopSpeaking(at: .immediate) }
}
