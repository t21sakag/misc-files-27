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
            RichFieldWebView(text: $text, media: media, label: label, fontName: fontName, fontSize: fontSize, rtl: rtl, capitalize: capitalize, commands: commands)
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
private struct RichFieldWebView: UIViewRepresentable {
    @Binding var text: String
    let media: URL
    let label: String
    let fontName: String
    let fontSize: Int
    let rtl: Bool
    let capitalize: Bool
    let commands: RichFieldCommands
    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }
    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.setURLSchemeHandler(MediaHandler(root: media), forURLScheme: "ankimedia")
        configuration.userContentController.add(context.coordinator, name: "fieldChanged")
        configuration.userContentController.addUserScript(WKUserScript(source: "window.reportField=()=>window.webkit.messageHandlers.fieldChanged.postMessage(document.getElementById('field').innerHTML);document.addEventListener('input',window.reportField);", injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.accessibilityIdentifier = label + "-web"
        view.navigationDelegate = context.coordinator
        view.isOpaque = false
        view.backgroundColor = .clear
        view.scrollView.backgroundColor = .clear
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
    func updateUIView(_ view: WKWebView, context: Context) {
        view.accessibilityIdentifier = label + "-web"
        context.coordinator.text = $text
        let needsUpdate = text != context.coordinator.value || label != context.coordinator.label || fontName != context.coordinator.fontName || fontSize != context.coordinator.fontSize || rtl != context.coordinator.rtl || capitalize != context.coordinator.capitalize
        context.coordinator.value = text
        context.coordinator.label = label
        context.coordinator.fontName = fontName
        context.coordinator.fontSize = fontSize
        context.coordinator.rtl = rtl
        context.coordinator.capitalize = capitalize
        if needsUpdate { context.coordinator.apply(view) }
    }
    static func dismantleUIView(_ view: WKWebView, coordinator: Coordinator) {
        view.configuration.userContentController.removeScriptMessageHandler(forName: "fieldChanged")
        view.stopLoading()
    }
    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        var text: Binding<String>
        var value = ""
        var label = ""
        var fontName = "Arial"
        var fontSize = 20
        var rtl = false
        var capitalize = true
        init(text: Binding<String>) { self.text = text }
        func apply(_ view: WKWebView) {
            guard let data = try? JSONSerialization.data(withJSONObject: [value, label, fontName, fontSize, rtl, capitalize]), let args = String(data: data, encoding: .utf8) else { return }
            view.evaluateJavaScript("(()=>{const [html,label,font,size,rtl,capitalize]=\(args);const field=document.getElementById('field');if(field.innerHTML!==html)field.innerHTML=html;field.setAttribute('aria-label',label);field.setAttribute('autocapitalize',capitalize?'sentences':'off');field.style.fontFamily=font;field.style.fontSize=size+'px';field.dir=rtl?'rtl':'ltr';})();", completionHandler: nil)
        }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { apply(webView) }
        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.frameInfo.isMainFrame, let html = message.body as? String else { return }
            value = html
            text.wrappedValue = html
        }
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            decisionHandler(action.navigationType == .other && ["about", "ankimedia"].contains(action.request.url?.scheme ?? "") ? .allow : .cancel)
        }
    }
}
