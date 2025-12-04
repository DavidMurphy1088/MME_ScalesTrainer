import AudioToolbox
import Foundation

/// Renders transcribed notes into a standard MIDI file.
final class MIDIScoreWriter {
    struct Configuration {
        let tempo: Double
        let ticksPerQuarter: UInt16
        
        static let `default` = Configuration(tempo: 120, ticksPerQuarter: 480)
    }
    
    func render(notes: [TranscribedNote],
                configuration: Configuration = .default) throws -> URL {
        guard !notes.isEmpty else {
            throw NSError(domain: "MIDIScoreWriter",
                          code: -20,
                          userInfo: [NSLocalizedDescriptionKey: "No notes to render."])
        }
        
        var sequence: MusicSequence?
        NewMusicSequence(&sequence)
        guard let sequence else {
            throw NSError(domain: "MIDIScoreWriter",
                          code: -21,
                          userInfo: [NSLocalizedDescriptionKey: "Unable to allocate MusicSequence"])
        }
        
        var track: MusicTrack?
        MusicSequenceNewTrack(sequence, &track)
        guard let track else {
            throw NSError(domain: "MIDIScoreWriter",
                          code: -22,
                          userInfo: [NSLocalizedDescriptionKey: "Unable to create MIDI track"])
        }
        
        var tempoTrack: MusicTrack?
        MusicSequenceGetTempoTrack(sequence, &tempoTrack)
        if let tempoTrack {
            MusicTrackNewExtendedTempoEvent(tempoTrack,
                                            0,
                                            configuration.tempo)
        }
        
        let secondsPerBeat = 60.0 / configuration.tempo
        for note in notes {
            let startBeats = note.startTime / secondsPerBeat
            let durationBeats = max(0.05, note.duration) / secondsPerBeat
            let velocity = UInt8(max(1, min(127, Int(note.velocity * 127.0))))
            var midiMessage = MIDINoteMessage(channel: note.hand == .left ? 0 : 1,
                                              note: UInt8(note.midiNote),
                                              velocity: velocity,
                                              releaseVelocity: 0,
                                              duration: Float32(durationBeats))
            MusicTrackNewMIDINoteEvent(track,
                                       MusicTimeStamp(startBeats),
                                       &midiMessage)
        }
        
        let destinationURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("piano-transcription-\(UUID().uuidString).mid")
        try checkError(
            MusicSequenceFileCreate(sequence,
                                    destinationURL as CFURL,
                                    .midiType,
                                    MusicSequenceFileFlags.eraseFile,
                                    configuration.ticksPerQuarter)
        )
        return destinationURL
    }
    
    private func checkError(_ status: OSStatus) throws {
        guard status == noErr else {
            throw NSError(domain: NSOSStatusErrorDomain,
                          code: Int(status),
                          userInfo: [NSLocalizedDescriptionKey: "CoreMIDI returned \(status)"])
        }
    }
}
