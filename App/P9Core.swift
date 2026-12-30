import SwiftUI

// P9（2026-12-30 真机反馈，足球优先）：
// 对照安卓 DqRank.kt/DqRankPage.kt/ScorePage.kt/HupuMatchApi.kt/HupuNbaStatsApi.kt。
// 1. 足球数据（懂球帝 sport-data.dongqiudi.com 官方数据域名，本机实测 200）：
//    积分榜（含分组/淘汰赛对阵）/球员榜 13 指标/球队榜 5 指标，19 赛事
//    （安卓 18 赛事 + 世界杯：安卓 DQ_COMPETITIONS 无世界杯，iOS 此前误把
//    世界杯 compId 写成欧洲杯的 18 导致串台；2026-12-30 实测懂球帝 /data
//    SSR 赛事表世界杯 id=61，standing/person_ranking 与 18 欧洲杯数据互不
//    相同——61 射手榜姆巴佩/梅西、18 射手榜施兰茨/奥尔莫，已验证）。
// 2. 联赛频道：英超/西甲/德甲/意甲/法甲/欧冠/欧联/中超等可加首页频道
//    （path=league:<懂球帝id>:<match-api businessId或空>），频道内
//    赛程（虎扑 match-api；无 businessId 的联赛走 m.hupu.com/soccer/schedule
//    SSR 按联赛名过滤，过滤为空显示空态，绝不回退全部赛程冒充）+ 榜单
//    （嵌入模式不显示全部赛事选择条，只显示本联赛）。
// 3. 足球比赛技术统计：比赛详情内嵌对应联赛懂球帝榜单入口 + 评分树球员数据；
//    单场技术统计无公开接口时如实标注，不编造。

struct DqRow: Identifiable {
    var id: String; var cells: [String]
    var logo: String = ""      // 名称列图标（队标/球员头像）
    var subLogo: String = ""   // 球员榜球队列队标
}
struct DqTable: Identifiable { var id: String; var title: String; var headers: [String]; var rows: [DqRow] }
struct DqKnockout: Identifiable {
    var id: String; var home: String; var away: String; var score: String
    var homeLogo: String = ""; var awayLogo: String = ""
    var homeWin: Bool = false; var awayWin: Bool = false
}
struct DqStage: Identifiable { var id: String; var title: String; var matches: [DqKnockout] }
struct DqSectionData {
    var tables: [DqTable] = []; var stages: [DqStage] = []
    var isEmpty: Bool { tables.isEmpty && stages.isEmpty }
}
/// failed=true 是网络/接口失败（可重试），failed=false 且 section 空是真无数据，两者分开显示。
struct DqFetch { var section: DqSectionData; var failed: Bool }

enum DqData {
    // 安卓 DQ_COMPETITIONS（id 来自懂球帝 competition/list 精确匹配）+ 世界杯 61（见文件头实测）
    static let competitions: [(String, String)] = [
        ("43", "中超"), ("4", "英超"), ("3", "西甲"), ("5", "德甲"), ("9", "意甲"),
        ("12", "法甲"), ("6", "欧冠"), ("14", "欧联"), ("18", "欧洲杯"), ("61", "世界杯"),
        ("262", "美洲杯"), ("225", "亚洲杯"), ("258", "世俱杯"), ("197", "沙特联"),
        ("26", "美职联"), ("2442", "欧国联"), ("97", "日职联"), ("117", "K联赛"),
        ("351", "非洲杯")]
    static let personMetrics: [(String, String)] = [
        ("goals", "射手"), ("assists", "助攻"), ("shots", "射门"), ("shots_on_target", "射正"),
        ("rating", "评分"), ("appearances", "出场"), ("saves", "扑救"), ("tackles", "抢断"),
        ("interceptions", "拦截"), ("clearances", "解围"), ("fouls", "犯规"),
        ("yellow_cards", "黄牌"), ("red_cards", "红牌")]
    static let teamMetrics: [(String, String)] = [
        ("goals", "进球"), ("assists", "助攻"), ("shots", "射门"),
        ("shots_on_target", "射正"), ("possession", "控球")]
    /// 首页可添加的联赛频道（足球优先置顶）；businessId 仅英超/世界杯 match-api 实测有数据，
    /// 其余联赛赛程走虎扑国际足球聚合 SSR 过滤（安卓 HupuMatchApi 同口径注释）。
    static let leagueChannels: [ChannelItem] = [
        .init(name: "英超", path: "league:4:epl"), .init(name: "西甲", path: "league:3:"),
        .init(name: "德甲", path: "league:5:"), .init(name: "意甲", path: "league:9:"),
        .init(name: "法甲", path: "league:12:"), .init(name: "欧冠", path: "league:6:"),
        .init(name: "欧联", path: "league:14:"), .init(name: "中超", path: "league:43:"),
        .init(name: "世界杯", path: "league:61:worldcup"), .init(name: "欧洲杯", path: "league:18:")]
    /// 比赛名/介绍 → 懂球帝赛事 id（技术统计入口对应当前联赛，不跳默认英超）。
    /// 顺序敏感：欧洲杯/世界杯/欧国联须在欧冠/欧联等短词前判定，长名优先。
    static func compId(forMatchText text: String) -> String? {
        let table: [(String, String)] = [
            ("世界杯", "61"), ("欧洲杯", "18"), ("欧国联", "2442"), ("美洲杯", "262"),
            ("亚洲杯", "225"), ("非洲杯", "351"), ("世俱杯", "258"),
            ("英超", "4"), ("西甲", "3"), ("德甲", "5"), ("意甲", "9"), ("法甲", "12"),
            ("欧冠", "6"), ("欧联", "14"), ("中超", "43"), ("沙特", "197"),
            ("美职", "26"), ("日职", "97"), ("K联赛", "117")]
        return table.first { text.contains($0.0) }?.1
    }
    private static let suffix = "&app=dqd&version=853&platform=ios&language=zh-cn&app_type="
    static func cacheKey(mode: Int, compId: String, metric: String) -> String {
        // 积分榜与指标无关，key 不带 metric（对照安卓 DqPageSpec 注释）
        mode == 0 ? "dq-\(compId)-standing" : "dq-\(compId)-\(mode)-\(metric)"
    }
    static func parse(mode: Int, json: String) -> DqSectionData {
        switch mode {
        case 1: return .init(tables: parseRanking(json, person: true))
        case 2: return .init(tables: parseRanking(json, person: false))
        default: return parseStanding(json)
        }
    }
    /// 两级缓存命中（内存 10 分钟 / 磁盘原始 JSON 6 小时，对照安卓 DqRankCache+DqDiskCache）。
    /// 返回 (数据, 是否内存命中)；内存命中可直接用，磁盘命中先显示再后台刷新。
    static func cached(mode: Int, compId: String, metric: String) -> (DqSectionData, Bool)? {
        let key = cacheKey(mode: mode, compId: compId, metric: metric)
        if let s = DqCache.memory(key), !s.isEmpty { return (s, true) }
        if let json = DqCache.disk(key) {
            let s = parse(mode: mode, json: json)
            if !s.isEmpty { DqCache.putMemory(key, s); return (s, false) }
        }
        return nil
    }
    static func fetch(mode: Int, compId: String, metric: String) async -> DqFetch {
        let path: String
        switch mode {
        case 1: path = "/soccer/biz/data/person_ranking?competition_id=\(compId)&type=\(metric)\(suffix)"
        case 2: path = "/soccer/biz/data/team_ranking?competition_id=\(compId)&type=\(metric)\(suffix)"
        default: path = "/soccer/biz/data/standing?competition_id=\(compId)\(suffix)"
        }
        guard let json = await fetchRaw("https://sport-data.dongqiudi.com\(path)",
                                        referer: "https://www.dongqiudi.com/data"),
              json.contains("\"content\"")
        else { return .init(section: .init(), failed: true) }
        let section = parse(mode: mode, json: json)
        if !section.isEmpty {
            let key = cacheKey(mode: mode, compId: compId, metric: metric)
            DqCache.putMemory(key, section); DqCache.writeDisk(key, json)
        }
        return .init(section: section, failed: false)
    }
    static func cell(_ label: String, _ row: [String: Any]) -> String {
        switch label {
        case "赛", "场次", "场": return J.str(row, "matches_total")
        case "胜": return J.str(row, "matches_won")
        case "平": return J.str(row, "matches_draw")
        case "负": return J.str(row, "matches_lost")
        case "进/失":
            let p = J.str(row, "goals_pro"), a = J.str(row, "goals_against")
            return (p.isEmpty && a.isEmpty) ? "" : "\(p)/\(a)"
        case "净胜", "净胜球":
            guard let p = Int(J.str(row, "goals_pro")), let a = Int(J.str(row, "goals_against"))
            else { return "" }
            return "\(p - a)"
        case "积分", "分": return J.str(row, "points")
        default: return J.str(row, label)
        }
    }
    static func buildStanding(title: String, header: [String], rows: [Any]) -> DqTable {
        let body: [DqRow] = rows.enumerated().map { i, r0 in
            let row = J.dict(r0)
            var cells = [J.str(row, "rank")]
            if !header.isEmpty { cells.append(J.str(row, "team_name")) }
            for k in 1..<header.count { cells.append(cell(header[k], row)) }
            return .init(id: "\(title)-\(i)-\(J.str(row, "team_id"))", cells: cells,
                         logo: J.str(row, "team_logo"))
        }
        return .init(id: title + (body.first?.cells.joined() ?? ""), title: title,
                     headers: ["排名"] + header, rows: body)
    }
    static func parseStanding(_ json: String) -> DqSectionData {
        var out = DqSectionData()
        let rounds = J.arr(J.dict(J.parse(json)["content"])["rounds"])
        for r0 in rounds {
            let rc = J.dict(J.dict(r0)["content"])
            let roundName = J.str(rc, "name")
            let data = J.arr(rc["data"])
            guard let first = data.first.map(J.dict) else { continue }
            if first["data"] != nil {  // 分组表
                for s0 in data {
                    let sub = J.dict(s0); let subRows = J.arr(sub["data"])
                    guard !subRows.isEmpty else { continue }
                    let header = (J.arr(sub["header"]).isEmpty ? J.arr(rc["header"]) : J.arr(sub["header"]))
                        .compactMap { $0 as? String }
                    guard !header.isEmpty else { continue }
                    let title = [roundName, J.str(sub, "name")].filter { !$0.isEmpty }.joined(separator: " ")
                    out.tables.append(buildStanding(title: title, header: header, rows: subRows))
                }
            } else if first["team_name"] != nil || first["points"] != nil {  // 扁平联赛表
                let header = J.arr(rc["header"]).compactMap { $0 as? String }
                guard !header.isEmpty else { continue }
                let title = (roundName == "联赛" || roundName == "常规赛") ? "" : roundName
                out.tables.append(buildStanding(title: title, header: header, rows: data))
            } else if first["TeamA"] != nil {  // 淘汰赛 bracket
                out.stages += buildStages(data)
            } else if first["team_A_name"] != nil {
                let ms: [DqKnockout] = data.compactMap { m0 in
                    let m = J.dict(m0); let a = J.str(m, "team_A_name"), b = J.str(m, "team_B_name")
                    guard !(a.isEmpty && b.isEmpty) else { return nil }
                    let sa = Int(J.str(m, "fs_A")), sb = Int(J.str(m, "fs_B"))
                    let pa = Int(J.str(m, "ps_A")), pb = Int(J.str(m, "ps_B"))
                    var hw = false, aw = false
                    if let sa, let sb, sa != sb { hw = sa > sb; aw = sb > sa }
                    else if let pa, let pb, pa != pb { hw = pa > pb; aw = pb > pa }
                    return .init(id: a + b, home: a, away: b,
                                 score: score(J.str(m, "fs_A"), J.str(m, "fs_B"),
                                              J.str(m, "ps_A"), J.str(m, "ps_B")),
                                 homeLogo: J.str(m, "team_A_logo"), awayLogo: J.str(m, "team_B_logo"),
                                 homeWin: hw, awayWin: aw)
                }
                if !ms.isEmpty {
                    out.stages.append(.init(id: roundName, title: roundName.isEmpty ? "淘汰赛" : roundName,
                                            matches: ms))
                }
            }
        }
        return out
    }
    static func score(_ a: String, _ b: String, _ pa: String, _ pb: String) -> String {
        if a.isEmpty && b.isEmpty { return "" }
        return (!pa.isEmpty && !pb.isEmpty) ? "\(a) - \(b) (\(pa):\(pb))" : "\(a) - \(b)"
    }
    static func buildStages(_ nodes: [Any]) -> [DqStage] {
        var order: [String] = []; var groups: [String: [DqKnockout]] = [:]
        for (i, n0) in nodes.enumerated() {
            let n = J.dict(n0)
            let teamA = J.dict(n["TeamA"]), teamB = J.dict(n["TeamB"])
            let a = J.str(teamA, "name"), b = J.str(teamB, "name")
            guard !(a.isEmpty && b.isEmpty) else { continue }
            var rid = ""; var parts: [String] = []
            var aTotal = 0, bTotal = 0, aPen = 0, bPen = 0, hasPen = false, played = false
            for m0 in J.arr(n["matches"]) {
                let m = J.dict(m0)
                if rid.isEmpty { rid = J.str(m, "round_id") }
                let sc = score(J.str(m, "fs_A"), J.str(m, "fs_B"), J.str(m, "ps_A"), J.str(m, "ps_B"))
                if !sc.isEmpty { parts.append(sc); played = true }
                aTotal += Int(J.str(m, "fs_A")) ?? 0; bTotal += Int(J.str(m, "fs_B")) ?? 0
                if !J.str(m, "ps_A").isEmpty && !J.str(m, "ps_B").isEmpty {
                    hasPen = true
                    aPen += Int(J.str(m, "ps_A")) ?? 0; bPen += Int(J.str(m, "ps_B")) ?? 0
                }
            }
            // 胜方判定对照安卓：总比分 → 点球 → total_score → winner(left/right) 兜底
            var homeWin = played && aTotal > bTotal, awayWin = played && bTotal > aTotal
            if played && !homeWin && !awayWin && hasPen {
                homeWin = aPen > bPen; awayWin = bPen > aPen
            }
            if played && !homeWin && !awayWin {
                let ts = J.str(n, "total_score").split(separator: "-")
                    .map { Int($0.trimmingCharacters(in: .whitespaces)) ?? 0 }
                if ts.count == 2 && ts[0] != ts[1] { homeWin = ts[0] > ts[1]; awayWin = ts[1] > ts[0] }
            }
            if played && !homeWin && !awayWin {
                homeWin = J.str(n, "winner") == "left"; awayWin = J.str(n, "winner") == "right"
            }
            let key = rid.isEmpty ? "i\(i)" : rid
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(.init(
                id: a + b + key, home: a, away: b, score: parts.joined(separator: " / "),
                homeLogo: J.str(teamA, "logo"), awayLogo: J.str(teamB, "logo"),
                homeWin: homeWin, awayWin: awayWin))
        }
        func stageName(_ c: Int) -> String {
            switch c { case 1: return "决赛"; case 2: return "半决赛"; case 4: return "四分之一决赛"
            case 8: return "八分之一决赛"; case 16: return "十六分之一决赛"; default: return "淘汰赛" }
        }
        return order.map { rid in
            let ms = groups[rid] ?? []
            return .init(id: rid, title: stageName(ms.count), matches: ms)
        }
    }
    static func parseRanking(_ json: String, person: Bool) -> [DqTable] {
        let content = J.dict(J.parse(json)["content"])
        let data = J.arr(content["data"])
        guard !data.isEmpty else { return [] }
        let apiHeader = J.arr(content["header"]).compactMap { $0 as? String }
        let valueLabel = apiHeader.last(where: { !$0.isEmpty }) ?? "总计"
        let rows: [DqRow] = data.enumerated().map { i, r0 in
            let r = J.dict(r0)
            return person
                ? .init(id: "p\(i)-\(J.str(r, "person_id"))",
                        cells: [J.str(r, "rank"), J.str(r, "person_name"),
                                J.str(r, "team_name"), J.str(r, "count")],
                        logo: J.str(r, "person_logo"), subLogo: J.str(r, "team_logo"))
                : .init(id: "t\(i)-\(J.str(r, "team_id"))",
                        cells: [J.str(r, "rank"), J.str(r, "team_name"), J.str(r, "count")],
                        logo: J.str(r, "team_logo"))
        }
        return [.init(id: valueLabel + (rows.first?.cells.joined() ?? ""), title: "",
                      headers: person ? ["排名", "球员", "球队", valueLabel] : ["排名", "球队", valueLabel],
                      rows: rows)]
    }
}

/// 两级缓存（对照安卓 DqRankCache 10 分钟内存 + DqDiskCache 6 小时磁盘原始 JSON）。
enum DqCache {
    private static let lock = NSLock()
    private static var mem: [String: (Date, DqSectionData)] = [:]
    static func memory(_ key: String) -> DqSectionData? {
        lock.lock(); defer { lock.unlock() }
        guard let hit = mem[key] else { return nil }
        if Date().timeIntervalSince(hit.0) > 600 { mem[key] = nil; return nil }
        return hit.1
    }
    static func putMemory(_ key: String, _ s: DqSectionData) {
        lock.lock(); mem[key] = (Date(), s); lock.unlock()
    }
    private static var dir: URL? {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
        let d = base?.appendingPathComponent("dq-rank", isDirectory: true)
        if let d { try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true) }
        return d
    }
    private static func file(_ key: String) -> URL? {
        dir?.appendingPathComponent(key.replacingOccurrences(
            of: "[^A-Za-z0-9_.-]", with: "_", options: .regularExpression) + ".json")
    }
    static func disk(_ key: String) -> String? {
        guard let f = file(key),
              let attrs = try? FileManager.default.attributesOfItem(atPath: f.path),
              let mtime = attrs[.modificationDate] as? Date,
              Date().timeIntervalSince(mtime) <= 6 * 3600,
              let data = try? Data(contentsOf: f) else { return nil }
        return String(data: data, encoding: .utf8)
    }
    static func writeDisk(_ key: String, _ json: String) {
        guard let f = file(key) else { return }
        try? json.write(to: f, atomically: true, encoding: .utf8)
    }
}

/// 足球数据页（对照安卓 DqRankPage：赛事横滑 + 积分/球员/球队分段 + 指标 chips）。
/// embedded=true 为联赛频道内嵌：不显示全部赛事选择条（也不重复分段，频道分段已选模式），
/// 只显示 initialCompId 本联赛榜单。
struct FootballDataPage: View {
    var initialCompId: String = "4"
    var initialMode: Int = 0
    var embedded: Bool = false
    @State var compId: String; @State var mode: Int
    @State var personMetric = "goals"; @State var teamMetric = "goals"
    @State var section = DqSectionData(); @State var loading = false
    @State var failed = false; @State var staleNote = false
    @State var loadGen = 0
    init(initialCompId: String = "4", initialMode: Int = 0, embedded: Bool = false) {
        self.initialCompId = initialCompId; self.initialMode = initialMode; self.embedded = embedded
        _compId = State(initialValue: initialCompId); _mode = State(initialValue: initialMode)
    }
    var compIndex: Int { DqData.competitions.firstIndex { $0.0 == compId } ?? 0 }
    var metric: String { mode == 1 ? personMetric : teamMetric }
    var body: some View {
        VStack(spacing: 0) {
            if !embedded {
                ChipRow(titles: DqData.competitions.map(\.1),
                        selection: Binding(get: { compIndex },
                                           set: { compId = DqData.competitions[$0].0 }))
                Picker("", selection: $mode) {
                    Text("积分榜").tag(0); Text("球员榜").tag(1); Text("球队榜").tag(2)
                }.pickerStyle(.segmented).padding(.horizontal).padding(.vertical, 6)
            }
            if mode == 1 {
                ChipRow(titles: DqData.personMetrics.map(\.1),
                        selection: Binding(
                            get: { DqData.personMetrics.firstIndex { $0.0 == personMetric } ?? 0 },
                            set: { personMetric = DqData.personMetrics[$0].0 }))
            } else if mode == 2 {
                ChipRow(titles: DqData.teamMetrics.map(\.1),
                        selection: Binding(
                            get: { DqData.teamMetrics.firstIndex { $0.0 == teamMetric } ?? 0 },
                            set: { teamMetric = DqData.teamMetrics[$0].0 }))
            }
            List {
                if staleNote && !section.isEmpty {
                    Text("刷新失败，显示的是缓存数据").font(.caption).foregroundStyle(.orange)
                }
                ForEach(section.stages) { st in
                    Section(st.title) {
                        ForEach(st.matches) { m in knockoutRow(m) }
                    }
                }
                ForEach(section.tables) { t in
                    Section(t.title.isEmpty ? "榜单" : t.title) { dqTable(t) }
                }
                if loading && section.isEmpty {
                    HStack { Spacer(); ProgressView(); Spacer() }
                } else if failed && section.isEmpty {
                    VStack(spacing: 8) {
                        Text("榜单加载失败").foregroundStyle(.secondary)
                        Button("重试") { Task { await load(force: true) } }
                    }.frame(maxWidth: .infinity).padding(.vertical, 12)
                } else if section.isEmpty {
                    Text("暂无数据").foregroundStyle(.secondary)
                }
            }.listStyle(.plain).refreshable { await load(force: true) }
        }.navigationTitle(embedded ? "" : "足球数据")
        .task { await load() }
        .onChange(of: compId) { _, _ in Task { await load() } }
        .onChange(of: mode) { _, _ in Task { await load() } }
        .onChange(of: personMetric) { _, _ in if mode == 1 { Task { await load() } } }
        .onChange(of: teamMetric) { _, _ in if mode == 2 { Task { await load() } } }
    }
    func knockoutRow(_ m: DqKnockout) -> some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                logoView(m.homeLogo, size: 24)
                Text(m.home).lineLimit(1)
                    .fontWeight(m.homeWin ? .bold : .regular)
                    .foregroundStyle(m.awayWin ? .secondary : .primary)
                if m.homeWin { Text("胜").font(.caption2.bold()).foregroundStyle(.red) }
            }.frame(maxWidth: .infinity, alignment: .leading)
            Text(m.score.isEmpty ? "VS" : m.score)
                .font(.headline.monospacedDigit()).frame(width: 96)
            HStack(spacing: 6) {
                if m.awayWin { Text("胜").font(.caption2.bold()).foregroundStyle(.red) }
                Text(m.away).lineLimit(1)
                    .fontWeight(m.awayWin ? .bold : .regular)
                    .foregroundStyle(m.homeWin ? .secondary : .primary)
                logoView(m.awayLogo, size: 24)
            }.frame(maxWidth: .infinity, alignment: .trailing)
        }.padding(.vertical, 2)
    }
    @ViewBuilder func logoView(_ urlStr: String, size: CGFloat) -> some View {
        if let u = URL(string: urlStr), !urlStr.isEmpty {
            RetryAsyncImage(url: u).frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: 4)).clipped()
        } else {
            Image(systemName: "shield").foregroundStyle(.secondary)
                .frame(width: size, height: size)
        }
    }
    /// 整表共用一个横滑容器 + 固定列宽（此前每行各自横滑，列根本对不齐）。
    func dqTable(_ t: DqTable) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                dqRow(cells: t.headers, headers: t.headers, header: true, logo: "", subLogo: "")
                    .background(Color.gray.opacity(0.12))
                ForEach(t.rows) { r in
                    dqRow(cells: r.cells, headers: t.headers, header: false, logo: r.logo, subLogo: r.subLogo)
                    Divider()
                }
            }
        }.listRowInsets(EdgeInsets(top: 0, leading: 8, bottom: 0, trailing: 8))
    }
    func colWidth(_ i: Int, _ header: String) -> CGFloat {
        if i == 0 { return 42 }
        if header == "球员" { return 150 }
        if header == "球队" || header == "队名" { return 140 }
        return 52
    }
    func dqRow(cells: [String], headers: [String], header: Bool, logo: String, subLogo: String) -> some View {
        HStack(spacing: 8) {
            ForEach(cells.indices, id: \.self) { i in
                let isName = i == 1
                // 球员榜第 3 列是球队（带队标）；积分榜第 3 列是场次，不带图标
                let isTeamCol = i == 2 && headers[safe: 2] == "球队" && headers.count > 3
                HStack(spacing: 6) {
                    if !header && isName { logoView(logo, size: 24) }
                    if !header && isTeamCol { logoView(subLogo, size: 20) }
                    Text(cells[i]).lineLimit(1)
                        .font(header ? .caption.bold() : .subheadline)
                        .frame(maxWidth: .infinity,
                               alignment: (isName || isTeamCol) ? .leading : .center)
                }.frame(width: colWidth(i, headers[safe: i] ?? "") + ((isName || isTeamCol) ? 30 : 0))
            }
        }.padding(.vertical, 6)
    }
    func load(force: Bool = false) async {
        loadGen += 1; let gen = loadGen
        let m = mode, c = compId, met = metric
        failed = false; staleNote = false
        if !force, let (cached, memHit) = DqData.cached(mode: m, compId: c, metric: met) {
            section = cached
            if memHit { loading = false; return }  // 内存缓存直接用，不重复请求
            // 磁盘缓存先显示，下面静默刷新覆盖
        } else if !force {
            section = DqSectionData()
        }
        loading = true
        let r = await DqData.fetch(mode: m, compId: c, metric: met)
        guard gen == loadGen else { return }  // 已切赛事/指标，丢弃过期结果防串台
        loading = false
        if r.failed {
            if section.isEmpty { failed = true } else { staleNote = true }
        } else {
            section = r.section
        }
    }
}

/// 联赛频道页（首页频道 path=league:<id>:<bizId>）：赛程 + 本联赛足球数据（嵌入）
struct LeagueChannelPage: View {
    let name: String; let compId: String; let bizId: String
    @State var seg = 0; @State var days: [MatchDay] = []; @State var loading = false
    @State var failed = false
    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $seg) {
                Text("赛程").tag(0); Text("积分榜").tag(1); Text("球员榜").tag(2); Text("球队榜").tag(3)
            }.pickerStyle(.segmented).padding(.horizontal).padding(.vertical, 6)
            if seg == 0 {
                List {
                    ForEach(days) { day in
                        Section(day.label) {
                            ForEach(day.matches) { m in
                                // 未开赛也可点进赛前详情（评分开赛后开放），不再无导航
                                NavigationLink { MatchDetailPage(match: m) } label: { matchRow(m) }
                            }
                        }
                    }
                    if loading { HStack { Spacer(); ProgressView(); Spacer() } }
                    else if failed {
                        VStack(spacing: 8) {
                            Text("赛程加载失败").foregroundStyle(.secondary)
                            Button("重试") { Task { await load() } }
                        }.frame(maxWidth: .infinity).padding(.vertical, 12)
                    } else if days.isEmpty {
                        Text("暂无\(name)赛程").foregroundStyle(.secondary)
                    }
                }.listStyle(.plain).refreshable { await load() }
            } else {
                FootballDataPage(initialCompId: compId, initialMode: seg - 1, embedded: true)
                    .id(seg)
            }
        }.task { await load() }
    }
    func matchRow(_ m: MatchItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(m.intro.isEmpty ? m.name : m.intro).font(.caption)
                    .foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                Text(m.statusDesc).font(.caption)
                    .foregroundStyle(m.statusDesc.contains("进行") ? .red : .secondary)
            }
            if let h = m.home, let a = m.away {
                HStack(spacing: 6) {
                    if let u = URL(string: h.logo), !h.logo.isEmpty {
                        RetryAsyncImage(url: u).frame(width: 22, height: 22).clipped() }
                    Text(h.name).lineLimit(1); Spacer()
                    Text("\(h.score) : \(a.score)").font(.headline.monospacedDigit())
                    Spacer(); Text(a.name).lineLimit(1)
                    if let u = URL(string: a.logo), !a.logo.isEmpty {
                        RetryAsyncImage(url: u).frame(width: 22, height: 22).clipped() }
                }
            } else { Text(m.name.isEmpty ? m.intro : m.name).lineLimit(2) }
            if !m.timeText.isEmpty {
                Text(m.timeText).font(.caption2).foregroundStyle(.secondary) }
        }.padding(.vertical, 2)
    }
    func load() async {
        loading = true; failed = false; defer { loading = false }
        if !bizId.isEmpty,
           let j = await fetchRaw(
               "https://match-api.hupu.com/1/8.2.10/matchallapi/bff/standard/getScheduleListByTagForH5?businessType=common&datasource=navigation&businessId=\(bizId)",
               referer: "https://bbs.hupu.com/") {
            let d = MatchParser.schedule(j)
            if !d.isEmpty { days = d; return }
        }
        // 无 businessId 联赛：虎扑国际足球聚合赛程 SSR 按联赛名过滤。
        // 过滤为空就显示空态，绝不回退全部国际足球赛程冒充本联赛。
        if let h = await fetchRaw("https://m.hupu.com/soccer/schedule",
                                  referer: "https://m.hupu.com/", mobile: true) {
            let all = MatchParser.soccerSchedule(h)
            days = all.compactMap { d -> MatchDay? in
                let ms = d.matches.filter { $0.intro.contains(name) || $0.name.contains(name) }
                return ms.isEmpty ? nil : MatchDay(id: d.id, label: d.label, matches: ms)
            }
        } else if days.isEmpty {
            failed = true
        }
    }
}
