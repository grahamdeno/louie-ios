import AVFoundation

/// Listens through the phone's microphone and hands over the sound as it comes. It keeps nothing itself.
/// Opened only by the tuner, the guitar recorder and the click-delay test.
final class Microphone: @unchecked Sendable {
    enum Trouble: Error { case notAllowed, unavailable }

    // made anew each time: an old engine can remember a microphone that is gone
    private var engine = AVAudioEngine()
    private var player = AVAudioPlayerNode()
    private(set) var on = false
    private var watchers: [NSObjectProtocol] = []
    /// The phone took the sound away (a call, another app): the microphone is off.
    var onCut: (() -> Void)?

    static var allowed: Bool? {
        switch AVAudioApplication.shared.recordPermission {
        case .granted: return true
        case .denied: return false
        default: return nil
        }
    }
    static func ask() async -> Bool { await AVAudioApplication.requestRecordPermission() }

    /// Sound arrives on its own queue as samples, their rate, and the clock's second of the first one.
    func start(_ hear: @escaping ([Float], Double, Double) -> Void) throws {
        guard !on else { return }
        guard Self.allowed == true else { throw Trouble.notAllowed }
        try PhoneSound.forListening()
        engine = AVAudioEngine()
        player = AVAudioPlayerNode()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw Trouble.unavailable }
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1))
        input.installTap(onBus: 0, bufferSize: 2048, format: format) { b, when in
            guard let d = b.floatChannelData else { return }
            hear(Array(UnsafeBufferPointer(start: d[0], count: Int(b.frameLength))), format.sampleRate, AVAudioTime.seconds(forHostTime: when.hostTime))
        }
        do { try engine.start() } catch { input.removeTap(onBus: 0); throw Trouble.unavailable }
        on = true
        let c = NotificationCenter.default
        watchers = [
            c.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] n in
                if n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.began.rawValue { self?.cut() }
            },
            c.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in if self?.engine.isRunning == false { self?.cut() } }
        ]
    }

    /// Plays a sound while listening, at a second of the clock or now.
    func play(_ b: AVAudioPCMBuffer?, at second: Double? = nil, insteadOfLast: Bool = false) {
        guard on, engine.isRunning, let b = b else { return }
        player.scheduleBuffer(b, at: second.map { AVAudioTime(hostTime: AVAudioTime.hostTime(forSeconds: $0)) }, options: insteadOfLast ? .interrupts : [], completionHandler: nil)
        if !player.isPlaying { player.play() }
    }

    private func cut() {
        guard on else { return }
        stop()
        onCut?()
    }

    func stop() {
        guard on else { return }
        on = false
        watchers.forEach { NotificationCenter.default.removeObserver($0) }
        watchers = []
        engine.inputNode.removeTap(onBus: 0)
        player.stop()
        engine.stop()
        PhoneSound.done()
    }
}
