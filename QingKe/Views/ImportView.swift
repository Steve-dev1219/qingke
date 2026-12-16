import PDFKit
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct ImportView: View {
    @Environment(ScheduleStore.self) private var store
    @Environment(\.modelContext) private var modelContext
    @Query private var records: [CourseRecord]

    @State private var urlText = "https://jwpt-cafuc-edu-cn-s.vpn.cafuc.edu.cn:8118/kbcx/xskbcx_cxXskbcxIndex.html?gnmkdm=N2151&layout=default"
    @State private var showWeb = false
    @State private var showPaste = false
    @State private var showFiles = false
    @State private var pasteText = ""
    @State private var queued: ScheduleParseResult?
    @State private var pending: ScheduleParseResult?
    @State private var errMsg: String?
    @State private var errRaw: String?
    @State private var okMsg: String?

    private var fileTypes: [UTType] { [.commaSeparatedText, .plainText, .html, .pdf] + (UTType(filenameExtension: "ics").map { [$0] } ?? []) }

    var body: some View {
        NavigationStack {
            List {
                if let ok = okMsg { Section { Label(ok, systemImage: "checkmark.circle.fill").foregroundStyle(.green) } }
                Section {
                    TextField("教务网址（如 jw.your-school.edu.cn）", text: $urlText).textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                    Button { showWeb = true } label: { Label("打开教务网页登录抓取", systemImage: "globe").frame(maxWidth: .infinity) }.buttonStyle(.borderedProminent)
                } header: { Text("教务系统导入") } footer: { Text("已预置中飞院教务（正方，经 WebVPN）。登录进个人课表查询页，选好学年学期后点「抓取课表」，将识别整个页面全部课程；凭据只留在网页会话中，不落盘。校内网也可把地址换成 jwpt.cafuc.edu.cn 原站。") }
                Section("更多方式") {
                    Button { showPaste = true } label: { Label("粘贴文本 / CSV / ICS / HTML", systemImage: "doc.on.clipboard.fill") }
                    Button { showFiles = true } label: { Label("文件导入（.ics / .csv / .txt / 教务PDF）", systemImage: "folder.fill") }
                }
                if let err = errMsg {
                    Section("解析失败") {
                        Label(err, systemImage: "exclamationmark.triangle.fill").font(.subheadline).foregroundStyle(.orange)
                        if let raw = errRaw, !raw.isEmpty { DisclosureGroup("原始文本") { Text(raw).font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled) } }
                    }
                }
            }
            .navigationTitle("导入")
            .sheet(isPresented: $showWeb, onDismiss: flush) {
                WebImportSheet(initialURL: urlText) { payload, url in
                    runParse(queue: true) {
                        if payload.hasPrefix("QKZFJSON:") { return try ScheduleParsers.parseZhengFangJSON(String(payload.dropFirst(9))) }
                        if payload.hasPrefix("QKDOM:") { return try ScheduleParsers.parseStructuredDOM(String(payload.dropFirst(6))) }
                        return try ScheduleParsers.parseHTML(String(payload.dropFirst(payload.hasPrefix("QKHTML:") ? 7 : 0)), urlString: url)
                    }
                    showWeb = false
                }
            }
            .sheet(isPresented: $showPaste, onDismiss: flush) {
                PasteSheet(text: $pasteText) { txt in runParse(queue: true) { try ScheduleParsers.parseTextOrStructured(txt, config: store.config) }; showPaste = false }
            }
            .fileImporter(isPresented: $showFiles, allowedContentTypes: fileTypes, allowsMultipleSelection: false, onCompletion: handleFile)
            .sheet(item: $pending) { res in
                PreviewConfirmSheet(result: res, defaultClear: records.isEmpty || records.allSatisfy(\.isSample)) { chosen, clear in
                    pending = nil
                    Task { await store.importCourses(chosen, clearExisting: clear, in: modelContext); okMsg = "已导入 \(chosen.count) 门课程"; store.selectedTab = .week }
                }
            }
        }
    }

    private func flush() { if let q = queued { queued = nil; pending = q } }

    private func runParse(queue: Bool = false, _ op: () throws -> ScheduleParseResult) {
        errMsg = nil; errRaw = nil
        do { let r = try op(); if queue { queued = r } else { pending = r } }
        catch let e as ScheduleParseError { errMsg = e.localizedDescription; errRaw = e.fallbackRawText }
        catch { errMsg = error.localizedDescription }
    }

    private func handleFile(_ res: Result<[URL], any Error>) {
        errMsg = nil; errRaw = nil
        guard case .success(let urls) = res, let url = urls.first else { if case .failure(let e) = res { errMsg = e.localizedDescription }; return }
        let ok = url.startAccessingSecurityScopedResource(); defer { if ok { url.stopAccessingSecurityScopedResource() } }
        runParse {
            if url.pathExtension.lowercased() == "pdf" {
                guard let doc = PDFDocument(url: url) else { throw ScheduleParseError.invalidFormat("PDF 无法打开") }
                let text = (0..<doc.pageCount).compactMap { doc.page(at: $0)?.string }.joined(separator: "\n")
                return try ScheduleParsers.parseTextOrStructured(text, config: store.config)
            }
            let data = try Data(contentsOf: url)
            let gb = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
            guard let s = String(data: data, encoding: .utf8) ?? String(data: data, encoding: gb) ?? String(data: data, encoding: .unicode) else { throw ScheduleParseError.invalidFormat("无法解码") }
            switch url.pathExtension.lowercased() {
            case "ics": return try ScheduleParsers.parseICS(s, config: store.config)
            case "csv": return try ScheduleParsers.parseCSV(s)
            case "html", "htm": return try ScheduleParsers.parseHTML(s, urlString: url.lastPathComponent)
            default: return try ScheduleParsers.parseTextOrStructured(s, config: store.config)
            }
        }
    }
}

private struct WebImportSheet: View {
    let initialURL: String; let onCaptured: (String, String) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var ctrl = WebViewImportController()
    @State private var addr: String
    @State private var busy = false
    @State private var err: String?

    init(initialURL: String, onCaptured: @escaping (String, String) -> Void) {
        self.initialURL = initialURL; self.onCaptured = onCaptured; _addr = State(initialValue: initialURL)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    TextField("教务网址", text: $addr).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .keyboardType(.URL).submitLabel(.go).onSubmit { ctrl.load(urlString: addr) }
                        .padding(.horizontal, 10).padding(.vertical, 6).background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
                    Button("前往") { ctrl.load(urlString: addr) }.buttonStyle(.bordered).controlSize(.small)
                }.padding(.horizontal, 12).padding(.vertical, 8)
                if ctrl.isLoading { ProgressView().progressViewStyle(.linear) }
                if let e = err ?? ctrl.lastErrorMessage { Text(e).font(.caption).foregroundStyle(.orange).padding(6) }
                AcademicWebView(controller: ctrl, initialURLString: initialURL).ignoresSafeArea(.container, edges: .bottom)
            }
            .navigationTitle(ctrl.pageTitle).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) { Button("清会话") { Task { await ctrl.clearSessionData() } }.font(.caption) }
            }
            .safeAreaInset(edge: .bottom) { floatingBar }
            .onChange(of: ctrl.currentURLString) { _, u in if !u.isEmpty { addr = u } }
        }
    }

    private var navBtns: some View {
        HStack(spacing: 0) {
            Button { ctrl.goBack() } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }.buttonStyle(.plain).disabled(!ctrl.canGoBack).accessibilityLabel("后退")
            Button { ctrl.goForward() } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44) }.buttonStyle(.plain).disabled(!ctrl.canGoForward).accessibilityLabel("前进")
            Button { ctrl.reload() } label: { Image(systemName: "arrow.clockwise").frame(width: 44, height: 44) }.buttonStyle(.plain).accessibilityLabel("刷新")
        }.foregroundStyle(.primary).padding(.horizontal, 4)
    }

    private var capBtn: some View {
        Button {
            busy = true; err = nil
            Task { do { let h = try await ctrl.extractWholePage(); busy = false; onCaptured(h, ctrl.currentURLString) } catch { busy = false; err = error.localizedDescription } }
        } label: { Label(busy ? "抓取中…" : "抓取课表", systemImage: "arrow.down.doc.fill").fontWeight(.semibold).padding(.horizontal, 8).padding(.vertical, 5) }.disabled(busy)
    }

    @ViewBuilder private var floatingBar: some View {
        if reduceTransparency {
            HStack { navBtns.background(Color(.secondarySystemBackground), in: Capsule()).overlay { Capsule().strokeBorder(Color(.separator), lineWidth: 0.6) }; Spacer(); capBtn.buttonStyle(.borderedProminent) }.padding(.horizontal, 14).padding(.vertical, 8)
        } else {
            GlassEffectContainer(spacing: 12) { HStack { navBtns.glassEffect(.regular.interactive(), in: Capsule()); Spacer(); capBtn.buttonStyle(.glassProminent) } }.padding(.horizontal, 14).padding(.vertical, 8)
        }
    }
}

private struct PasteSheet: View {
    @Binding var text: String; let onParse: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 10) {
                TextEditor(text: $text).font(.body.monospaced()).padding(8).background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
                Button("填入示例") { text = "飞行原理 | 张建国 | 天府教A-302 | 周一 1-2节 | 1-16周" }.buttonStyle(.bordered).controlSize(.small)
            }.padding(16).navigationTitle("粘贴导入").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("解析预览") { onParse(text) }.disabled(text.trimmed.isEmpty) }
            }
        }
    }
}

private struct PreviewConfirmSheet: View {
    let result: ScheduleParseResult; let onConfirm: ([CourseDTO], Bool) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var ids: Set<UUID>
    @State private var clearExisting: Bool
    init(result: ScheduleParseResult, defaultClear: Bool, onConfirm: @escaping ([CourseDTO], Bool) -> Void) {
        self.result = result; self.onConfirm = onConfirm; _ids = State(initialValue: Set(result.courses.filter { $0.status == .enrolled }.map(\.id))); _clearExisting = State(initialValue: defaultClear)
    }
    private var chosen: [CourseDTO] { result.courses.filter { ids.contains($0.id) }.map { var c = $0; c.status = .enrolled; return c } }
    private var pendingCount: Int { result.courses.filter { $0.status == .pending }.count }
    var body: some View {
        NavigationStack {
            List {
                Section("识别概览") {
                    LabeledContent("系统", value: "\(result.detection.system.displayName)（\(result.detection.confidencePercentText)）")
                    LabeledContent("整页识别", value: "\(result.courses.count) 条安排" + (pendingCount > 0 ? "，含待筛选 \(pendingCount) 条（默认不导入）" : ""))
                    Toggle("导入前清空现有课表", isOn: $clearExisting)
                }
                if !result.warnings.isEmpty { Section("提示") { ForEach(result.warnings, id: \.self) { Text($0).font(.caption).foregroundStyle(.orange) } } }
                Section("课程（\(chosen.count)/\(result.courses.count)）") {
                    ForEach(result.courses) { c in
                        let on = ids.contains(c.id)
                        Button { if on { ids.remove(c.id) } else { ids.insert(c.id) } } label: {
                            HStack(spacing: 9) {
                                Image(systemName: on ? "checkmark.circle.fill" : "circle").foregroundStyle(on ? Color.accentColor : .secondary)
                                RoundedRectangle(cornerRadius: 2).fill(Color(hex: c.resolvedColorHex)).frame(width: 4, height: 28)
                                VStack(alignment: .leading) {
                                    Text(c.name + (c.status == .pending ? "（待筛选）" : "")).font(.body.weight(.semibold)).foregroundStyle(c.status == .pending ? .orange : .primary)
                                    Text("\(c.weekdayText) \(c.periodRangeText) · \(c.weekRangeText) \(c.room)").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }.buttonStyle(.plain)
                    }
                }
            }
            .navigationTitle("预览确认").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("导入(\(chosen.count))") { onConfirm(chosen, clearExisting) }.disabled(chosen.isEmpty) }
            }
        }
    }
}
