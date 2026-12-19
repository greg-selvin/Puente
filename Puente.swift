import AVFoundation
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
  @AppStorage("history-v1") var data = Data()
  @LocalState<String> private var text = ""
  @LocalState<String> private var mode = "auto"
  @LocalState<String> private var query = ""
  @LocalState<Bool> private var history = false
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
  private func pronounce(_ phrase: Phrase) {
    speaker.stopSpeaking(at: .immediate)
    let speech = AVSpeechUtterance(string: phrase.result)
    speech.voice = AVSpeechSynthesisVoice(language: phrase.target == "es" ? "es-MX" : "en-US")
    speaker.speak(speech)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        #if os(macOS)
          Image(systemName: "translate").font(.title).foregroundStyle(.teal)
          Text("Puente").font(.title2.bold())
          Spacer()
        #endif
        Picker("Section", selection: $history) {
          Text("Translate").tag(false)
          Text("History").tag(true)
        }.labelsHidden().pickerStyle(.segmented)
          #if os(macOS)
            .frame(width: 194)
          #endif
      }
      if history {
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
    .onChange(of: history) { if history { typing = false } }
    .onOpenURL { url in
      history = url.host == "history"
      query = ""
      typing = !history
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
    guard job == nil, !input.isEmpty else { return }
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
  var editor: some View {
    VStack(alignment: .leading, spacing: 12) {
      Picker("From", selection: $mode) {
        Text("Auto").tag("auto")
        Text("English").tag("en")
        Text("Spanish").tag("es")
      }.pickerStyle(.segmented).disabled(job != nil)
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
          .onAppear { typing = true }
        #endif
      HStack {
        if job != nil {
          ProgressView().controlSize(.small)
          Button("Cancel") { job = nil }
        } else {
          Button("Clear") {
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
      }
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
              pronounce(item)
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
      answer = nil
      error = ""
    }
    .onChange(of: mode) {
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
              history = false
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
