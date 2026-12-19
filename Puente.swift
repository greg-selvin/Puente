import SwiftUI
import Translation
import NaturalLanguage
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

func detect(_ text:String) -> String {
    let recognizer = NLLanguageRecognizer()
    recognizer.languageConstraints = [.english,.spanish]
    recognizer.processString(text)
    return recognizer.dominantLanguage == .spanish ? "es" : "en"
}
@main struct Puente: App {
    var body: some Scene {
        Window("Puente", id:"main") { Translator() }
            .defaultSize(width:500,height:460)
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
    @FocusState private var typing: Bool
    var saved: [Phrase] { (try? JSONDecoder().decode([Phrase].self,from:data)) ?? [] }
    func store(_ items:[Phrase]) {
        if let bytes = try? JSONEncoder().encode(items) { data = bytes }
    }
    var input:String { text.trimmingCharacters(in:.whitespacesAndNewlines) }
    var source:String { mode == "auto" ? detect(input) : mode }
    func copy(_ item:String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(item, forType:.string)
    }
    var body: some View {
        VStack(alignment:.leading,spacing:16) {
            HStack {
                Image(systemName:"translate").font(.title).foregroundStyle(.teal)
                Text("Puente").font(.title2.bold())
                Spacer()
                Picker("",selection:$history) {
                    Text("Translate").tag(false)
                    Text("History").tag(true)
                }.labelsHidden().pickerStyle(.segmented).frame(width:194)
            }
            if history { archive } else { editor }
        }.padding(20).frame(minWidth:430,minHeight:390).tint(.teal)
        .onOpenURL { url in
            history = url.host == "history"
            query = ""
            typing = !history
            NSApp.activate(ignoringOtherApps:true)
        }
        .background {
            if let request = job {
                ProgressView().controlSize(.small).opacity(0)
                    .translationTask(source:Locale.Language(identifier:request.source),target:Locale.Language(identifier:request.target)) { session in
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
        job = Phrase(source:source,original:input)
    }
    var editor: some View {
        VStack(alignment:.leading,spacing:12) {
            Picker("From",selection:$mode) {
                Text("Auto").tag("auto")
                Text("English").tag("en")
                Text("Spanish").tag("es")
            }.pickerStyle(.segmented).disabled(job != nil)
            TextEditor(text:$text).font(.title3).focused($typing)
                .background(ReturnHandler(active: typing, submit: submit))
                .onChange(of: job?.id) { if job == nil { typing = true } }
                .scrollContentBackground(.hidden).padding(10)
                .background(.background,in:RoundedRectangle(cornerRadius:12))
                .overlay(alignment:.topLeading) {
                    if text.isEmpty { Text("Type or paste a phrase…\nReturn to translate · Shift-Return for a new line").font(.title3).foregroundStyle(.secondary).padding(14).allowsHitTesting(false) }
                }.disabled(job != nil).onAppear { typing = true }
            HStack {
                if job != nil {
                    ProgressView().controlSize(.small)
                    Button("Cancel") { job = nil }
                } else {
                    Button("Clear") { text = ""; answer = nil; error = ""; typing = true }
                    Spacer()
                    Button(input.isEmpty && mode == "auto" ? "Translate" : source == "en" ? "Translate to Spanish" : "Translate to English") {
                        submit()
                    }.keyboardShortcut(.return,modifiers:.command).buttonStyle(.borderedProminent).disabled(input.isEmpty)
                }
            }
            VStack(alignment:.leading,spacing:8) {
                HStack {
                    Text(answer?.direction ?? "Translation").font(.headline).foregroundStyle(.secondary)
                    Spacer()
                    if let item = answer {
                        Button("Reverse") { text = item.result; mode = item.target; answer = nil }
                        Button("Copy") { copy(item.result) }
                    }
                }
                ScrollView {
                    Text(error.isEmpty ? answer?.result ?? "" : error).font(.title3).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)
                }
            }.padding(14).background(.teal.opacity(0.09),in:RoundedRectangle(cornerRadius:12))
        }.onChange(of:text) { answer = nil; error = "" }
        .onChange(of:mode) { answer = nil; error = "" }
    }
    var archive: some View {
        let rows = saved.filter { query.isEmpty || ($0.original+" "+$0.result).localizedStandardContains(query) }
        return VStack {
            HStack {
                TextField("Search either language",text:$query)
                Button("Clear all") { confirm = true }.disabled(saved.isEmpty)
            }
            List(rows) { item in
                VStack(alignment:.leading,spacing:6) {
                    HStack {
                        Text(item.direction)
                        Spacer()
                        Text(item.date,style:.date)
                    }.font(.caption).foregroundStyle(.secondary)
                    Text(item.original).textSelection(.enabled)
                    Text(item.result).font(.headline).textSelection(.enabled)
                    HStack {
                        Button("Reuse") { mode = item.source; text = item.original; history = false }
                        Button("Copy") { copy(item.result) }
                        Spacer()
                        Button(role:.destructive) { store(saved.filter { $0.id != item.id }) } label: { Image(systemName:"trash") }.help("Delete translation")
                    }.buttonStyle(.borderless)
                }.padding(.vertical,6)
            }.overlay { if rows.isEmpty { Text(query.isEmpty ? "Your translations will appear here." : "No matches").foregroundStyle(.secondary) } }
        }.alert("Delete all saved translations?",isPresented:$confirm) {
            Button("Delete all",role:.destructive) { store([]); answer = nil }
            Button("Cancel",role:.cancel) {}
        }
    }
}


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
                      editor.isEditable, !editor.hasMarkedText() else { return event }
                let flags = event.modifierFlags.intersection([.shift,.command,.option,.control])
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
    static func dismantleNSView(_ view: KeyView, coordinator: ()) { view.stop(); view.handler = nil }
}
