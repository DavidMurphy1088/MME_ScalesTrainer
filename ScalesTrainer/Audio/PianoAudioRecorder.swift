import AVFoundation
import Combine

/// Records raw microphone audio into a temporary file.
final class PianoAudioRecorder: ObservableObject {
    enum RecorderError: Error, LocalizedError {
        case unableToCreateFile
        case engineUnavailable
        
        var errorDescription: String? {
            switch self {
            case .unableToCreateFile:
                return "Could not create audio file for recording."
            case .engineUnavailable:
                return "Audio engine is not ready."
            }
        }
    }
    
    private let engine = AVAudioEngine()
    private var audioFile: AVAudioFile?
    private var outputURL: URL?
    private let bus = 0
    private let bufferSize: AVAudioFrameCount = 4096
    
    @Published private(set) var isRecording = false
    
    func startRecording() throws {
        guard !isRecording else { return }
        
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord,
                                mode: .measurement,
                                options: [.defaultToSpeaker, .allowBluetooth])
        try session.setPreferredSampleRate(44100)
        try session.setPreferredIOBufferDuration(0.0029)
        try session.setActive(true, options: .notifyOthersOnDeactivation)
        
        let format = engine.inputNode.inputFormat(forBus: bus)
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("piano-take-\(UUID().uuidString).caf")
        audioFile = try AVAudioFile(forWriting: url,
                                    settings: format.settings,
                                    commonFormat: .pcmFormatFloat32,
                                    interleaved: false)
        outputURL = url
        
        engine.inputNode.installTap(onBus: bus,
                                    bufferSize: bufferSize,
                                    format: format) { [weak self] buffer, _ in
            guard let self,
                  let audioFile = self.audioFile else { return }
            do {
                try audioFile.write(from: buffer)
            } catch {
                assertionFailure("Failed to write buffer: \(error)")
            }
        }
        
        engine.prepare()
        try engine.start()
        isRecording = true
    }
    
    /// Stops recording and returns the recorded file URL if available.
    func stopRecording() throws -> URL {
        guard isRecording else {
            throw RecorderError.engineUnavailable
        }
        engine.inputNode.removeTap(onBus: bus)
        engine.stop()
        isRecording = false
        audioFile = nil
        guard let url = outputURL else {
            throw RecorderError.unableToCreateFile
        }
        outputURL = nil
        return url
    }
    
    func cancelRecording() {
        guard isRecording else { return }
        engine.inputNode.removeTap(onBus: bus)
        engine.stop()
        isRecording = false
        audioFile = nil
        if let url = outputURL {
            try? FileManager.default.removeItem(at: url)
            outputURL = nil
        }
    }
}
