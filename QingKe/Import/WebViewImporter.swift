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

    /// 识别整个页面：多路径尝试正方 JSON 接口（兼容 WebVPN 路径改写与学期码两种口径），
    /// 失败则结构化抓取整个 DOM 表格（含 iframe）交解析器；再失败返回诊断信息便于定位。
    func extractWholePage() async throws -> String {
        guard let webView else { throw ScheduleParseError.invalidFormat("网页未就绪") }
        _ = try? await webView.evaluateJavaScript("window.scrollTo(0, document.body.scrollHeight)")
        try? await Task.sleep(for: .milliseconds(600))
        _ = try? await webView.evaluateJavaScript("window.scrollTo(0, 0)")
        let js = #"""
        const diag = [];
        const href = location.href;
        diag.push('url=' + location.origin + location.pathname);
        const selects = [...document.querySelectorAll('select')].map(sel => ({
          id: sel.id || sel.name || '', value: sel.value,
          text: sel.options[sel.selectedIndex]?.text || ''
        }));
        diag.push('selects=' + JSON.stringify(selects));
        // 推导学年/学期参数的多种口径
        let xnmSet = new Set(), xqmSet = new Set();
        for (const sel of selects) {
          const v = (sel.value || '').trim(), t = (sel.text || '').trim();
          let m = v.match(/(\d{4})\s*-\s*\d{4}/) || t.match(/(\d{4})\s*-\s*\d{4}/);
          if (m) xnmSet.add(m[1]);
          else if (/^\d{4}$/.test(v)) xnmSet.add(v);
          if (['3','12','16'].includes(v)) xqmSet.add(v);
          if (v === '1' || /第\s*1\s*学期|第一学期/.test(t)) { xqmSet.add('3'); xqmSet.add('1'); }
          if (v === '2' || /第\s*2\s*学期|第二学期/.test(t)) { xqmSet.add('12'); xqmSet.add('2'); }
          if (v === '3' || /第\s*3\s*学期|第三学期/.test(t)) { xqmSet.add('16'); }
        }
        if (!xnmSet.size) { const y = new Date().getFullYear(); xnmSet.add(String(y)); xnmSet.add(String(y - 1)); }
        if (!xqmSet.size) { xqmSet.add('3'); xqmSet.add('12'); }
        // 接口地址候选：相对当前目录 / WebVPN 前缀下绝对路径 / 页面脚本里出现的地址
        const dir = location.pathname.replace(/[^/]*$/, '');
        const names = ['xskbcx_cxXsgrkb.html', 'xskbcx_cxXsKb.html'];
        const eps = new Set();
        for (const n of names) {
          eps.add(dir + n + '?gnmkdm=N2151');
          eps.add(n + '?gnmkdm=N2151');
          eps.add(dir.replace(/kbcx\/$/, '') + 'kbcx/' + n + '?gnmkdm=N2151');
        }
        // 页面自己请求过的真实接口地址优先
        try { performance.getEntriesByType('resource').forEach(e => {
          if (/xskbcx_cxXs\w*\.html/.test(e.name)) eps.add(e.name);
        }); } catch (e) {}
        // 收集隐藏域（csrftoken/su 等）
        const hidden = {};
        document.querySelectorAll('input[type=hidden]').forEach(i => { if (i.name) hidden[i.name] = i.value; });
        for (const xnm of xnmSet) for (const xqm of xqmSet) for (const ep of eps) {
          try {
            const body = new URLSearchParams({xnm, xqm, kzlx: 'ck', ...hidden});
            const resp = await fetch(ep, {method: 'POST', credentials: 'include',
              headers: {'Content-Type': 'application/x-www-form-urlencoded;charset=UTF-8', 'X-Requested-With': 'XMLHttpRequest'},
              body: body.toString()});
            const text = await resp.text();
            diag.push(`POST ${ep} xnm=${xnm} xqm=${xqm} -> ${resp.status} len=${text.length} kb=${text.includes('kbList')}`);
            if (resp.ok && text.includes('kbList')) return 'QKZFJSON:' + text;
          } catch (e) { diag.push(`POST ${ep} err=${e.message}`); }
        }
        // 结构化 DOM：所有表格的单元格文本/跨度/待筛选标记
        function blockText(el) {
          const clone = el.cloneNode(true);
          clone.querySelectorAll('script,style').forEach(n => n.remove());
          clone.querySelectorAll('br').forEach(n => n.replaceWith('\n'));
          clone.querySelectorAll('div,p,li').forEach(n => n.append('\n'));
          return (clone.innerText || clone.textContent || '').split('\n').map(x => x.trim()).filter(Boolean).join('\n');
        }
        function cellText(el) {
          const blocks = el.querySelectorAll('.timetable_con');
          if (blocks.length) return [...blocks].map(b => {
            const st = (b.getAttribute('style') || '') + ' ' + [...b.querySelectorAll('*')].map(n => n.getAttribute('style') || '').join(' ');
            return (/red|italic/i.test(st) ? '@@PENDING@@\n' : '') + blockText(b);
          }).join('\n@@QK@@\n');
          return blockText(el);
        }
        function tablesOf(doc) {
          return [...doc.querySelectorAll('table')].map(tb => [...tb.rows].map(tr =>
            [...tr.cells].map(td => {
              const st = (td.getAttribute('style') || '') + ' ' + [...td.querySelectorAll('*')].map(n => n.getAttribute('style') || '').join(' ');
              return {t: cellText(td), rs: td.rowSpan || 1, cs: td.colSpan || 1,
                      pend: /red|italic/i.test(st) ? 1 : 0};
            })));
        }
        let tables = tablesOf(document);
        document.querySelectorAll('iframe,frame').forEach(f => {
          try { if (f.contentDocument) tables = tables.concat(tablesOf(f.contentDocument)); } catch (e) {}
        });
        diag.push('tables=' + tables.length + ' rows=' + tables.map(t => t.length).join(','));
        const payload = JSON.stringify({tables, diag: diag.join('\n')});
        return 'QKDOM:' + payload;
        """#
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
