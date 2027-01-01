// Recordings with no speech in them are not sent to a model: models invent text for silence
// ("Thank you.", subtitle credits). Level check after Hex's silence gate (github.com/anomalyco/hex, MIT); Hex also
// runs a speech detector after it, Kunyu doesn't, so a lone click (like the ⌥ key itself) must not count as speech.
import AVFoundation

struct Levels {
    let loudest: Float           // dBFS of the loudest 30 ms window
    let loudMs: Int              // time above -50 dBFS, in 30 ms windows
    let sustainedMs: Int         // longest run clearly above the clip's own noise floor
    /// Loud for at least 180 ms in all (a key click covers one or two windows, a short "OK" about ten),
    /// or a whisper that lasts: at least 180 ms in a row well above the background.
    var hasSpeech: Bool { loudMs >= 180 || sustainedMs >= 180 }
}

/// Measures a recording. nil = couldn't read it (then it is transcribed as before).
func measureLevels(_ file: URL) -> Levels? {
    guard let f = try? AVAudioFile(forReading: file),
          let buf = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(f.length)),
          (try? f.read(into: buf)) != nil, let data = buf.floatChannelData else { return nil }
    let n = Int(buf.frameLength)
    let window = max(1, Int(f.processingFormat.sampleRate * 0.03))
    let samples = UnsafeBufferPointer(start: data[0], count: n)
    let floorDb: Float = -120
    var levels: [Float] = []
    var i = 0
    while i < n {
        let w = samples[i..<min(n, i + window)]
        let mean = w.reduce(0.0) { $0 + Double($1) } / Double(w.count)
        let variance = w.reduce(0.0) { $0 + pow(Double($1) - mean, 2) } / Double(w.count)
        levels.append(max(floorDb, Float(20 * log10(max(variance.squareRoot(), 1e-6)))))
        i += window
    }
    let loudest = levels.max() ?? floorDb
    let audible = levels.filter { $0 > floorDb }.sorted()
    var longest = 0
    if !audible.isEmpty {
        let noiseFloor = audible[(audible.count - 1) / 10]
        let threshold = max(noiseFloor + 12, -66)
        // One quiet window between loud ones is bridged; two end the run.
        var run = 0, bridged = false
        for l in levels {
            if l >= threshold { run += 1; longest = max(longest, run); bridged = false }
            else if run == 0 { bridged = false }
            else if bridged { run = 0; bridged = false }
            else { bridged = true }
        }
    }
    return Levels(loudest: loudest, loudMs: levels.filter { $0 >= -50 }.count * 30, sustainedMs: longest * 30)
}
