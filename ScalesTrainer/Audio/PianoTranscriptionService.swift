import AVFoundation
import CoreML
import SoundAnalysis

struct TranscribedNote: Identifiable {
    enum Hand {
        case left
        case right
    }
    
    let id = UUID()
    let midiNote: Int
    let startTime: TimeInterval
    let duration: TimeInterval
    let velocity: Float
    let hand: Hand
}

/// Wraps a Core ML polyphonic piano transcription model exposed through SoundAnalysis.
final class PianoTranscriptionService {
    struct Configuration {
        let onsetThreshold: Double
        let offsetGracePeriod: TimeInterval
        let velocityExponent: Double
        
        static let `default` = Configuration(onsetThreshold: 0.45,
                                             offsetGracePeriod: 0.08,
                                             velocityExponent: 0.35)
    }
    
    private let request: SNClassifySoundRequest
    private let configuration: Configuration
    private let analysisQueue = DispatchQueue(label: "PianoTranscriptionService.analysis")
    
    init(modelURL: URL? = Bundle.main.url(forResource: "PolyphonicPianoTranscription",
                                          withExtension: "mlmodelc"),
         configuration: Configuration = .default) throws {
        guard let url = modelURL else {
            throw NSError(domain: "PianoTranscriptionService",
                          code: -10,
                          userInfo: [NSLocalizedDescriptionKey: "Missing PolyphonicPianoTranscription.mlmodelc in bundle."])
        }
        let model = try MLModel(contentsOf: url)
        self.request = try SNClassifySoundRequest(mlModel: model)
        self.configuration = configuration
    }
    
    func transcribe(fileURL: URL,
                    completion: @escaping (Result<[TranscribedNote], Error>) -> Void) {
        analysisQueue.async {
            do {
                let analyzer = try SNAudioFileAnalyzer(url: fileURL)
                let aggregator = PolyphonicResultAggregator(configuration: self.configuration) { result in
                    DispatchQueue.main.async {
                        completion(result)
                    }
                }
                try analyzer.add(self.request, withObserver: aggregator)
                analyzer.analyze()
            } catch {
                DispatchQueue.main.async {
                    completion(.failure(error))
                }
            }
        }
    }
}

/// Converts frame-level classification results into MIDI style note events.
private final class PolyphonicResultAggregator: NSObject, SNResultsObserving {
    private struct ActiveNote {
        var start: TimeInterval
        var lastSeen: TimeInterval
        var velocity: Float
    }
    
    private let configuration: PianoTranscriptionService.Configuration
    private var activeNotes: [Int: ActiveNote] = [:]
    private var collectedNotes: [TranscribedNote] = []
    private let completion: (Result<[TranscribedNote], Error>) -> Void
    
    private let onsetPrefix = "note_on_"
    private let offsetPrefix = "note_off_"
    
    init(configuration: PianoTranscriptionService.Configuration,
         completion: @escaping (Result<[TranscribedNote], Error>) -> Void) {
        self.configuration = configuration
        self.completion = completion
    }
    
    func request(_ request: SNRequest, didProduce result: SNResult) {
        guard let classificationResult = result as? SNClassificationResult else { return }
        let timestamp = classificationResult.timeRange.start.seconds
        
        let strongClassifications = classificationResult.classifications.filter { $0.confidence >= configuration.onsetThreshold }
        
        var handledNotes = Set<Int>()
        for classification in strongClassifications {
            if classification.identifier.hasPrefix(onsetPrefix),
               let midi = Int(classification.identifier.replacingOccurrences(of: onsetPrefix, with: "")) {
                let velocity = powf(Float(classification.confidence), Float(configuration.velocityExponent))
                activeNotes[midi] = ActiveNote(start: timestamp,
                                               lastSeen: timestamp,
                                               velocity: velocity)
                handledNotes.insert(midi)
                continue
            }
            
            if classification.identifier.hasPrefix(offsetPrefix),
               let midi = Int(classification.identifier.replacingOccurrences(of: offsetPrefix, with: "")) {
                finalizeNoteIfPresent(midi: midi, endTime: timestamp)
                handledNotes.insert(midi)
            }
        }
        
        /// Close notes that have not received updates recently.
        let staleNotes = activeNotes.filter { timestamp - $0.value.lastSeen > configuration.offsetGracePeriod }
        for (midi, _) in staleNotes where !handledNotes.contains(midi) {
            finalizeNoteIfPresent(midi: midi, endTime: timestamp)
        }
        
        for midi in handledNotes {
            activeNotes[midi]?.lastSeen = timestamp
        }
    }
    
    func requestDidComplete(_ request: SNRequest) {
        for (midi, active) in activeNotes {
            finalizeNote(midi: midi,
                         start: active.start,
                         end: active.lastSeen + configuration.offsetGracePeriod,
                         velocity: active.velocity)
        }
        completion(.success(collectedNotes.sorted { $0.startTime < $1.startTime }))
    }
    
    func request(_ request: SNRequest, didFailWithError error: Error) {
        completion(.failure(error))
    }
    
    private func finalizeNoteIfPresent(midi: Int, endTime: TimeInterval) {
        guard let active = activeNotes[midi] else { return }
        finalizeNote(midi: midi, start: active.start, end: endTime, velocity: active.velocity)
        activeNotes.removeValue(forKey: midi)
    }
    
    private func finalizeNote(midi: Int,
                              start: TimeInterval,
                              end: TimeInterval,
                              velocity: Float) {
        let duration = max(0.05, end - start)
        let hand: TranscribedNote.Hand = midi < 60 ? .left : .right
        let note = TranscribedNote(midiNote: midi,
                                   startTime: start,
                                   duration: duration,
                                   velocity: velocity,
                                   hand: hand)
        collectedNotes.append(note)
    }
}
