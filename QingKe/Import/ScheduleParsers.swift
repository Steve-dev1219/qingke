import Foundation

struct ScheduleParseResult: Sendable, Identifiable {
    let id = UUID()
    let courses: [CourseDTO]
    let detection: AcademicDetectionResult
    let warnings: [String]
    let rawExtractedText: String
}

enum ScheduleParseError: LocalizedError, Sendable {
    case emptyInput, noScheduleFound(rawText: String, hint: String), invalidFormat(String)
    var errorDescription: String? {
        switch self {
        case .emptyInput: "内容为空"
        case .noScheduleFound(_, let h): "未识别课程：\(h)"
        case .invalidFormat(let m): "格式错误：\(m)"
        }
    }
    var fallbackRawText: String? { if case .noScheduleFound(let r, _) = self, !r.isEmpty { return r }; return nil }
}

/// 正方 / 强智 / 青果 / 通用 HTML + 纯文本 + ICS + CSV 解析器
enum ScheduleParsers: Sendable {
    private static let sep = "@@QK@@"
    private static func trim(_ s: String) -> String { s.trimmed }

    static func parseHTML(_ html: String, urlString: String = "", preferredSystem: AcademicSystemType? = nil) throws -> ScheduleParseResult {
        let src = trim(html); guard !src.isEmpty else { throw ScheduleParseError.emptyInput }
        let det = AcademicDetector.detect(urlString: urlString, html: src)
        let pre = preprocess(src, sys: preferredSystem ?? det.system)
        var warns: [String] = [], list: [CourseDTO] = []
        for (tbl, sc) in extractTables(pre).map({ ($0, score($0)) }).sorted(by: { $0.1 > $1.1 }) where sc > 0 {
            let parsed = parseGrid(tbl, warns: &warns); if !parsed.isEmpty { list = parsed; break }
        }
        let raw = String(htmlText(pre).replacingOccurrences(of: sep, with: "\n").prefix(1200))
        if list.isEmpty {
            if let fb = try? parsePlainText(raw), !fb.courses.isEmpty { return .init(courses: fb.courses, detection: det, warnings: ["回退文本"] + fb.warnings, rawExtractedText: raw) }
            throw ScheduleParseError.noScheduleFound(rawText: raw, hint: "请进入课表页")
        }
        return .init(courses: dedup(list), detection: det, warnings: warns, rawExtractedText: raw)
    }

    /// 正方课表 JSON 接口（xskbcx_cxXsKb）返回的 kbList 解析——整页识别的首选路径
    static func parseZhengFangJSON(_ json: String) throws -> ScheduleParseResult {
        guard let data = json.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let kbList = obj["kbList"] as? [[String: Any]], !kbList.isEmpty else {
            throw ScheduleParseError.noScheduleFound(rawText: String(json.prefix(1200)), hint: "正方接口未返回课表，请确认已登录并选对学年学期")
        }
        func s(_ d: [String: Any], _ k: String) -> String { trim(String(describing: d[k] ?? "")) }
        var out: [CourseDTO] = [], warns: [String] = []
        for item in kbList {
            let name = clean(s(item, "kcmc")); guard !name.isEmpty else { continue }
            let wd = Int(s(item, "xqj")) ?? 1
            let jc = s(item, "jcs").split(separator: "-").compactMap { Int($0) }
            let sp = jc.first ?? 1, ep = max(sp, jc.last ?? sp)
            var wks = weeks(s(item, "zcd"), labeled: true); if wks.isEmpty { wks = [(1, 16, .all)]; warns.append("\(name) 未识别周次，按 1-16 周") }
            let note = [s(item, "kcxz"), s(item, "kcgs"), s(item, "khfsmc")].filter { !$0.isEmpty }.joined(separator: "·")
            for w in wks {
                out.append(.init(name: name, teacher: s(item, "xm"), room: s(item, "cdmc"),
                                 colorHex: CoursePalette.hex(forCourseName: name), weekday: wd,
                                 startPeriod: sp, endPeriod: ep, startWeek: w.0, endWeek: w.1,
                                 weekParity: w.2, note: note))
            }
        }
        guard !out.isEmpty else { throw ScheduleParseError.noScheduleFound(rawText: String(json.prefix(1200)), hint: "kbList 为空") }
        let det = AcademicDetectionResult(system: .zhengfang, confidence: 0.99, matchedSignals: ["正方JSON接口", "kbList"])
        return .init(courses: dedup(out), detection: det, warnings: warns, rawExtractedText: "正方接口返回 \(kbList.count) 条上课安排")
    }

    /// 结构化 DOM 表格解析（JS 直抓单元格，绕开 HTML 正则的脆弱性）
    static func parseStructuredDOM(_ json: String) throws -> ScheduleParseResult {
        guard let data = json.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ScheduleParseError.invalidFormat("DOM 数据损坏")
        }
        let diag = obj["diag"] as? String ?? ""
        let rawTables = obj["tables"] as? [[[[String: Any]]]] ?? []
        var warns: [String] = []
        let tables: [[[Cell]]] = rawTables.map { rows in rows.map { row in row.map { c in
            let pend = (c["pend"] as? Int ?? 0) == 1
            return Cell(text: (pend ? "@@PENDING@@\n" : "") + (c["t"] as? String ?? ""),
                        rs: c["rs"] as? Int ?? 1, cs: c["cs"] as? Int ?? 1)
        } } }
        for (tbl, sc) in tables.map({ ($0, score($0)) }).sorted(by: { $0.1 > $1.1 }) where sc > 0 {
            let parsed = parseGrid(tbl, warns: &warns)
            if !parsed.isEmpty {
                return .init(courses: dedup(parsed),
                             detection: .init(system: .zhengfang, confidence: 0.9, matchedSignals: ["DOM表格"]),
                             warnings: warns, rawExtractedText: diag)
            }
        }
        // 兜底：把所有单元格文本拼起来走文本解析
        let flat = tables.flatMap { $0.flatMap { $0.map(\.text) } }.joined(separator: "\n")
        if let fb = try? parsePlainText(flat), !fb.courses.isEmpty { return fb }
        throw ScheduleParseError.noScheduleFound(rawText: diag + "\n---\n" + String(flat.prefix(800)),
                                                hint: "已抓到页面但未识别课程结构，请把下方诊断信息截图发给开发者")
    }

    static func parseTextOrStructured(_ input: String, config: SemesterConfig) throws -> ScheduleParseResult {
        let t = trim(input); guard !t.isEmpty else { throw ScheduleParseError.emptyInput }
        if t.localizedCaseInsensitiveContains("<table") || t.localizedCaseInsensitiveContains("<html") { return try parseHTML(t) }
        if t.contains("BEGIN:VEVENT") { return try parseICS(t, config: config) }
        if (t.split(whereSeparator: \.isNewline).first ?? "").split(separator: ",").count >= 6 { return try parseCSV(t) }
        return try parsePlainText(t)
    }

    static func parsePlainText(_ text: String) throws -> ScheduleParseResult {
        let lines = text.components(separatedBy: .newlines).map(trim).filter { !$0.isEmpty }
        guard !lines.isEmpty else { throw ScheduleParseError.emptyInput }
        var out: [CourseDTO] = [], w: [String] = []
        for (i, l) in lines.enumerated() { if let c = parseLine(l) { out.append(c) } else if lines.count <= 20 { w.append("第\(i+1)行跳过") } }
        return try wrap(out, sig: "文本", conf: 0.7, warns: w, raw: text, hint: "课程|教师|教室|周一 1-2节|1-16周")
    }

    static func parseICS(_ content: String, config: SemesterConfig) throws -> ScheduleParseResult {
        guard content.contains("BEGIN:VEVENT") else { throw ScheduleParseError.invalidFormat("无VEVENT") }
        let unf = content.replacingOccurrences(of: "\r\n ", with: "").replacingOccurrences(of: "\r\n\t", with: "").replacingOccurrences(of: "\n ", with: "").replacingOccurrences(of: "\n\t", with: "")
        var on = false, f: [String: String] = [:], out: [CourseDTO] = [], w: [String] = []
        let cal = Calendar.qingKe
        for l in unf.components(separatedBy: .newlines).map(trim) {
            if l == "BEGIN:VEVENT" { on = true; f = [:]; continue }
            if l == "END:VEVENT" { on = false; if let c = buildICS(f, cfg: config, cal: cal) { out.append(c) } else if let s = f["SUMMARY"] { w.append("跳过\(s)") }; continue }
            guard on, let i = l.firstIndex(of: ":") else { continue }
            let k = String(l[..<i]).split(separator: ";").first.map { String($0).uppercased() } ?? ""
            f[k] = String(l[l.index(after: i)...]).replacingOccurrences(of: "\\n", with: "\n").replacingOccurrences(of: "\\,", with: ",").replacingOccurrences(of: "\\;", with: ";")
        }
        return try wrap(out, sig: "ICS", conf: 0.95, warns: w, raw: content, hint: "无有效ICS日程")
    }

    /// 课程名,教师,教室,星期,开始节,结束节,开始周,结束周,单双周[,备注]
    static func parseCSV(_ content: String) throws -> ScheduleParseResult {
        let lines = content.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n").map(trim).filter { !$0.isEmpty }
        guard !lines.isEmpty else { throw ScheduleParseError.emptyInput }
        var out: [CourseDTO] = [], w: [String] = []
        for (i, l) in lines.enumerated() {
            let c = splitCSV(l)
            if i == 0, let f = c.first, f.contains("课程") || f.lowercased().contains("name") { continue }
            guard c.count >= 6, let wd = weekday(c[3]) else { w.append("第\(i+1)行无效"); continue }
            let n = trim(c[0]); guard !n.isEmpty else { continue }
            let sp = fInt(c[4]) ?? 1, ep = max(sp, fInt(c[5]) ?? sp), sw = c.count > 6 ? (fInt(c[6]) ?? 1) : 1, ew = max(sw, c.count > 7 ? (fInt(c[7]) ?? 16) : 16)
            out.append(.init(name: n, teacher: trim(c[1]), room: trim(c[2]), colorHex: CoursePalette.hex(forCourseName: n), weekday: wd, startPeriod: sp, endPeriod: ep, startWeek: sw, endWeek: ew, weekParity: c.count > 8 ? parity(c[8]) : .all, note: c.count > 9 ? trim(c[9]) : ""))
        }
        return try wrap(out, sig: "CSV", conf: 0.96, warns: w, raw: content, hint: "CSV至少6列")
    }

    private static func wrap(_ out: [CourseDTO], sig: String, conf: Double, warns: [String], raw: String, hint: String) throws -> ScheduleParseResult {
        let r = String(raw.prefix(1200))
        guard !out.isEmpty else { throw ScheduleParseError.noScheduleFound(rawText: r, hint: hint) }
        return .init(courses: dedup(out), detection: .init(system: .generic, confidence: conf, matchedSignals: [sig]), warnings: warns, rawExtractedText: r)
    }

    private static func preprocess(_ html: String, sys: AcademicSystemType) -> String {
        var s = rep(html, "(?is)<(script|style)[^>]*>.*?</\\1>", "")
        let rules: [(String, String)] = switch sys {
        case .zhengfang: [("(?i)(color\\s*:\\s*red|color=[\"']?red|font-style\\s*:\\s*italic)", "@@PENDING@@$1"), ("(?i)<div[^>]*timetable_con[^>]*>", "\n\(sep)\n<div>"), ("(?i)<span[^>]*title=[\"']周数[\"'][^>]*>", "\n周次:"), ("(?i)<span[^>]*title=[\"']上课地点[\"'][^>]*>", "\n教室:"), ("(?i)<span[^>]*title=[\"']教师[\"'][^>]*>", "\n教师:")]
        case .qiangzhi: [("(?is)<div[^>]*kbcontent1[^>]*>.*?</div>", ""), ("(?i)<font[^>]*title=[\"'](老师|教师)[\"'][^>]*>", "\n教师:"), ("(?i)<font[^>]*title=[\"']周次[^\"']*[\"'][^>]*>", "\n周次:"), ("(?i)<font[^>]*title=[\"']教室[\"'][^>]*>", "\n教室:"), ("-{5,}", "\n\(sep)\n")]
        case .qingguo: [("(?i)<br\\s*/?>\\s*<br\\s*/?>", "\n\(sep)\n"), ("(?i)<div[^>]*kb_item[^>]*>", "\n\(sep)\n<div>")]
        case .generic: [("(?i)<br\\s*/?>\\s*<br\\s*/?>", "\n\(sep)\n"), ("-{5,}", "\n\(sep)\n")]
        }
        for (p, r) in rules { s = rep(s, p, r) }
        return s
    }

    private struct Cell { let text: String; let rs, cs: Int }
    private struct GCell { let text: String; let rs: Int; let origin: Bool }

    private static func extractTables(_ html: String) -> [[[Cell]]] {
        let inner = mat(html, "(?is)<table\\b[^>]*>((?:(?!<table\\b).)*?)</table>")
        return (inner.isEmpty ? mat(html, "(?is)<table\\b[^>]*>(.*?)</table>") : inner).compactMap { tm in
            let rows: [[Cell]] = tm.count > 1 ? mat(tm[1], "(?is)<tr\\b[^>]*>(.*?)</tr>").compactMap { tr in
                let cs = tr.count > 1 ? mat(tr[1], "(?is)<(td|th)(\\b[^>]*)>(.*?)</\\1>").compactMap { m -> Cell? in
                    m.count > 3 ? Cell(text: htmlText(m[3]), rs: span(m[2], "rowspan"), cs: span(m[2], "colspan")) : nil
                } : []
                return cs.isEmpty ? nil : cs
            } : []
            return rows.isEmpty ? nil : rows
        }
    }

    private static func score(_ rows: [[Cell]]) -> Int {
        let d = Set(rows.prefix(3).flatMap { $0.compactMap { weekday($0.text) } })
        return d.count >= 5 ? d.count * 20 + rows.count : 0
    }

    private static func parseGrid(_ rows: [[Cell]], warns: inout [String]) -> [CourseDTO] {
        var g: [[GCell?]] = []
        for (r, row) in rows.enumerated() {
            while g.count <= r { g.append([]) }
            var c = 0
            for cell in row {
                while c < g[r].count && g[r][c] != nil { c += 1 }
                for dr in 0..<cell.rs {
                    while g.count <= r + dr { g.append([]) }
                    while g[r + dr].count < c + cell.cs { g[r + dr].append(nil) }
                    for dc in 0..<cell.cs { g[r + dr][c + dc] = GCell(text: cell.text, rs: cell.rs, origin: dr == 0 && dc == 0) }
                }
                c += cell.cs
            }
        }
        var hRow = -1, colDay: [Int: Int] = [:]
        for (r, row) in g.prefix(4).enumerated() {
            let m = Dictionary(row.enumerated().compactMap { i, c in c.flatMap { weekday($0.text).map { (i, $0) } } }, uniquingKeysWith: { a, _ in a })
            if m.count >= 5 { hRow = r; colDay = m; break }
        }
        guard hRow >= 0 else { return [] }
        let minC = colDay.keys.min() ?? 1; var out: [CourseDTO] = [], cur = 1
        for r in (hRow + 1)..<g.count {
            let row = g[r], lefts = (0..<min(minC, row.count)).compactMap { row[$0]?.text }
            let pr: (Int, Int)
            if let p = lefts.reversed().compactMap(period).first ?? period(lefts.joined(separator: " ")) { pr = p; cur = p.1 + 1 }
            else { guard colDay.keys.contains(where: { $0 < row.count && !trim(row[$0]?.text ?? "").isEmpty }) else { continue }; pr = (min(cur, 20), min(cur, 20)); cur += 1 }
            for (col, wd) in colDay.sorted(by: { $0.key < $1.key }) {
                guard col < row.count, let cell = row[col], cell.origin else { continue }
                let t = trim(cell.text); if t.isEmpty || t == "-" || t == "无" { continue }
                let ds = pr.0, de = min(12, max(pr.1, ds + max(cell.rs - 1, 0)))
                for blk in t.components(separatedBy: sep).map(trim).filter({ !$0.isEmpty }) {
                    let parsed = parseBlock(blk, wd: wd, ds: ds, de: de)
                    if parsed.isEmpty { warns.append("\(CourseDTO.weekdayName(wd))第\(ds)节未解析") } else { out.append(contentsOf: parsed) }
                }
            }
        }
        return out
    }

    private static func parseBlock(_ raw: String, wd: Int, ds: Int, de: Int) -> [CourseDTO] {
        let status: CourseStatus = raw.contains("@@PENDING@@") ? .pending : .enrolled
        var name = "", teacher = "", room = "", sp = ds, ep = de, wks: [(Int, Int, WeekParity)] = [], notes: [String] = []
        for l in raw.components(separatedBy: .newlines).map({ trim($0.replacingOccurrences(of: "★", with: "").replacingOccurrences(of: "☆", with: "")) }).filter({ !$0.isEmpty }) {
            if ["教师:","教师：","老师:","老师："].contains(where: l.hasPrefix) { teacher = afterColon(l); continue }
            if ["教室:","教室：","地点:","地点："].contains(where: l.hasPrefix) { room = afterColon(l); continue }
            if ["周次:","周次：","周数:","周数："].contains(where: l.hasPrefix) { let b = afterColon(l); wks += weeks(b, labeled: true); if let p = period(b) { sp = p.0; ep = p.1 }; continue }
            let fw = weeks(l), fp = period(l)
            if !fw.isEmpty { wks += fw; if let p = fp { sp = p.0; ep = p.1 }; continue }
            if let p = fp, l.count <= 14 { sp = p.0; ep = p.1; continue }
            if name.isEmpty { name = clean(l) } else if room.isEmpty && isRoom(l) { room = l } else if teacher.isEmpty && isTeacher(l) { teacher = l } else if room.isEmpty { room = l } else { notes.append(l) }
        }
        guard !name.isEmpty else { return [] }
        if wks.isEmpty { wks = [(1, 16, .all)] }
        let hex = CoursePalette.hex(forCourseName: name)
        return wks.map { .init(name: name, teacher: teacher, room: room, colorHex: hex, weekday: wd, startPeriod: sp, endPeriod: max(sp, ep), startWeek: $0.0, endWeek: max($0.0, $0.1), weekParity: $0.2, note: notes.joined(separator: "·"), status: status) }
    }

    private static func parseLine(_ line: String) -> CourseDTO? {
        guard let wd = findWd(line), let p = period(line) else { return nil }
        let wk = weeks(line).first ?? (1, 16, .all)
        let parts = (line.contains("|") || line.contains("\t")) ? line.split(separator: line.contains("|") ? "|" : "\t").map { trim(String($0)) } : line.split(whereSeparator: \.isWhitespace).map(String.init)
        let toks = parts.filter { t in !t.isEmpty && !(findWd(t) != nil && t.count <= 14) && !(period(t) != nil && t.count <= 14) && !(!weeks(t).isEmpty && t.count <= 18) }
        guard let first = toks.first else { return nil }
        let name = clean(first); guard !name.isEmpty else { return nil }
        var teacher = "", room = ""
        for t in toks.dropFirst() { if room.isEmpty && isRoom(t) { room = t } else if teacher.isEmpty && isTeacher(t) { teacher = t } else if room.isEmpty { room = t } else if teacher.isEmpty { teacher = t } }
        return .init(name: name, teacher: teacher, room: room, colorHex: CoursePalette.hex(forCourseName: name), weekday: wd, startPeriod: p.0, endPeriod: p.1, startWeek: wk.0, endWeek: wk.1, weekParity: wk.2)
    }

    private static func buildICS(_ f: [String: String], cfg: SemesterConfig, cal: Calendar) -> CourseDTO? {
        let name = clean(f["SUMMARY"] ?? ""); guard !name.isEmpty, let s = icsDate(f["DTSTART"] ?? "") else { return nil }
        let e = icsDate(f["DTEND"] ?? "") ?? s.addingTimeInterval(5400)
        let sp = near(s, cfg.periods, false, cal), ep = max(sp, near(e, cfg.periods, true, cal))
        let sw = min(max(1, cfg.rawWeek(on: s, calendar: cal)), cfg.totalWeeks)
        var ew = sw, par: WeekParity = .all
        if let rr = f["RRULE"], !rr.isEmpty {
            let m = Dictionary(rr.split(separator: ";").compactMap { p -> (String, String)? in let kv = p.split(separator: "=", maxSplits: 1); return kv.count == 2 ? (String(kv[0]).uppercased(), String(kv[1]).uppercased()) : nil }, uniquingKeysWith: { _, b in b })
            let iv = max(Int(m["INTERVAL"] ?? "1") ?? 1, 1); if iv == 2 { par = sw % 2 == 1 ? .odd : .even }
            if let cnt = m["COUNT"].flatMap(Int.init), cnt > 0 { ew = min(cfg.totalWeeks, sw + (cnt - 1) * iv) }
            else if let u = m["UNTIL"].flatMap(icsDate) { ew = min(cfg.totalWeeks, max(sw, cfg.rawWeek(on: u, calendar: cal))) }
            else if m["FREQ"] == "WEEKLY" { ew = min(cfg.totalWeeks, max(sw, 16)) }
        }
        let desc = f["DESCRIPTION"] ?? "", teacher = desc.components(separatedBy: .newlines).first(where: { $0.hasPrefix("教师") || $0.hasPrefix("老师") }).map(afterColon) ?? ""
        return .init(name: name, teacher: teacher, room: trim(f["LOCATION"] ?? ""), colorHex: CoursePalette.hex(forCourseName: name), weekday: SemesterConfig.isoWeekday(for: s, calendar: cal), startPeriod: sp, endPeriod: ep, startWeek: sw, endWeek: max(sw, ew), weekParity: par, note: teacher.isEmpty ? desc : "")
    }

    private static func icsDate(_ raw: String) -> Date? {
        let df = DateFormatter(); df.locale = Locale(identifier: "en_US_POSIX")
        for fmt in ["yyyyMMdd'T'HHmmss'Z'", "yyyyMMdd'T'HHmmss", "yyyyMMdd"] {
            df.timeZone = fmt.hasSuffix("'Z'") ? TimeZone(secondsFromGMT: 0) : .current; df.dateFormat = fmt
            if let d = df.date(from: trim(raw)) { return d }
        }
        return nil
    }
    private static func near(_ d: Date, _ ps: [PeriodTime], _ end: Bool, _ cal: Calendar) -> Int {
        let t = cal.component(.hour, from: d) * 60 + cal.component(.minute, from: d)
        return ps.min(by: { abs((end ? $0.endHour * 60 + $0.endMinute : $0.startHour * 60 + $0.startMinute) - t) < abs((end ? $1.endHour * 60 + $1.endMinute : $1.startHour * 60 + $1.startMinute) - t) })?.period ?? 1
    }

    private static func weeks(_ text: String, labeled: Bool = false) -> [(Int, Int, WeekParity)] {
        let c = rep(text, "[\\[\\(（]?第?0?\\d{1,2}[-~至到,]0?\\d{1,2}小?节[\\]\\)）]?", " ")
        let ok = labeled || c.contains("周") || c.contains("单") || c.contains("双")
        var out: [(Int, Int, WeekParity)] = []
        if ok {
            for m in mat(c, "(\\d{1,2})[-~至到](\\d{1,2})(?:[（(]?周[）)]?)?(?:[（(]?(单|双)周?[）)]?)?") {
                if let s = Int(m[1]), let e = Int(m[2]), s >= 1, e <= 30 { out.append((min(s, e), max(s, e), m.count > 3 ? (m[3] == "单" ? .odd : (m[3] == "双" ? .even : .all)) : .all)) }
            }
            if out.isEmpty {
                for m in mat(c, "((?:\\d{1,2}[,，、])+\\d{1,2})[（(]?周?[）)]?") where m.count > 1 {
                    let ns = Set(m[1].components(separatedBy: CharacterSet(charactersIn: ",，、 ")).compactMap(Int.init).filter { (1...30).contains($0) }).sorted()
                    guard let f = ns.first, let l = ns.last, ns.count >= 2 else { continue }
                    if zip(ns, ns.dropFirst()).allSatisfy({ $1 - $0 == 2 }) { out.append((f, l, f % 2 == 1 ? .odd : .even)) }
                    else if zip(ns, ns.dropFirst()).allSatisfy({ $1 - $0 == 1 }) { out.append((f, l, .all)) }
                    else { ns.forEach { out.append(($0, $0, .all)) } }
                }
            }
        }
        if out.isEmpty { for m in mat(c, "第?(\\d{1,2})[（(]?周[）)]?") where m.count > 1 { if let w = Int(m[1]), (1...30).contains(w) { out.append((w, w, .all)) } } }
        return out
    }

    private static func period(_ text: String) -> (Int, Int)? {
        for p in ["[第\\[\\(（]?0?(\\d{1,2})[-~至到,]0?(\\d{1,2})小?节", "\\[0?(\\d{1,2})[-~]0?(\\d{1,2})\\]"] {
            if let m = mat(text, p).first, m.count > 2, let a = Int(m[1]), let b = Int(m[2]), a >= 1, b <= 20 { return (min(a, b), max(a, b)) }
        }
        if let m = mat(text, "第0?(\\d{1,2})小?节").first, m.count > 1, let a = Int(m[1]), (1...20).contains(a) { return (a, a) }
        let t = trim(text)
        if let m = mat(t, "^0?(\\d{1,2})[-~]0?(\\d{1,2})$").first, m.count > 2, let a = Int(m[1]), let b = Int(m[2]), a >= 1, b <= 20 { return (min(a, b), max(a, b)) }
        return Int(t).flatMap { (1...20).contains($0) ? ($0, $0) : nil }
    }

    private static func weekday(_ s: String) -> Int? { let t = trim(s); return Int(t).flatMap { (1...7).contains($0) ? $0 : nil } ?? findWd(t) }
    private static func findWd(_ text: String) -> Int? {
        let l = text.lowercased(), cn = ["一","二","三","四","五","六","日"], en = ["mon","tue","wed","thu","fri","sat","sun"]
        for i in 0..<7 { if l.contains("星期\(cn[i])") || l.contains("周\(cn[i])") || l.contains(en[i]) { return i + 1 } }
        return (l.contains("星期天") || l.contains("周天")) ? 7 : nil
    }
    private static func parity(_ s: String) -> WeekParity { let l = s.lowercased(); return (l.contains("单") || l == "odd") ? .odd : ((l.contains("双") || l == "even") ? .even : .all) }
    private static func isRoom(_ s: String) -> Bool { ["教","楼","室","馆","场","栋","区","实训","模拟","机房","语音","天府"].contains(where: s.contains) || !mat(s, "[A-Za-z]-?\\d{2,4}|\\d{3,4}").isEmpty }
    private static func isTeacher(_ s: String) -> Bool { let c = trim(s.replacingOccurrences(of: "教授", with: "").replacingOccurrences(of: "讲师", with: "")); return (2...10).contains(c.count) && c.rangeOfCharacter(from: .decimalDigits) == nil && !isRoom(c) }
    private static func afterColon(_ s: String) -> String { s.firstIndex(where: { $0 == ":" || $0 == "：" }).map { trim(String(s[s.index(after: $0)...])) } ?? s }
    private static func clean(_ s: String) -> String { trim(rep(s.replacingOccurrences(of: "★", with: "").replacingOccurrences(of: "☆", with: ""), "\\s*\\[(必修|选修|限选|任选)\\]$", "")) }
    private static func fInt(_ s: String) -> Int? { mat(s, "(\\d+)").first.flatMap { $0.count > 1 ? Int($0[1]) : nil } }
    private static func span(_ a: String, _ n: String) -> Int { mat(a, "(?i)\\b\(n)=[\"']?(\\d+)[\"']?").first.flatMap { $0.count > 1 ? Int($0[1]) : nil }.map { min(max($0, 1), 20) } ?? 1 }
    private static func htmlText(_ html: String) -> String {
        var s = rep(rep(rep(html, "(?i)<br\\s*/?>", "\n"), "(?i)</?(p|div|li|tr|h[1-6])\\b[^>]*>", "\n"), "(?is)<[^>]+>", "")
        for (k, v) in [("&nbsp;"," "),("&#160;"," "),("&amp;","&"),("&lt;","<"),("&gt;",">"),("&quot;","\""),("&#39;","'")] { s = s.replacingOccurrences(of: k, with: v) }
        return s.components(separatedBy: .newlines).map(trim).filter { !$0.isEmpty }.joined(separator: "\n")
    }
    private static func splitCSV(_ line: String) -> [String] {
        var res: [String] = [], cur = "", q = false; let cs = Array(line); var i = 0
        while i < cs.count {
            if cs[i] == "\"" { if q && i + 1 < cs.count && cs[i + 1] == "\"" { cur.append("\""); i += 1 } else { q.toggle() } }
            else if cs[i] == "," && !q { res.append(cur); cur = "" } else { cur.append(cs[i]) }
            i += 1
        }
        res.append(cur); return res
    }
    private static func dedup(_ list: [CourseDTO]) -> [CourseDTO] {
        var seen = Set<String>()
        return list.filter { seen.insert("\($0.name)|\($0.weekday)|\($0.startPeriod)|\($0.endPeriod)|\($0.startWeek)|\($0.endWeek)|\($0.weekParity.rawValue)|\($0.room)").inserted }
            .sorted { $0.weekday != $1.weekday ? $0.weekday < $1.weekday : ($0.startPeriod != $1.startPeriod ? $0.startPeriod < $1.startPeriod : $0.name < $1.name) }
    }
    private static func mat(_ t: String, _ p: String) -> [[String]] {
        guard let re = try? NSRegularExpression(pattern: p) else { return [] }
        let ns = t as NSString
        return re.matches(in: t, range: NSRange(location: 0, length: ns.length)).map { m in (0..<m.numberOfRanges).map { let r = m.range(at: $0); return r.location != NSNotFound ? ns.substring(with: r) : "" } }
    }
    private static func rep(_ t: String, _ p: String, _ r: String) -> String {
        guard let re = try? NSRegularExpression(pattern: p) else { return t }
        return re.stringByReplacingMatches(in: t, range: NSRange(location: 0, length: (t as NSString).length), withTemplate: r)
    }
}
