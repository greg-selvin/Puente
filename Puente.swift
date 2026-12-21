import AVFoundation
import Speech
import NaturalLanguage
import SwiftUI
import Translation

#if os(iOS)
  import UIKit
#endif
typealias LocalState<T> = SwiftUI.State<T>

struct Phrase: Identifiable, Codable {
  var id = UUID()
  var date = Date()
  var source: String
  var original: String
  var result = ""
  var target: String { source == "en" ? "es" : "en" }
  var direction: String { source == "en" ? "English → Spanish" : "Spanish → English" }
}

func detect(_ text: String) -> String {
  let recognizer = NLLanguageRecognizer()
  recognizer.languageConstraints = [.english, .spanish]
  recognizer.processString(text)
  return recognizer.dominantLanguage == .spanish ? "es" : "en"
}
@main struct Puente: App {
  var body: some Scene {
    #if os(iOS)
      WindowGroup { Translator() }
    #else
      Window("Puente", id: "main") { Translator() }
        .defaultSize(width: 540, height: 500)
    #endif
  }
}
struct Translator: View {
  @StateObject private var voice = VoiceInput()
  @Environment(\.scenePhase) private var phase
  @LocalState<UUID?> private var spokenID: UUID? = nil
  @AppStorage("history-v1") var data = Data()
  @LocalState<String> private var text = ""
  @LocalState<String> private var mode = "auto"
  @LocalState<String> private var query = ""
  @LocalState<Int> private var section = 0
  @LocalState<Bool> private var confirm = false
  @LocalState<Phrase?> private var job: Phrase? = nil
  @LocalState<Phrase?> private var answer: Phrase? = nil
  @LocalState<String> private var error = ""
  @LocalState<AVSpeechSynthesizer> private var speaker = AVSpeechSynthesizer()
  #if os(iOS)
    @LocalState<Bool> private var typing = false
  #else
    @FocusState private var typing: Bool
  #endif
  var saved: [Phrase] { (try? JSONDecoder().decode([Phrase].self, from: data)) ?? [] }
  func store(_ items: [Phrase]) {
    if let bytes = try? JSONEncoder().encode(items) { data = bytes }
  }
  var input: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
  var source: String { mode == "auto" ? detect(input) : mode }
  func copy(_ item: String) {
    #if os(iOS)
      UIPasteboard.general.string = item
    #else
      NSPasteboard.general.clearContents()
      NSPasteboard.general.setString(item, forType: .string)
    #endif
  }
  private func utterance(_ value: String, _ language: String) -> AVSpeechUtterance {
    let speech = AVSpeechUtterance(string: value)
    speech.voice = AVSpeechSynthesisVoice(language: language == "es" ? "es-MX" : "en-US")
    speech.rate = AVSpeechUtteranceDefaultSpeechRate * 0.88
    return speech
  }
  private func pronounce(_ value: String, _ language: String) {
    speaker.stopSpeaking(at: .immediate)
    speaker.speak(utterance(value,language))
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        #if os(macOS)
          Image(systemName: "translate").font(.title).foregroundStyle(.teal)
          Text("Puente").font(.title2.bold())
          Spacer()
        #endif
        Picker("Section", selection: $section) {
          Text("Translate").tag(0)
          Text("History").tag(1)
          Text("Practice").tag(2)
        }.labelsHidden().pickerStyle(.segmented)
          #if os(macOS)
            .frame(width: 284)
          #endif
      }
      if section == 2 {
        Practice(history: saved, translate: { section = 0 })
      } else if section == 1 {
        archive
      } else {
        #if os(iOS)
          ScrollView {
            editor.padding(.vertical, 4)
          }.scrollDismissesKeyboard(.interactively)
        #else
          editor
        #endif
      }
    }
    #if os(macOS)
      .padding(20).frame(minWidth: 460, minHeight: 400)
    #else
      .padding(.horizontal, 16).padding(.top, 8)
      .frame(maxWidth: 760)
      .frame(maxWidth: .infinity)
      .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
    #endif
    .tint(.teal)
    .onChange(of: section) { if section != 0 { typing = false; endVoice() } }
    .onChange(of: phase) { if phase == .background { endVoice() } }
    .onDisappear { endVoice() }
    .onOpenURL { url in
      section = url.host == "history" ? 1 : 0
      query = ""
      typing = section == 0
      #if os(macOS)
        NSApp.activate(ignoringOtherApps: true)
      #endif
    }
    .background {
      if let request = job {
        ProgressView().controlSize(.small).opacity(0)
          .translationTask(
            source: Locale.Language(identifier: request.source),
            target: Locale.Language(identifier: request.target)
          ) { session in
            do {
              let response = try await session.translate(request.original)
              guard job?.id == request.id else { return }
              var item = request
              item.result = response.targetText
              answer = item
              store([item] + saved)
              if spokenID == item.id {
                speaker.speak(utterance(item.result,item.target))
                spokenID = nil
              }
            } catch {
              guard job?.id == request.id else { return }
              self.error = error.localizedDescription
            }
            job = nil
          }.id(request.id)
      }
    }
  }
  private func submit() {
    guard !voice.active, job == nil, !input.isEmpty else { return }
    endVoice()
    answer = nil
    error = ""
    #if os(iOS)
      typing = false
    #endif
    job = Phrase(source: source, original: input)
  }
  @ViewBuilder var inputField: some View {
    #if os(iOS)
      MobileEditor(text: $text, focused: $typing, submit: submit)
        .frame(height: 155)
    #else
      TextEditor(text: $text).font(.title3).focused($typing)
        .background(ReturnHandler(active: typing, submit: submit))
        .onChange(of: job?.id) { if job == nil { typing = true } }
    #endif
  }
  var prompt: String {
    #if os(iOS)
      "Type, paste or dictate a phrase…"
    #else
      "Type or paste a phrase…\nReturn to translate · Shift-Return for a new line"
    #endif
  }
  private func endVoice() {
    voice.cancel()
    speaker.stopSpeaking(at: .immediate)
    spokenID = nil
  }
  private func listen(_ language: String) {
    endVoice()
    typing = false
    answer = nil
    error = ""
    voice.begin(language) { value in
      text = value
      mode = language
      let phrase = Phrase(source:language, original:value)
      spokenID = phrase.id
      pronounce(value, language)
      job = phrase
    } failure: { message in
      error = message
    }
  }
  @ViewBuilder var voiceBar: some View {
    HStack(spacing:12) {
      if voice.active {
        if voice.listening {
          Button { voice.finish() } label: { Label("Finish",systemImage:"stop.circle.fill") }.tint(.red)
        } else { ProgressView().controlSize(.small) }
        Text(voice.status).font(.callout).lineLimit(2)
        Spacer()
        Button("Cancel") { voice.cancel() }
      } else {
        Button { listen("en") } label: { Label("English",systemImage:"mic.fill") }
          .accessibilityLabel("Speak English")
        Button { listen("es") } label: { Label("Español",systemImage:"mic.fill") }
          .accessibilityLabel("Speak Spanish")
        Spacer()
        Button { pronounce(input,source) } label: { Image(systemName:"speaker.wave.2") }
          .disabled(input.isEmpty).accessibilityLabel("Hear original").help("Hear original")
      }
    }.buttonStyle(.bordered).disabled(job != nil)
  }
  var editor: some View {
    VStack(alignment: .leading, spacing: 12) {
      Picker("From", selection: $mode) {
        Text("Auto").tag("auto")
        Text("English").tag("en")
        Text("Spanish").tag("es")
      }.pickerStyle(.segmented).disabled(job != nil || voice.active)
      voiceBar
      if voice.active {
        Text(voice.partial.isEmpty ? voice.status : voice.partial)
          .font(.title3).frame(maxWidth:.infinity,minHeight:90,alignment:.leading)
          .padding(12).background(.teal.opacity(0.08),in:RoundedRectangle(cornerRadius:12))
      } else {
      inputField
        .scrollContentBackground(.hidden).padding(10)
        .background(.background, in: RoundedRectangle(cornerRadius: 12))
        .overlay(alignment: .topLeading) {
          if text.isEmpty {
            Text(prompt).font(.title3).foregroundStyle(.secondary).padding(14).allowsHitTesting(
              false)
          }
        }.disabled(job != nil)
        #if os(macOS)
          .onAppear { if job == nil { typing = true } }
        #endif
      }
      HStack {
        if job != nil {
          ProgressView().controlSize(.small)
          Button("Cancel") { job = nil; endVoice() }
        } else {
          Button("Clear") {
            endVoice()
            text = ""
            answer = nil
            error = ""
            typing = true
          }
          Spacer()
          Button(
            input.isEmpty && mode == "auto"
              ? "Translate" : source == "en" ? "Translate to Spanish" : "Translate to English"
          ) {
            submit()
          }.keyboardShortcut(.return, modifiers: .command).buttonStyle(.borderedProminent).disabled(
            input.isEmpty)
        }
      }.disabled(voice.active)
      VStack(alignment: .leading, spacing: 8) {
        HStack {
          #if os(macOS)
            Text(answer?.direction ?? "Translation").font(.headline).foregroundStyle(.secondary)
          #else
            Text(answer?.target == "es" ? "Spanish" : answer == nil ? "Translation" : "English")
              .font(.headline).foregroundStyle(.secondary)
          #endif
          Spacer()
          if let item = answer {
            Button {
              pronounce(item.result,item.target)
            } label: {
              Image(systemName: "speaker.wave.2")
            }.accessibilityLabel("Hear translation")
            Button("Reverse") {
              text = item.result
              mode = item.target
              answer = nil
            }
            Button("Copy") { copy(item.result) }
          }
        }
        #if os(iOS)
          output.frame(minHeight: 105, alignment: .topLeading)
        #else
          ScrollView { output }
        #endif
      }.padding(14).background(.teal.opacity(0.09), in: RoundedRectangle(cornerRadius: 12))
    }.onChange(of: text) {
      if job != nil { return }
      answer = nil
      error = ""
    }
    .onChange(of: mode) {
      if job != nil { return }
      answer = nil
      error = ""
    }
  }
  var output: some View {
    Text(error.isEmpty ? answer?.result ?? "" : error)
      .font(.title3).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
  }
  var archive: some View {
    let rows = saved.filter {
      query.isEmpty || ($0.original + " " + $0.result).localizedStandardContains(query)
    }
    return VStack {
      HStack {
        TextField("Search either language", text: $query).textFieldStyle(.roundedBorder)
        Button("Clear all") { confirm = true }.disabled(saved.isEmpty)
      }
      List(rows) { item in
        VStack(alignment: .leading, spacing: 6) {
          HStack {
            Text(item.direction)
            Spacer()
            Text(item.date, style: .date)
          }.font(.caption).foregroundStyle(.secondary)
          Text(item.original).textSelection(.enabled)
          Text(item.result).font(.headline).textSelection(.enabled)
          HStack {
            Button("Reuse") {
              mode = item.source
              text = item.original
              section = 0
            }
            Button("Copy") { copy(item.result) }
            Spacer()
            Button(role: .destructive) {
              store(saved.filter { $0.id != item.id })
            } label: {
              Image(systemName: "trash")
            }.help("Delete translation")
          }.buttonStyle(.borderless)
        }.padding(.vertical, 6)
      }.overlay {
        if rows.isEmpty {
          Text(query.isEmpty ? "Your translations will appear here." : "No matches")
            .foregroundStyle(.secondary)
        }
      }
    }.alert("Delete all saved translations?", isPresented: $confirm) {
      Button("Delete all", role: .destructive) {
        store([])
        answer = nil
      }
      Button("Cancel", role: .cancel) {}
    }
  }
}

#if os(macOS)
  // Intercept Return before the macOS text system converts it to a newline.
  struct ReturnHandler: NSViewRepresentable {
    let active: Bool
    let submit: () -> Void
    final class KeyView: NSView {
      var monitor: Any?
      var handler: (() -> Void)?
      override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        stop()
        guard window != nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
          guard let self, let handler = self.handler,
            let window = self.window, event.window === window,
            event.keyCode == 36 || event.keyCode == 76,
            let editor = window.firstResponder as? NSTextView,
            editor.isEditable, !editor.hasMarkedText()
          else { return event }
          let flags = event.modifierFlags.intersection([.shift, .command, .option, .control])
          if flags == .shift {
            editor.insertNewlineIgnoringFieldEditor(nil)
            return nil
          }
          guard flags.isEmpty || flags == .command else { return event }
          if !event.isARepeat { handler() }
          return nil
        }
      }
      func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
      }
    }
    func makeNSView(context: Context) -> KeyView { KeyView() }
    func updateNSView(_ view: KeyView, context: Context) { view.handler = active ? submit : nil }
    static func dismantleNSView(_ view: KeyView, coordinator: ()) {
      view.stop()
      view.handler = nil
    }
  }

#else
  struct MobileEditor: UIViewRepresentable {
    @Binding var text: String
    var focused: Binding<Bool>
    var submit: () -> Void

    final class Editor: UITextView {
      var needsFocus = false
      override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil && needsFocus { becomeFirstResponder() }
      }
      var newline = false
      override var keyCommands: [UIKeyCommand]? {
        let key = UIKeyCommand(input: "\r", modifierFlags: .shift, action: #selector(lineBreak))
        key.wantsPriorityOverSystemBehavior = true
        return [key]
      }
      @objc func lineBreak() {
        newline = true
        defer { newline = false }
        insertText("\n")
      }
    }

    final class Coordinator: NSObject, UITextViewDelegate {
      var parent: MobileEditor
      init(_ parent: MobileEditor) { self.parent = parent }
      func textViewDidBeginEditing(_ view: UITextView) { parent.focused.wrappedValue = true }
      func textViewDidEndEditing(_ view: UITextView) { parent.focused.wrappedValue = false }
      func textViewDidChange(_ view: UITextView) { parent.text = view.text }
      func textView(
        _ view: UITextView, shouldChangeTextIn range: NSRange, replacementText value: String
      ) -> Bool {
        if value == "\n", view.markedTextRange == nil, (view as? Editor)?.newline != true {
          parent.submit()
          return false
        }
        return true
      }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> Editor {
      let view = Editor()
      view.backgroundColor = .clear
      view.font = .preferredFont(forTextStyle: .title3)
      view.adjustsFontForContentSizeCategory = true
      view.accessibilityLabel = "Phrase to translate"
      view.returnKeyType = .go
      view.delegate = context.coordinator
      let bar = UIToolbar()
      bar.sizeToFit()
      bar.items = [
        UIBarButtonItem(
          title: "New line", style: .plain, target: view, action: #selector(Editor.lineBreak)),
        UIBarButtonItem(systemItem: .flexibleSpace),
        UIBarButtonItem(
          title: "Done", style: .done, target: view,
          action: #selector(UIResponder.resignFirstResponder)),
      ]
      view.inputAccessoryView = bar
      return view
    }
    func updateUIView(_ view: Editor, context: Context) {
      context.coordinator.parent = self
      if view.text != text && view.markedTextRange == nil { view.text = text }
      view.needsFocus = focused.wrappedValue
      view.isEditable = context.environment.isEnabled
      if !focused.wrappedValue && view.isFirstResponder { view.resignFirstResponder() }
      if focused.wrappedValue && !view.isFirstResponder && view.window != nil {
        view.becomeFirstResponder()
      }
    }
  }
#endif

// Keep real-time audio callbacks outside the view's main actor.
private func feedAudio(_ request: SFSpeechAudioBufferRecognitionRequest?, _ capture: SampleBox?) -> AVAudioNodeTapBlock {
  { buffer, _ in capture?.append(buffer); request?.append(buffer) }
}

@MainActor final class VoiceInput: ObservableObject {
  @Published private(set) var status = ""
  @Published private(set) var partial = ""
  @Published private(set) var listening = false
  var active: Bool { token != nil }
  @Published private var token: UUID?
  @Published private(set) var level: Float = 0
  @Published private(set) var secondsLeft = 15
  @Published private(set) var audioOnly = false
  private var monitor: Task<Void,Never>?
  private var permissionTimeout: Task<Void,Never>?
  private var engine: AVAudioEngine?
  private var capture: SampleBox?
  private var recognizer: SFSpeechRecognizer?
  private var request: SFSpeechAudioBufferRecognitionRequest?
  private var recognition: SFSpeechRecognitionTask?
  private var deadline: Task<Void,Never>?
  private var pause: Task<Void,Never>?
  private var complete: ((String)->Void)?
  private var fail: ((String)->Void)?
  #if os(iOS)
  private var sessionActive = false
  #endif

  func begin(_ language: String, capture: SampleBox? = nil, success: @escaping (String)->Void, failure: @escaping (String)->Void) {
    cancel()
    let id = UUID()
    token = id
    self.capture = capture
    complete = success
    fail = failure
    status = "Checking microphone access…"
    permissionTimeout = Task { [weak self] in
      try? await Task.sleep(for: .seconds(35))
      guard !Task.isCancelled, self?.token == id else { return }
      self?.reject("Permission check timed out. Check Microphone and Speech Recognition under Privacy & Security, then try again.")
    }
    Task { [weak self] in
      guard let self else { return }
      let allowed = await AVCaptureDevice.requestAccess(for:.audio)
      guard token == id else { return }
      guard allowed else { reject("Allow microphone access for Puente in Settings › Privacy & Security › Microphone."); return }
      status = "Checking speech recognition…"
      let auth = await withCheckedContinuation { continuation in
        SFSpeechRecognizer.requestAuthorization { continuation.resume(returning:$0) }
      }
      guard token == id else { return }
      permissionTimeout?.cancel()
      guard auth == .authorized || self.capture != nil else { reject("Allow Puente in Settings › Privacy & Security › Speech Recognition."); return }
      start(language,id,authorized:auth == .authorized)
    }
  }

  private func start(_ language:String,_ id:UUID,authorized:Bool) {
    let locales = language == "es" ? ["es-MX","es-ES","es-US"] : ["en-US","en-GB"]
    let recognizer = authorized ? locales.compactMap({ SFSpeechRecognizer(locale:Locale(identifier:$0)) })
      .first(where: { $0.supportsOnDeviceRecognition && $0.isAvailable }) : nil
    if recognizer == nil && capture == nil {
      reject("On-device recognition is unavailable. Enable Dictation for this language in Keyboard settings or type the word instead.")
      return
    }
    audioOnly = recognizer == nil
    self.recognizer = recognizer
    do {
      #if os(iOS)
      let session = AVAudioSession.sharedInstance()
      try session.setCategory(.playAndRecord,mode:.default,options:[.defaultToSpeaker])
      sessionActive = true
      try session.setActive(true)
      #endif
      let engine = AVAudioEngine()
      let input = engine.inputNode
      let format = input.outputFormat(forBus:0)
      guard format.sampleRate > 0 && format.channelCount > 0 else {
        reject("No microphone is available. Check your audio input and try again."); return
      }
      let request = SFSpeechAudioBufferRecognitionRequest()
      request.requiresOnDeviceRecognition = true
      request.shouldReportPartialResults = true
      request.taskHint = .dictation
      self.request = recognizer == nil ? nil : request
      input.installTap(onBus:0,bufferSize:1024,format:format,block:feedAudio(self.request,capture))
      self.engine = engine
      recognition = recognizer?.recognitionTask(with:request) { [weak self] result, error in
        let words = result?.bestTranscription.formattedString.trimmingCharacters(in:.whitespacesAndNewlines) ?? ""
        let final = result?.isFinal == true
        let problem = error?.localizedDescription
        Task { @MainActor in
          self?.receive(words,final:final,problem:problem,id:id)
        }
      }
      engine.prepare()
      try engine.start()
      listening = true
      status = language == "es" ? "Listening in Spanish…" : "Listening in English…"
      if let capture { watch(capture,id:id) }
      deadline = Task { [weak self] in
        try? await Task.sleep(for:.seconds(15))
        guard !Task.isCancelled, self?.token == id else { return }
        self?.finish()
      }
    } catch { reject("Could not start the microphone. " + error.localizedDescription) }
  }

  private func watch(_ box: SampleBox, id: UUID) {
    monitor = Task { [weak self] in
      var lastCount = 0, stalled = 0, loud = 0, quiet = 0
      for tick in 1...150 {
        try? await Task.sleep(for:.milliseconds(100))
        guard !Task.isCancelled, let self, self.token == id, self.listening else { return }
        let sample = box.meter()
        stalled = sample.samples == lastCount ? stalled + 1 : 0
        lastCount = sample.samples
        self.secondsLeft = 15 - tick/10
        self.level = min(1, sqrt(sample.level * 12))
        if stalled >= 25 {
          self.reject("No audio is reaching Puente. Choose a working microphone in Sound settings and try again.")
          return
        }
        if sample.level > 0.008 { loud += 1; quiet = 0 } else { quiet += 1 }
        if loud >= 2 && quiet >= 15 && self.partial.isEmpty { self.finish(); return }
      }
    }
  }

  private func receive(_ words:String, final:Bool, problem:String?, id:UUID) {
    guard token == id else { return }
    if !words.isEmpty {
      partial = words
      if listening {
        pause?.cancel()
        pause = Task { [weak self] in
          try? await Task.sleep(for:.milliseconds(1300))
          guard !Task.isCancelled, self?.token == id else { return }
          self?.finish()
        }
      }
    }
    if final || problem != nil {
      if capture != nil && partial.isEmpty && listening {
        // A failing recognizer must not tear down a working audio tap.
        audioOnly = true
        return
      }
      deliver(problem)
    }
  }

  func finish() {
    guard let id = token, listening else { return }
    stopCapture()
    status = "Finishing…"
    if audioOnly { deliver(nil); return }
    deadline?.cancel()
    deadline = Task { [weak self] in
      try? await Task.sleep(for:.seconds(2))
      guard !Task.isCancelled, self?.token == id else { return }
      self?.deliver(nil)
    }
  }

  private func deliver(_ problem:String?) {
    if partial.isEmpty {
      guard let clip = capture?.clip() else { reject(problem ?? "I didn’t hear a word. Try again."); return }
      guard clip.rate > 0, clip.samples.count > Int(clip.rate * 0.15),
            clip.samples.contains(where: { abs($0) > 0.002 }) else {
        reject("I didn’t hear speech. Check your microphone input and try again."); return
      }
    }
    let words = partial
    let action = complete
    cancel()
    action?(words)
  }

  private func reject(_ message:String) {
    let action = fail
    cancel()
    action?(message)
  }

  private func stopCapture() {
    monitor?.cancel()
    pause?.cancel()
    listening = false
    if let engine {
      engine.stop()
      engine.inputNode.removeTap(onBus:0)
      self.engine = nil
    }
    request?.endAudio()
    request = nil
    #if os(iOS)
    if sessionActive {
      let session = AVAudioSession.sharedInstance()
      try? session.setActive(false,options:.notifyOthersOnDeactivation)
      try? session.setCategory(.playback,mode:.spokenAudio)
      sessionActive = false
    }
    #endif
  }

  func cancel() {
    token = nil
    permissionTimeout?.cancel()
    level = 0
    secondsLeft = 15
    audioOnly = false
    deadline?.cancel()
    stopCapture()
    recognition?.cancel()
    recognition = nil
    recognizer = nil
    capture = nil
    partial = ""
    status = ""
    complete = nil
    fail = nil
  }
}
