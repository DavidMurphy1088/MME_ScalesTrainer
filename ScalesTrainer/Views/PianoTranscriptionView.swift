import SwiftUI
import UniformTypeIdentifiers

struct PianoTranscriptionView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var viewModel = PianoTranscriptionViewModel()
    
    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Text(viewModel.status.message)
                    .font(.headline)
                    .multilineTextAlignment(.center)
                    .padding()
                    .frame(maxWidth: .infinity)
                    .background(Color(.secondarySystemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                
                HStack(spacing: 16) {
                    Button {
                        viewModel.toggleRecording()
                    } label: {
                        Label(viewModel.status == .recording ? "Stop Recording" : "Start Recording",
                              systemImage: viewModel.status == .recording ? "stop.circle.fill" : "record.circle")
                            .font(.title3)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    
                    Button(role: .destructive) {
                        viewModel.reset()
                    } label: {
                        Label("Reset", systemImage: "arrow.counterclockwise")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
                
                if !viewModel.detectedNotes.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Detected notes (\(viewModel.detectedNotes.count))")
                            .font(.subheadline)
                            .bold()
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 4) {
                                ForEach(viewModel.detectedNotes.prefix(32)) { note in
                                    HStack {
                                        Text("MIDI \(note.midiNote)")
                                        Spacer()
                                        Text(String(format: "%.2fs", note.startTime))
                                        Text(String(format: "%.2fs", note.duration))
                                            .foregroundColor(.secondary)
                                    }
                                    .font(.caption)
                                }
                            }
                        }
                        .frame(maxHeight: 150)
                    }
                    .frame(maxWidth: .infinity)
                }
                
                if let midiURL = viewModel.latestMidiURL {
                    VStack(spacing: 12) {
                        Text("MIDI file ready: \(midiURL.lastPathComponent)")
                            .font(.subheadline)
                        ShareLink(item: midiURL,
                                  preview: SharePreview("Piano transcription",
                                                        image: Image(systemName: "music.quarternote.3")))
                            .buttonStyle(.borderedProminent)
                    }
                    .frame(maxWidth: .infinity)
                }
                
                Spacer()
            }
            .padding()
            .navigationTitle("Audio → MIDI")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") {
                        dismiss()
                    }
                }
            }
        }
    }
}
