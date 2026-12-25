// On-device transcription with Cohere Transcribe 2.0 (Core ML, via FluidAudio).
// Nothing here uses the network: models are read from a folder, never downloaded.
import Foundation
#if canImport(FluidAudio)
import FluidAudio
#endif

enum LocalModel: String, CaseIterable {
    case nano = "local/cohere-transcribe-2.0-nano"
    case full = "local/cohere-transcribe-2.0"

    /// Anything under local/ stays on this Mac, including ids this version doesn't know.
    static func isLocal(_ id: String) -> Bool { id.hasPrefix("local/") }

    var label: String {
        switch self {
        case .nano: return "Local: Cohere Nano (fast)"
        case .full: return "Local: Cohere 2.0 (more accurate, 4 GB)"
        }
    }

    /// Always the real Application Support folder, also when KUNYU_DATA_DIR moves the history.
    static let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("\(appName)/models", isDirectory: true)

    var folder: URL { Self.root.appendingPathComponent(String(rawValue.dropFirst("local/".count)), isDirectory: true) }

    var isInstalled: Bool {
        let decoder = self == .nano ? "cohere_decoder_cache_external_v5_int8" : "cohere_decoder_cache_external_v5"
        return ["cohere_encoder_v3.mlmodelc/weights/weight.bin", "\(decoder).mlmodelc/weights/weight.bin",
                "cohere_cross_kv.mlmodelc/weights/weight.bin", "vocab.json"].allSatisfy {
            FileManager.default.fileExists(atPath: folder.appendingPathComponent($0).path)
        }
    }

    /// Models offered in the menu: files present, and a build that can run them (Apple Silicon).
    static var installed: [LocalModel] {
        #if canImport(FluidAudio)
        return allCases.filter(\.isInstalled)
        #else
        return []
        #endif
    }
}

#if canImport(FluidAudio)
/// Keeps one model in memory; switching models frees the other.
actor LocalEngine {
    static let shared = LocalEngine()
    private var loaded: (id: LocalModel, task: Task<CoherePipeline.LoadedModels, Error>)?
    private let pipeline = CoherePipeline()

    func models(_ m: LocalModel) async throws -> CoherePipeline.LoadedModels {
        if let loaded, loaded.id == m { return try await loaded.task.value }
        guard m.isInstalled else { throw KunyuError(message: "Local model files are missing in \(m.folder.path)") }
        let task = Task {
            try await CoherePipeline.loadModels(encoderDir: m.folder, decoderDir: m.folder, vocabDir: m.folder,
                                                model: m == .nano ? .transcribe2Nano : .transcribe2,
                                                wordTimestamps: false)
        }
        loaded = (m, task)
        do { return try await task.value } catch {
            if loaded?.id == m { loaded = nil }  // let the next dictation try again
            throw error
        }
    }

    func unload() { loaded = nil }

    func transcribe(_ file: URL, _ m: LocalModel, language: String?) async throws -> Transcript {
        let models = try await models(m)
        let samples = try AudioConverter().resampleAudioFile(file)
        var lang: CohereAsrConfig.Language?
        if let language, !language.isEmpty {
            guard let l = CohereAsrConfig.Language(rawValue: language) else {
                throw KunyuError(message: "This local model doesn't support the language “\(language)”")
            }
            lang = l
        }
        // Past 35 s FluidAudio's sliding windows lose whole Chinese sentences. It cuts at pauses instead when
        // told the language is Chinese; with auto-detect it can't know, so ask for that explicitly.
        let r = try await pipeline.transcribeLong(audio: samples, models: models, language: lang,
                                                  transcriptMode: .clean,
                                                  chunking: lang == nil ? .pauseAligned() : .automatic)
        return Transcript(warning: r.cappedWindows > 0 ? "Very dense speech: the end of a passage may be missing" : nil,
                          text: r.text.trimmingCharacters(in: .whitespacesAndNewlines),
                          seconds: Double(samples.count) / 16000, cost: nil)
    }
}
#endif

func transcribeLocally(_ file: URL, model: String, language: String?) async throws -> Transcript {
    guard let m = LocalModel(rawValue: model) else { throw KunyuError(message: "Unknown local model “\(model)”") }
    #if canImport(FluidAudio)
    return try await LocalEngine.shared.transcribe(file, m, language: language)
    #else
    throw KunyuError(message: "\(m.label) needs a Mac with Apple Silicon")
    #endif
}

/// Loads a local model ahead of time, or frees memory when a cloud model is selected.
func preloadLocalModel(_ id: String) {
    #if canImport(FluidAudio)
    Task.detached(priority: .userInitiated) {
        if let m = LocalModel(rawValue: id) { _ = try? await LocalEngine.shared.models(m) }
        else { await LocalEngine.shared.unload() }
    }
    #endif
}
