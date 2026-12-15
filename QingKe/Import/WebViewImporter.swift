import Foundation
import Observation
import SwiftUI
import WebKit

/// 教务网页导入：仅用 WKWebView Cookie，凭据不明文落盘（如需记住账号用 KeychainStore）
@MainActor
@Observable
final class WebViewImportController {
    var currentURLString = ""
    var pageTitle = "教务网页"
    var isLoading = false
    var canGoBack = false
    var canGoForward = false
    var lastErrorMessage: String?
    weak var webView: WKWebView?

    func load(urlString: String) {
        let t = urlString.trimmed; guard !t.isEmpty else { return }
        let s = (t.hasPrefix("http://") || t.hasPrefix("https://")) ? t : "https://\(t)"
        guard let url = URL(string: s) else { lastErrorMessage = "网址无效"; return }
        lastErrorMessage = nil; currentURLString = s; webView?.load(URLRequest(url: url))
    }

    func goBack() { webView?.goBack() }
    func goForward() { webView?.goForward() }
    func reload() { webView?.reload() }

    func extractPageHTML() async throws -> String {
        guard let webView else { throw ScheduleParseError.invalidFormat("网页未就绪") }
        let js = "(()=>{let r=[document.documentElement?.outerHTML||''];document.querySelectorAll('iframe,frame').forEach(f=>{try{let d=f.contentDocument?.documentElement?.outerHTML;if(d)r.push(d)}catch{}});return r.join('\\n<!--QK-->\\n')})()"
        guard let html = try await webView.evaluateJavaScript(js) as? String, !html.isEmpty else { throw ScheduleParseError.emptyInput }
        return html
    }

    /// 识别整个页面：先滚动触发懒加载；正方课表页优先同源请求 JSON 接口拿全量 kbList，
    /// 失败则回退抓整个 DOM（含 iframe）。返回值带 QKZFJSON: / QKHTML: 前缀。
    func extractWholePage() async throws -> String {
        guard let webView else { throw ScheduleParseError.invalidFormat("网页未就绪") }
        _ = try? await webView.evaluateJavaScript("window.scrollTo(0, document.body.scrollHeight)")
        try? await Task.sleep(for: .milliseconds(600))
        _ = try? await webView.evaluateJavaScript("window.scrollTo(0, 0)")
        let js = """
        const href = location.href;
        if (href.includes('xskbcx') || href.includes('gnmkdm')) {
          try {
            let xnm = '', xqm = '3';
            document.querySelectorAll('select').forEach(sel => {
              const v = (sel.value || '').trim();
              const m = v.match(/^(\\d{4})-\\d{4}$/);
              if (m) xnm = m[1];
              else if (/^\\d{4}$/.test(v) && !xnm) xnm = v;
              else if (v === '1') xqm = '3';
              else if (v === '2') xqm = '12';
              else if (v === '3') xqm = '16';
            });
            if (!xnm) xnm = String(new Date().getFullYear());
            const body = new URLSearchParams({xnm: xnm, xqm: xqm, kzlx: 'ck'});
            const resp = await fetch('xskbcx_cxXsKb.html?gnmkdm=N2151', {
              method: 'POST', credentials: 'include',
              headers: {'Content-Type': 'application/x-www-form-urlencoded;charset=UTF-8', 'X-Requested-With': 'XMLHttpRequest'},
              body: body.toString()
            });
            const text = await resp.text();
            if (resp.ok && text.includes('kbList')) return 'QKZFJSON:' + text;
          } catch (e) { /* 接口失败则降级抓 DOM */ }
        }
        let r = [document.documentElement?.outerHTML || ''];
        document.querySelectorAll('iframe,frame').forEach(f => {
          try { const d = f.contentDocument?.documentElement?.outerHTML; if (d) r.push(d); } catch (e) {}
        });
        return 'QKHTML:' + r.join('\\n<!--QK-->\\n');
        """
        guard let out = try await webView.callAsyncJavaScript(js, arguments: [:], in: nil, contentWorld: .page) as? String,
              out.count > 8 else { throw ScheduleParseError.emptyInput }
        return out
    }

    func clearSessionData() async {
        await WKWebsiteDataStore.default().removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
    }
}

struct AcademicWebView: UIViewRepresentable {
    let controller: WebViewImportController
    let initialURLString: String
    func makeCoordinator() -> Coordinator { Coordinator(controller: controller) }

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration(); cfg.websiteDataStore = .default(); cfg.defaultWebpagePreferences.allowsContentJavaScript = true
        let wv = WKWebView(frame: .zero, configuration: cfg)
        wv.navigationDelegate = context.coordinator; wv.allowsBackForwardNavigationGestures = true
        controller.webView = wv
        if !initialURLString.isEmpty { controller.load(urlString: initialURLString) }
        return wv
    }
    func updateUIView(_ uiView: WKWebView, context: Context) { controller.webView = uiView }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        private let c: WebViewImportController
        init(controller: WebViewImportController) { self.c = controller }
        func webView(_ wv: WKWebView, didStartProvisionalNavigation n: WKNavigation!) { c.isLoading = true; c.lastErrorMessage = nil; sync(wv) }
        func webView(_ wv: WKWebView, didFinish n: WKNavigation!) { c.isLoading = false; sync(wv) }
        func webView(_ wv: WKWebView, didFail n: WKNavigation!, withError e: any Error) { c.isLoading = false; fail(e); sync(wv) }
        func webView(_ wv: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: any Error) { c.isLoading = false; fail(e); sync(wv) }
        private func sync(_ wv: WKWebView) {
            if let u = wv.url?.absoluteString { c.currentURLString = u }
            if let t = wv.title, !t.isEmpty { c.pageTitle = t }
            c.canGoBack = wv.canGoBack; c.canGoForward = wv.canGoForward
        }
        private func fail(_ e: any Error) { if (e as NSError).code != NSURLErrorCancelled { c.lastErrorMessage = e.localizedDescription } }
    }
}
