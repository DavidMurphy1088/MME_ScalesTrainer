import Combine
import Foundation

@MainActor
final class PianoTranscriptionViewModel: ObservableObject {
    enum Status: Equatable {
        case idle
        case recording
        case transcribing
        case rendering
        case finished(URL)
        case error(String)
        
        var message: String {
            switch self {
            case .idle:
                return "Ready to capture a performance."
            case .recording:
                return "Recording… tap stop when the performance is complete."
            case .transcribing:
                return "Analyzing audio and detecting polyphonic notes…"
            case .rendering:
                return "Generating MIDI score…"
            case .finished:
                return "MIDI file created. You can preview or share it."
            case .error(let message):
                return message
            }
        }
    }
    
    @Published private(set) var status: Status = .idle
    @Published private(set) var latestMidiURL: URL?
    @Published private(set) var detectedNotes: [TranscribedNote] = []
    
    private let recorder = PianoAudioRecorder()
    private let midiWriter = MIDIScoreWriter()
    private let transcriptionService: PianoTranscriptionService?
    private var cancellables = Set<AnyCancellable>()
    
    private var recordedAudioURL: URL?
    
    init() {
        transcriptionService = try? PianoTranscriptionService()
        
        recorder.$isRecording
            .receive(on: DispatchQueue.main)
            .sink { [weak self] isRecording in
                guard let self else { return }
                if isRecording {
                    self.status = .recording
                } else if self.status == .recording {
                    self.status = .idle
                }
            }
            .store(in: &cancellables)
        
        if transcriptionService == nil {
            status = .error("PolyphonicPianoTranscription.mlmodelc is missing from the bundle.")
        }
    }
    
    func toggleRecording() {
        switch status {
        case .recording:
            stopRecording()
        default:
            startRecording()
        }
    }
    
    func reset() {
        recorder.cancelRecording()
        recordedAudioURL = nil
        latestMidiURL = nil
        detectedNotes = []
        status = .idle
    }
    
    private func startRecording() {
        do {
            try recorder.startRecording()
            recordedAudioURL = nil
            latestMidiURL = nil
            detectedNotes = []
        } catch {
            status = .error(error.localizedDescription)
        }
    }
    
    private func stopRecording() {
        do {
            guard let transcriptionService else {
                status = .error("Transcription model failed to load.")
                return
            }
            let url = try recorder.stopRecording()
            recordedAudioURL = url
            status = .transcribing
            transcriptionService.transcribe(fileURL: url) { [weak self] result in
                guard let self else { return }
                switch result {
                case .success(let notes):
                    self.detectedNotes = notes
                    self.exportMidi(from: notes)
                case .failure(let error):
                    self.status = .error(error.localizedDescription)
                }
            }
        } catch {
            status = .error(error.localizedDescription)
        }
    }
    
    private func exportMidi(from notes: [TranscribedNote]) {
        guard !notes.isEmpty else {
            status = .error("No notes were detected in the recording.")
            return
        }
        status = .rendering
        do {
            let midiURL = try midiWriter.render(notes: notes)
            latestMidiURL = midiURL
            status = .finished(midiURL)
        } catch {
            status = .error(error.localizedDescription)
        }
    }
}
