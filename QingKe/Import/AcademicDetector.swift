import Foundation

enum AcademicSystemType: String, CaseIterable, Sendable, Identifiable {
    case zhengfang, qiangzhi, qingguo, generic
    var id: String { rawValue }
    var displayName: String {
        switch self { case .zhengfang: "正方教务"; case .qiangzhi: "强智教务"; case .qingguo: "青果教务"; case .generic: "通用网页" }
    }
}

struct AcademicDetectionResult: Sendable, Hashable {
    let system: AcademicSystemType; let confidence: Double; let matchedSignals: [String]
    var confidencePercentText: String { "\(Int((confidence * 100).rounded()))%" }
}

enum AcademicDetector: Sendable {
    static func detect(urlString: String, html: String) -> AcademicDetectionResult {
        let u = urlString.lowercased(), h = html.lowercased()
        let rules: [(AcademicSystemType, [(String, Bool, Double)])] = [
            (.zhengfang, [("xskbcx/gnmkdm", u.contains("xskbcx") || u.contains("gnmkdm=n2151"), 0.85), ("中飞院教务", u.contains("cafuc"), 0.60), ("jwglxt/kbcx", u.contains("jwglxt") || u.contains("kbcx"), 0.42), ("正方特征", h.contains("zfsoft") || h.contains("正方"), 0.45), ("timetable_con", h.contains("timetable_con"), 0.40), ("kbgrid_table", h.contains("kbgrid_table"), 0.35)]),
            (.qiangzhi, [("jsxsd/xskb", u.contains("jsxsd") || u.contains("xskb"), 0.45), ("强智特征", h.contains("qiangzhi") || h.contains("强智"), 0.45), ("kbcontent", h.contains("kbcontent"), 0.42), ("周次title", h.contains("title=\"周次"), 0.30)]),
            (.qingguo, [("jwweb/znpk", u.contains("jwweb") || u.contains("znpk") || u.contains("kingosoft"), 0.45), ("青果特征", h.contains("kingosoft") || h.contains("青果"), 0.45), ("kbfb/td_wrap", h.contains("kbfb_") || h.contains("td_wrap"), 0.38)])
        ]
        var best: AcademicDetectionResult?
        for (sys, list) in rules {
            let hits = list.filter(\.1), score = hits.reduce(0.0) { $0 + $1.2 }
            if score >= 0.3, score > (best?.confidence ?? 0) { best = .init(system: sys, confidence: min(score, 0.99), matchedSignals: hits.map(\.0)) }
        }
        if let best { return best }
        var sigs: [String] = [], s = 0.25
        if h.contains("<table") { sigs.append("表格"); s += 0.2 }
        if html.contains("星期一") || html.contains("周一") { sigs.append("星期表头"); s += 0.25 }
        if html.contains("节") { sigs.append("节次"); s += 0.15 }
        return .init(system: .generic, confidence: min(s, 0.85), matchedSignals: sigs)
    }
}
