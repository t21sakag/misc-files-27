import SwiftUI
import WebKit

@MainActor final class RichFieldCommands: ObservableObject {
    weak var webView: WKWebView?
    func perform(_ command: String, value: String? = nil) {
        guard let data = try? JSONSerialization.data(withJSONObject: [command, value ?? ""]), let args = String(data: data, encoding: .utf8) else { return }
        webView?.evaluateJavaScript("(()=>{const [command,value]=\(args);const field=document.getElementById('field');field.focus();document.execCommand(command,false,value);window.reportField();})();", completionHandler: nil)
    }
}
extension RichFieldCommands {
    /// Wraps the selected content, keeping its formatting.
    func insert(_ wrapper: FieldWrapper) {
        guard let data = try? JSONSerialization.data(withJSONObject: [wrapper.prefix, wrapper.suffix]), let args = String(data: data, encoding: .utf8) else { return }
        webView?.evaluateJavaScript("(()=>{const [prefix,suffix]=\(args);const field=document.getElementById('field');field.focus();const selection=getSelection();const holder=document.createElement('div');if(selection.rangeCount&&field.contains(selection.anchorNode))holder.append(selection.getRangeAt(0).cloneContents());document.execCommand('insertHTML',false,prefix+holder.innerHTML+suffix);window.reportField();})();")
    }
}
/// Copies a pasted or dropped file into the collection and returns what shows it. No data: the file is too large.
typealias RichFieldMediaReceiver = (_ data: Data?, _ type: String, _ name: String) async -> String?
struct RichFieldEditor: View {
    @Binding var text: String
    let media: URL
    let label: String
    var fontName = "Arial"
    var fontSize = 20
    var rtl = false
    var capitalize = true
    var showToolbar = true
    var scrollToolbar = true
    var clozeType = false
    var highestCloze = 0
    var receiveMedia: RichFieldMediaReceiver?
    @StateObject private var commands = RichFieldCommands()
    @State private var linking = false
    @State private var link = ""
    @ViewBuilder private var toolbarButtons: some View {
        formatButton(AppText.localized("太字"), icon: "bold", command: "bold")
        formatButton(AppText.localized("斜体"), icon: "italic", command: "italic")
        formatButton(AppText.localized("下線"), icon: "underline", command: "underline")
        formatButton(AppText.localized("取り消し線"), icon: "strikethrough", command: "strikeThrough")
        formatButton(AppText.localized("下付き"), icon: "textformat.subscript", command: "subscript")
        formatButton(AppText.localized("上付き"), icon: "textformat.superscript", command: "superscript")
        formatButton(AppText.localized("箇条書き"), icon: "list.bullet", command: "insertUnorderedList")
        formatButton(AppText.localized("番号付きリスト"), icon: "list.number", command: "insertOrderedList")
        Button { linking = true } label: { Image(systemName: "link") }.accessibilityLabel(AppText.localized("リンクを挿入"))
        formatButton(AppText.localized("書式を解除"), icon: "textformat", command: "removeFormat")
        formatButton(AppText.localized("取り消す"), icon: "arrow.uturn.backward", command: "undo")
        formatButton(AppText.localized("やり直す"), icon: "arrow.uturn.forward", command: "redo")
    }
    var body: some View {
        VStack(spacing: 5) {
            if showToolbar {
                FieldFormatBar(scrolls: scrollToolbar, clozeType: clozeType, highestCloze: highestCloze, identifier: label + "-toolbar",
                               apply: commands.insert, leading: AnyView(Group { toolbarButtons }))
            }
            RichFieldWebView(text: $text, media: media, label: label, fontName: fontName, fontSize: fontSize, rtl: rtl, capitalize: capitalize, commands: commands, receiveMedia: receiveMedia)
                .frame(minHeight: 160).accessibilityIdentifier(label + "-web")
        }
        .alert(AppText.localized("リンクを挿入"), isPresented: $linking) {
            TextField("https://…", text: $link).textInputAutocapitalization(.never).autocorrectionDisabled()
            Button(AppText.localized("挿入")) { if let url = URL(string: link), ["http", "https", "mailto"].contains(url.scheme ?? "") { commands.perform("createLink", value: link) } }
            Button(AppText.localized("キャンセル"), role: .cancel) {}
        }
    }
    private func formatButton(_ label: String, icon: String, command: String) -> some View {
        Button { commands.perform(command) } label: { Image(systemName: icon).frame(minWidth: 28, minHeight: 32) }.accessibilityLabel(label)
    }
}
private final class ShortcutWebView: WKWebView {
    var shortcuts: [KeyboardAction] = []
    /// The page's text input is a view of its own inside the scroll view.
    private var converting: Bool { scrollView.subviews.contains { ($0 as? UITextInput)?.markedTextRange != nil } }
    override var keyCommands: [UIKeyCommand]? {
        (super.keyCommands ?? []) + (converting ? [] : shortcuts.map { $0.priorityCommand(#selector(performShortcut(_:))) })
    }
    @objc private func performShortcut(_ command: UIKeyCommand) { shortcuts.first { $0.matches(command) }?.run(from: "visual") }
    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        action == #selector(performShortcut(_:)) || super.canPerformAction(action, withSender: sender)
    }
    private var editing = false
    override func layoutSubviews() {
        super.layoutSubviews()
        if editing { KeyboardClick.turnOff(for: self, shortcuts: shortcuts) }
    }
    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if editing { KeyboardClick.pressed(presses, in: self, shortcuts: shortcuts) }
        super.pressesBegan(presses, with: event)
    }
    override func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        if newWindow == nil { cursorMoved(inside: false) }
    }
    /// The page tells when its text has the cursor. WebKit prepares its text input a moment later.
    func cursorMoved(inside: Bool) {
        editing = inside
        guard inside else { KeyboardClick.restore(after: self); return }
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard let self, editing else { return }
            KeyboardClick.turnOff(for: self, shortcuts: shortcuts)
        }
    }
}
private struct RichFieldWebView: UIViewRepresentable {
    @Binding var text: String
    let media: URL
    let label: String
    let fontName: String
    let fontSize: Int
    let rtl: Bool
    let capitalize: Bool
    let commands: RichFieldCommands
    let receiveMedia: RichFieldMediaReceiver?
    /// Without this the page would keep a reference to a pasted file which only exists until it closes.
    /// Text wins: copied table cells also offer a picture of themselves.
    private static let mediaScript = """
    (()=>{const receive=(event,data)=>{
      const files=[...(data?.files??[])].filter(file=>/^(image|audio|video)\\//.test(file.type));
      if(!files.length||data.getData('text/plain').trim())return;
      event.preventDefault();
      if(event.type==='drop'){const range=document.caretRangeFromPoint?.(event.clientX,event.clientY);if(range){const selection=getSelection();selection.removeAllRanges();selection.addRange(range);}}
      const send=(file,data)=>window.webkit.messageHandlers.fieldChanged.postMessage({type:file.type,name:file.name||'',...(data===null?{}:{data})});
      for(const file of files){
        if(file.size>\(FieldMedia.maximumBytes)){send(file,null);continue;}
        const reader=new FileReader();
        reader.onload=()=>send(file,reader.result.slice(reader.result.indexOf(',')+1));
        reader.readAsDataURL(file);
      }
    };
    document.addEventListener('paste',event=>receive(event,event.clipboardData));
    document.addEventListener('drop',event=>receive(event,event.dataTransfer));})();
    """
    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }
    func makeUIView(context: Context) -> ShortcutWebView {
        let configuration = WKWebViewConfiguration()
        configuration.setURLSchemeHandler(MediaHandler(root: media), forURLScheme: "ankimedia")
        configuration.userContentController.add(context.coordinator, name: "fieldChanged")
        configuration.userContentController.addUserScript(WKUserScript(source: "window.reportField=()=>window.webkit.messageHandlers.fieldChanged.postMessage(document.getElementById('field').innerHTML);document.addEventListener('input',window.reportField);for(const [name,inside] of [['focusin',true],['focusout',false]])document.addEventListener(name,()=>window.webkit.messageHandlers.fieldChanged.postMessage(inside));", injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        if receiveMedia != nil {
            configuration.userContentController.addUserScript(WKUserScript(source: Self.mediaScript, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        }
        context.coordinator.receiveMedia = receiveMedia
        context.coordinator.commands = commands
        let view = ShortcutWebView(frame: .zero, configuration: configuration)
        view.accessibilityIdentifier = label + "-web"
        view.navigationDelegate = context.coordinator
        view.isOpaque = false
        view.backgroundColor = .clear
        view.scrollView.backgroundColor = .clear
        view.scrollView.delegate = context.coordinator
        context.coordinator.followKeyboard()
        context.coordinator.value = text
        context.coordinator.label = label
        context.coordinator.fontName = fontName
        context.coordinator.fontSize = fontSize
        context.coordinator.rtl = rtl
        context.coordinator.capitalize = capitalize
        commands.webView = view
        // Note HTML is data: CSP prevents its script/event handlers from running.
        view.loadHTMLString("""
        <!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1"><meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src ankimedia: data: https:; media-src ankimedia: data:; style-src 'unsafe-inline'"><style>:root{color-scheme:light dark}body{margin:8px;font:20px -apple-system;overflow-wrap:anywhere}#field{min-height:140px;outline:none;line-height:1.5}img{max-width:100%;height:auto}</style></head><body><div id="field" contenteditable="true" role="textbox" aria-multiline="true"></div></body></html>
        """, baseURL: URL(string: "ankimedia://collection/"))
        return view
    }
    func updateUIView(_ view: ShortcutWebView, context: Context) {
        view.shortcuts = context.environment.fieldShortcuts
        view.accessibilityIdentifier = label + "-web"
        context.coordinator.text = $text
        context.coordinator.receiveMedia = receiveMedia
        let needsUpdate = text != context.coordinator.value || label != context.coordinator.label || fontName != context.coordinator.fontName || fontSize != context.coordinator.fontSize || rtl != context.coordinator.rtl || capitalize != context.coordinator.capitalize
        context.coordinator.value = text
        context.coordinator.label = label
        context.coordinator.fontName = fontName
        context.coordinator.fontSize = fontSize
        context.coordinator.rtl = rtl
        context.coordinator.capitalize = capitalize
        if needsUpdate { context.coordinator.apply(view) }
    }
    static func dismantleUIView(_ view: ShortcutWebView, coordinator: Coordinator) {
        view.configuration.userContentController.removeScriptMessageHandler(forName: "fieldChanged")
        view.stopLoading()
    }
    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate, UIScrollViewDelegate {
        var text: Binding<String>
        var value = ""
        var label = ""
        var fontName = "Arial"
        var fontSize = 20
        var rtl = false
        var capitalize = true
        var receiveMedia: RichFieldMediaReceiver?
        weak var commands: RichFieldCommands?
        private var lastReceived: Task<Void, Never>?
        init(text: Binding<String>) { self.text = text }
        private func receive(_ file: [String: String]) {
            guard let receiveMedia else { return }
            // Several files keep their order.
            lastReceived = Task { @MainActor [weak self, previous = lastReceived] in
                await previous?.value
                guard let content = await receiveMedia(file["data"].flatMap { Data(base64Encoded: $0) }, file["type"] ?? "", file["name"] ?? "") else { return }
                self?.commands?.perform("insertHTML", value: content)
            }
        }
        func apply(_ view: WKWebView) {
            guard let data = try? JSONSerialization.data(withJSONObject: [value, label, fontName, fontSize, rtl, capitalize]), let args = String(data: data, encoding: .utf8) else { return }
            view.evaluateJavaScript("(()=>{const [html,label,font,size,rtl,capitalize]=\(args);const field=document.getElementById('field');if(field.innerHTML!==html)field.innerHTML=html;field.setAttribute('aria-label',label);field.setAttribute('autocapitalize',capitalize?'sentences':'off');field.style.fontFamily=font;field.style.fontSize=size+'px';field.dir=rtl?'rtl':'ltr';})();", completionHandler: nil)
        }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { apply(webView) }
        /// The keyboard's last place on the screen.
        private var keyboard = CGRect.zero
        func followKeyboard() {
            NotificationCenter.default.addObserver(self, selector: #selector(keyboardMoved(_:)), name: UIResponder.keyboardDidChangeFrameNotification, object: nil)
        }
        @objc private func keyboardMoved(_ notification: Notification) {
            keyboard = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect ?? .zero
            // The sheet moves together with the keyboard.
            Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(300))
                if let scroll = self?.commands?.webView?.scrollView { self?.keepTextInView(scroll) }
            }
        }
        func scrollViewDidScroll(_ scrollView: UIScrollView) { keepTextInView(scrollView) }
        /// WebKit makes room for a keyboard which is about to cover the page. When the sheet moves up instead,
        /// the page stayed scrolled and hid the text which had been typed (51867405280).
        private func keepTextInView(_ scroll: UIScrollView) {
            guard !scroll.isTracking, !scroll.isDecelerating, let page = scroll.superview, let screen = page.window?.screen else { return }
            let covered = keyboard.isEmpty ? 0 : max(0, page.bounds.maxY - page.convert(keyboard, from: screen.coordinateSpace).minY)
            let end = max(0, scroll.contentSize.height - scroll.bounds.height + min(covered, page.bounds.height))
            guard scroll.contentOffset.y > end + 1 else { return }
            #if DEBUG
            KeyCommandTrace.pageReturned(from: scroll.contentOffset.y, to: end)
            #endif
            scroll.contentOffset.y = end
        }
        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.frameInfo.isMainFrame else { return }
            if let file = message.body as? [String: String] { receive(file); return }
            guard let html = message.body as? String else {
                if let inside = message.body as? Bool { (message.webView as? ShortcutWebView)?.cursorMoved(inside: inside) }
                return
            }
            value = html
            text.wrappedValue = html
        }
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            decisionHandler(action.navigationType == .other && ["about", "ankimedia"].contains(action.request.url?.scheme ?? "") ? .allow : .cancel)
        }
    }
}
