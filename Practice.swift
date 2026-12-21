import AVFoundation
import Accelerate
import SwiftUI

struct Card: Identifiable {
  let id: UUID
  let english: String
  let spanish: String
  static func key(_ text: String) -> String {
    text.lowercased().precomposedStringWithCanonicalMapping.split { !$0.isLetter && !$0.isNumber }
      .joined(separator: " ")
  }
  static func vocabulary(_ history: [Phrase]) -> [Card] {
    var seen = Set<String>()
    return history.compactMap { p in
      let en = (p.source == "en" ? p.original : p.result).trimmingCharacters(
        in: .whitespacesAndNewlines)
      let es = (p.source == "es" ? p.original : p.result).trimmingCharacters(
        in: .whitespacesAndNewlines)
      guard !key(en).isEmpty, !key(es).isEmpty, seen.insert(key(en) + "|" + key(es)).inserted else {
        return nil
      }
      return Card(id: p.id, english: en, spanish: es)
    }
  }
}

struct Clip: Sendable {
  let samples: [Float]
  let rate: Double
}

// Only practice requests retain samples. No audio is written to disk.
final class SampleBox: @unchecked Sendable {
  private let lock = NSLock()
  private var values = [Float]()
  private var rate = 0.0
  func append(_ buffer: AVAudioPCMBuffer) {
    let count = Int(buffer.frameLength)
    guard count > 0 else { return }
    lock.lock()
    defer { lock.unlock() }
    if rate == 0 {
      rate = buffer.format.sampleRate
      values.reserveCapacity(Int(rate * 17))
    }
    guard rate == buffer.format.sampleRate, values.count + count <= Int(rate * 18) else { return }
    let step = buffer.stride
    if let f = buffer.floatChannelData?[0] {
      if step == 1 {
        values.append(contentsOf: UnsafeBufferPointer(start: f, count: count))
      } else {
        for i in 0..<count { values.append(f[i * step]) }
      }
    } else if let f = buffer.int16ChannelData?[0] {
      for i in 0..<count { values.append(Float(f[i * step]) / 32768) }
    }
  }
  // Read a short window under the same lock as the audio tap, without copying the clip.
  func meter() -> (samples: Int, level: Float) {
    lock.lock()
    defer { lock.unlock() }
    let count = min(values.count, Int(rate * 0.1))
    guard count > 0 else { return (0, 0) }
    var rms: Float = 0
    values.withUnsafeBufferPointer { buffer in
      vDSP_rmsqv(buffer.baseAddress! + values.count - count, 1, &rms, vDSP_Length(count))
    }
    return (values.count, rms)
  }
  func clip() -> Clip {
    lock.lock()
    defer { lock.unlock() }
    return Clip(samples: values, rate: rate)
  }
}

// Compare speech sounds and timing independently of transcription correctness.
// This heuristic measures resemblance to a single reference, not speaker origin.
struct Comparison: Sendable {
  let score: Int
  let advice: String
  struct Frame {
    var bands: [Float]
    var power: Float
  }
  static func frames(_ clip: Clip) -> [Frame] {
    guard clip.rate >= 8000, clip.rate <= 192000 else { return [] }
    let n = Int(clip.rate * 0.025)
    let hop = Int(clip.rate * 0.020)
    guard clip.samples.count > n else { return [] }
    let window = (0..<n).map { Float(0.5 - 0.5 * cos(2 * Double.pi * Double($0) / Double(n - 1))) }
    // Sample a windowed spectrum, then pool neighboring frequencies into bands.
    var filters = [([Float], [Float])]()
    for j in 0..<60 {
      let w = 2 * Double.pi * (160 + Double(j) * 62) / clip.rate
      var c = [Float]()
      var s = [Float]()
      for k in 0..<n {
        c.append(window[k] * Float(cos(w * Double(k))))
        s.append(window[k] * Float(sin(w * Double(k))))
      }
      filters.append((c, s))
    }
    var result = [Frame]()
    clip.samples.withUnsafeBufferPointer { b in
      for i in stride(from: 0, through: b.count - n, by: hop) {
        let x = b.baseAddress! + i
        var power: Float = 0
        vDSP_rmsqv(x, 1, &power, vDSP_Length(n))
        var bands = [Float](repeating: 0, count: 12)
        for (k, f) in filters.enumerated() {
          var a: Float = 0
          var b: Float = 0
          vDSP_dotpr(x, 1, f.0, 1, &a, vDSP_Length(n))
          vDSP_dotpr(x, 1, f.1, 1, &b, vDSP_Length(n))
          bands[k / 5] += a * a + b * b
        }
        let total = max(1e-12, bands.reduce(0, +))
        result.append(Frame(bands: bands.map { sqrt($0 / total) }, power: power))
      }
    }
    guard let peak = result.map({ $0.power }).max(), peak > 0.0005,
      let start = result.firstIndex(where: { $0.power > peak * 0.055 }),
      let end = result.lastIndex(where: { $0.power > peak * 0.055 }), end - start >= 6
    else { return [] }
    return result[start...end].map { Frame(bands: $0.bands, power: sqrt($0.power / peak)) }
  }

  static func compare(_ attempt: Clip, _ model: Clip) -> Comparison? {
    let a = frames(attempt)
    let b = frames(model)
    guard !a.isEmpty, !b.isEmpty else { return nil }
    // Banded dynamic time warping permits modest differences in speaking speed.
    var prev = [Float](repeating: .infinity, count: b.count + 1)
    prev[0] = 0
    for i in 1...a.count {
      var next = [Float](repeating: .infinity, count: b.count + 1)
      let center = i * b.count / a.count
      let width = max(4, b.count / 5 + b.count / a.count)
      for j in max(1, center - width)...min(b.count, center + width) {
        let x = a[i - 1]
        let y = b[j - 1]
        var similarity: Float = 0
        vDSP_dotpr(x.bands, 1, y.bands, 1, &similarity, 12)
        let sound = (1 - min(1, similarity)) * min(1, (x.power + y.power) * 2)
        let cost = sound + 0.32 * abs(x.power - y.power)
        next[j] = cost + min(prev[j - 1], prev[j] + 0.055, next[j - 1] + 0.055)
      }
      prev = next
    }
    let ratio = Double(a.count) / Double(b.count)
    let distance = Double(prev[b.count]) / Double(max(a.count, b.count))
    guard distance.isFinite else { return nil }
    let penalty = 14 * distance + 2 * abs(log(ratio))
    let score = Int(max(1, min(10, (10 - penalty).rounded())))
    let advice =
      ratio > 1.3
      ? "Try a little faster with shorter pauses."
      : ratio < 0.77
        ? "Slow down and give each syllable time."
        : score >= 8
          ? "Close match. Try repeating it from memory."
          : "Listen for the stressed syllable and match the vowel sounds."
    return Comparison(score: score, advice: advice)
  }
}

private func renderCallback(_ box: SampleBox, done: @escaping @Sendable (Clip) -> Void) -> (
  AVAudioBuffer
) -> Void {
  { buffer in
    guard let pcm = buffer as? AVAudioPCMBuffer else { return }
    if pcm.frameLength <= 1 { done(box.clip()) } else { box.append(pcm) }
  }
}

@MainActor final class Coach: ObservableObject {
  @Published var comparison: Comparison?
  @Published var note = ""
  @Published var scoring = false
  private let renderer = AVSpeechSynthesizer()
  private let playback = AVSpeechSynthesizer()
  private var current: UUID?
  private var timeout: Task<Void, Never>?
  private var reference: AVSpeechSynthesisVoice? {
    AVSpeechSynthesisVoice.speechVoices().first { $0.language == "es-MX" && $0.name == "Paulina" }
      ?? AVSpeechSynthesisVoice.speechVoices().first { $0.language == "es-MX" }
  }
  func listen(_ text: String) {
    playback.stopSpeaking(at: .immediate)
    guard let voice = reference else {
      note = "Install a Spanish (Mexico) system voice to hear the example."
      return
    }
    let speech = AVSpeechUtterance(string: text)
    speech.voice = voice
    playback.speak(speech)
  }
  func reset() {
    current = nil
    timeout?.cancel()
    renderer.stopSpeaking(at: .immediate)
    playback.stopSpeaking(at: .immediate)
    comparison = nil
    scoring = false
    note = ""
  }
  func assess(_ clip: Clip, text: String) {
    reset()
    guard let voice = reference else {
      note = "Install a Spanish (Mexico) system voice for scoring."
      return
    }
    let id = UUID()
    current = id
    scoring = true
    let speech = AVSpeechUtterance(string: text)
    speech.voice = voice
    timeout = Task { [weak self] in
      try? await Task.sleep(for: .seconds(12))
      guard !Task.isCancelled, self?.current == id else { return }
      self?.reset()
      self?.note = "Couldn’t generate the reference. Try a shorter phrase."
    }
    renderer.write(
      speech,
      toBufferCallback: renderCallback(SampleBox()) { [weak self] model in
        Task { @MainActor [weak self] in
          guard self?.current == id else { return }
          let result = await Task.detached(priority: .userInitiated) {
            Comparison.compare(clip, model)
          }.value
          guard self?.current == id else { return }
          self?.timeout?.cancel()
          self?.current = nil
          self?.comparison = result
          self?.scoring = false
          if result == nil { self?.note = "Not enough clear audio for a score. Try again." }
        }
      })
  }
}

struct Practice: View {
  let history: [Phrase]
  let translate: () -> Void
  @StateObject private var coach = Coach()
  @StateObject private var mic = VoiceInput()
  @Environment(\.scenePhase) private var phase
  @LocalState<String> private var search = ""
  @LocalState<[Card]> private var round = []
  @LocalState<Int> private var index = 0
  @LocalState<Int> private var hints = 0
  @LocalState<String> private var heard = ""
  @LocalState<Bool> private var untranscribed = false
  @LocalState<String> private var micError = ""
  @LocalState<Bool> private var assisted = false
  @LocalState<Bool> private var attempted = false
  @LocalState<[Card]> private var reviewAgain = []
  @LocalState<Int> private var independent = 0
  @LocalState<Bool> private var firstCorrect = false
  var cards: [Card] {
    Card.vocabulary(history).filter {
      search.isEmpty || $0.spanish.localizedStandardContains(search)
        || $0.english.localizedStandardContains(search)
    }
  }
  func clearAttempt() {
    mic.cancel()
    coach.reset()
    hints = 0
    heard = ""
    untranscribed = false
    micError = ""
  }
  func newCard() {
    clearAttempt()
    assisted = false
    attempted = false
    firstCorrect = false
  }
  func start(_ deck: [Card]) {
    newCard()
    round = deck.shuffled()
    reviewAgain = []
    independent = 0
    index = 0
    search = ""
  }
  func next(_ card: Card) {
    if firstCorrect { independent += 1 } else { reviewAgain.append(card) }
    newCard()
    index += 1
  }
  func record(_ card: Card) {
    coach.reset()
    heard = ""
    untranscribed = false
    micError = ""
    let audio = SampleBox()
    mic.begin("es", capture: audio) { words in
      untranscribed = words.isEmpty
      heard = words
      let match = Card.key(words) == Card.key(card.spanish)
      if !attempted { firstCorrect = match && !assisted }
      attempted = true
      coach.assess(audio.clip(), text: (match || words.isEmpty) ? card.spanish : words)
    } failure: { message in
      micError = message
    }
  }
  var body: some View {
    Group {
      if round.isEmpty {
        review
      } else {
        ScrollView {
          VStack(alignment: .leading, spacing: 14) {
            HStack {
              Button("Review") { start([]) }
              Spacer()
              Text(index < round.count ? "Question \(index+1) of \(round.count)" : "Round complete")
                .foregroundStyle(.secondary)
            }
            ProgressView(value: Double(index), total: Double(round.count))
            if index < round.count {
              question(round[index])
            } else {
              Text("\(independent) of \(round.count) on the first try without help").font(
                .title2.bold())
              if !reviewAgain.isEmpty {
                Button("Retry missed or assisted phrases (\(reviewAgain.count))") {
                  start(reviewAgain)
                }.buttonStyle(.borderedProminent)
              }
              Button("Shuffle and repeat") { start(round) }.buttonStyle(.bordered)
            }
          }.padding(4).frame(maxWidth: .infinity, alignment: .leading)
        }.id(index)
      }
    }
    .alert("Microphone or speech input unavailable", isPresented: Binding(get: { !micError.isEmpty }, set: { if !$0 { micError = "" } })) {
      Button("OK") { micError = "" }
    } message: { Text(micError) }
    .onDisappear {
      mic.cancel()
      coach.reset()
    }
    .onChange(of: phase) {
      if phase == .background {
        mic.cancel()
        coach.reset()
      }
    }
  }
  var review: some View {
    let deck = cards
    return VStack(alignment: .leading, spacing: 10) {
      HStack {
        Text("Vocabulary").font(.title2.bold())
        Spacer()
        Button("Quiz me (\(deck.count))") { start(deck) }.buttonStyle(.borderedProminent).disabled(
          deck.isEmpty)
      }
      TextField("Search English or Spanish", text: $search).textFieldStyle(.roundedBorder)
      if !coach.note.isEmpty { Text(coach.note).foregroundStyle(.secondary) }
      if deck.isEmpty {
        Spacer()
        Text(
          history.isEmpty
            ? "Translate a word or phrase to add it to your vocabulary."
            : "No matching translations.")
        Button("Translate a phrase", action: translate)
        Spacer()
      } else {
        List(deck) { card in
          HStack {
            VStack(alignment: .leading, spacing: 4) {
              Text(card.english).foregroundStyle(.secondary)
              Text(card.spanish).font(.headline).textSelection(.enabled)
            }
            Spacer()
            Button {
              coach.listen(card.spanish)
            } label: {
              Image(systemName: "speaker.wave.2.fill").padding(6)
            }
            .buttonStyle(.borderless).accessibilityLabel("Hear \(card.spanish)")
          }.padding(.vertical, 5)
        }.listStyle(.plain)
      }
    }
  }
  @ViewBuilder func question(_ card: Card) -> some View {
    let words = card.spanish.split(whereSeparator: { $0.isWhitespace })
    let unanswered = heard.isEmpty && !untranscribed
    let matched = Card.key(heard) == Card.key(card.spanish)
    VStack(alignment: .leading, spacing: 8) {
      Text("Say this in Spanish").font(.subheadline.bold()).foregroundStyle(.secondary)
      Text(card.english).font(.title2.bold()).textSelection(.enabled)
      if hints > 0 && unanswered {
        Text(words.prefix(hints).joined(separator: " ") + (hints < words.count ? " …" : "")).font(
          .title3)
      }
    }.padding(14).frame(maxWidth: .infinity, alignment: .leading).background(
      .teal.opacity(0.1), in: RoundedRectangle(cornerRadius: 14))
    if mic.active {
      VStack(alignment:.leading,spacing:8) {
        HStack {
          if mic.listening { Image(systemName:"mic.fill").foregroundStyle(.red) }
          else { ProgressView().controlSize(.small) }
          Text(mic.status).bold()
          Spacer()
          if mic.listening { Text("\(mic.secondsLeft)s").monospacedDigit() }
        }
        if mic.listening {
          ProgressView(value:Double(mic.level),total:1).accessibilityLabel("Microphone level")
          if mic.audioOnly { Text("Pronunciation only. Spanish transcription is unavailable.").font(.caption) }
          Text(mic.partial.isEmpty ? "Speak now, then pause or press Finish." : mic.partial)
        }
      }.padding(12).background(.teal.opacity(0.1),in:RoundedRectangle(cornerRadius:12))
      HStack {
        if mic.listening { Button("Finish") { mic.finish() }.buttonStyle(.borderedProminent) }
        Button("Cancel") { mic.cancel() }
      }
    } else {
      if unanswered {
        HStack {
          if hints < words.count {
            Button(hints == 0 ? "First word" : "Next word") {
              assisted = true
              hints += 1
            }
            if words.count > hints + 1 {
              Button("Show Spanish") {
                assisted = true
                hints = words.count
              }
            }
          }
          Button {
            assisted = true
            coach.listen(card.spanish)
          } label: {
            Label("Listen", systemImage: "speaker.wave.2")
          }
        }.buttonStyle(.bordered)
      } else {
        VStack(alignment: .leading, spacing: 6) {
          if untranscribed {
            Text("Pronunciation only").font(.headline)
            Text("No transcript. Comparing your recording to the saved phrase. Word accuracy is unverified.").font(.caption)
          } else {
          Label(
            matched ? "Saved phrase matched" : "Different wording",
            systemImage: matched ? "checkmark.circle.fill" : "text.bubble"
          ).font(.headline)
          Text("Heard: \(heard)")
          }
          Text("Saved: \(card.spanish)").bold()
          if !matched && !untranscribed {
            Text("Other translations may also be valid. The sound score uses the words heard.")
              .font(.caption)
          }
          Button("Hear example") { coach.listen(card.spanish) }.disabled(coach.scoring)
        }
      }
      if coach.scoring { ProgressView("Comparing pronunciation…") }
      if let result = coach.comparison {
        HStack {
          Text("Mexican Spanish pronunciation").font(.headline)
          Spacer()
          Text("\(result.score)/10").font(.title2.bold()).monospacedDigit()
        }
        Text(result.advice)
      }
      if !coach.note.isEmpty { Text(coach.note).foregroundStyle(.secondary) }
      HStack {
        Button {
          record(card)
        } label: {
          Label(unanswered ? "Speak Spanish" : "Try again", systemImage: "mic.fill")
        }
        .buttonStyle(.borderedProminent)
        Spacer()
        Button(unanswered ? "Skip" : index + 1 == round.count ? "Results" : "Next") {
          next(card)
        }.buttonStyle(.bordered)
      }
      Text(
        "A 10 means a close sound and timing match to one Mexican Spanish system voice. This estimate can’t determine native fluency."
      ).font(.caption).foregroundStyle(.secondary)
    }
  }
}
