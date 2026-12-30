import SwiftUI
import UIKit
import CryptoKit
import PhotosUI
import Network
import MediaPlayer
import AVKit

// P7 一次补全 25 项（对照安卓 1.209）：NBA数据/通用评分/消息中心/用户主页完整/
// 频道自定义/默认事项/投票/编辑删除/图片上传话题可见范围/私信图片链接/更新/
// 引导/主题/换图标/WiFi互传/崩溃日志/页码跳转筛选球队过滤/横滑平板/刷新率/
// 黑名单/榜单/表情附件/系统音量视频直链/关于子页。写端点按安卓实测契约，未真机验。

// MARK: - 通用 API
enum Api {
    static let desktopUA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/124.0 Safari/537.36"
    static func request(_ urlStr: String, cookie: String, referer: String,
                        method: String = "GET", body: Data? = nil,
                        contentType: String? = nil, mobile: Bool = false) async -> String? {
        guard let url = URL(string: urlStr) else { return nil }
        var req = URLRequest(url: url); req.timeoutInterval = 20; req.httpMethod = method
        req.setValue(mobile ? "Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 Chrome/124.0 Mobile Safari/537.36" : desktopUA,
                     forHTTPHeaderField: "User-Agent")
        req.setValue(referer, forHTTPHeaderField: "Referer")
        req.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")
        if !cookie.isEmpty { req.setValue(cookie, forHTTPHeaderField: "Cookie") }
        if let body { req.httpBody = body }
        if let contentType { req.setValue(contentType, forHTTPHeaderField: "Content-Type") }
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? true
        else { return nil }
        return String(data: data, encoding: .utf8)
    }
    static func spaceGet(_ path: String, cookie: String) async -> [String: Any] {
        guard let s = await request("https://bbs.hupu.com/pcmapi/pc/space/v1/\(path)",
                                    cookie: cookie, referer: "https://my.hupu.com/") else { return [:] }
        return J.parse(s)
    }
    static func spacePost(_ path: String, _ obj: [String: Any], cookie: String,
                          referer: String = "https://my.hupu.com/personalMessage") async -> [String: Any] {
        guard let d = try? JSONSerialization.data(withJSONObject: obj),
              let s = await request("https://bbs.hupu.com/pcmapi/pc/space/v1/\(path)", cookie: cookie,
                                    referer: referer, method: "POST", body: d,
                                    contentType: "application/json; charset=utf-8") else { return [:] }
        return J.parse(s)
    }
    static func bbsGet(_ path: String, cookie: String) async -> [String: Any] {
        guard let s = await request("https://bbs.hupu.com/pcmapi/pc/bbs/v1/\(path)",
                                    cookie: cookie, referer: "https://bbs.hupu.com/newpost") else { return [:] }
        return J.parse(s)
    }
    static func bbsPost(_ path: String, _ obj: [String: Any], cookie: String) async -> [String: Any] {
        guard let d = try? JSONSerialization.data(withJSONObject: obj),
              let s = await request("https://bbs.hupu.com/pcmapi/pc/bbs/v1/\(path)", cookie: cookie,
                                    referer: "https://bbs.hupu.com/newpost", method: "POST", body: d,
                                    contentType: "application/json; charset=utf-8") else { return [:] }
        return J.parse(s)
    }
    static func err(_ o: [String: Any], okCodes: [Int] = [1]) -> String? {
        if o.isEmpty { return "网络异常，请稍后再试" }
        if okCodes.contains(J.int(o, "code")) { return nil }
        let m = [J.str(o, "msg"), J.str(o, "message")].first { !$0.isEmpty }
        return m ?? "操作失败（code=\(J.int(o, "code"))）"
    }
    static func enc(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? s
    }
    static func relTime(_ sec: Int64) -> String {
        guard sec > 0 else { return "" }
        let f = RelativeDateTimeFormatter(); f.locale = Locale(identifier: "zh_CN")
        return f.localizedString(for: Date(timeIntervalSince1970: TimeInterval(sec)), relativeTo: Date())
    }
}

// MARK: - 偏好（未配置 ≠ 配置为空，照安卓语义）
struct ChannelItem: Codable, Identifiable, Hashable { var name: String; var path: String; var id: String { path } }
enum Prefs7 {
    static let d = UserDefaults.standard
    static func configured(_ k: String) -> Bool { d.object(forKey: k) != nil }
    static func channels(_ k: String) -> [ChannelItem]? {
        guard let data = d.data(forKey: k) else { return nil }
        return try? JSONDecoder().decode([ChannelItem].self, from: data)
    }
    static func setChannels(_ k: String, _ v: [ChannelItem]?) {
        if let v, let data = try? JSONEncoder().encode(v) { d.set(data, forKey: k) }
        else { d.removeObject(forKey: k) }
    }
    static func strings(_ k: String) -> [String]? { d.stringArray(forKey: k) }
    static func setStrings(_ k: String, _ v: [String]?) {
        if let v { d.set(v, forKey: k) } else { d.removeObject(forKey: k) }
    }
    /// 频道路径迁移：专区页路径（soccer/nba…）是置顶帖列表、点赞回复多为 0；
    /// 虎扑聚合源 all-*（安卓 BOARDS 口径，如国际足球 all-soccer）才是信息流计数。
    static func migrated(_ c: [ChannelItem]) -> [ChannelItem] {
        let map = ["soccer": "all-soccer", "nba": "all-nba", "cba": "all-cba",
                   "china-soccer": "all-csl", "lol": "all-lol", "game": "all-gg",
                   "sports": "all-sports", "movie": "all-ent", "gear": "all-gear"]
        return c.map { ChannelItem(name: $0.name, path: map[$0.path] ?? $0.path) }
    }
    static var homeChannels: [ChannelItem] {
        let def: [ChannelItem] = [.init(name: "推荐", path: "all-gambia"), .init(name: "步行街", path: "bxj"),
                                  .init(name: "NBA", path: "all-nba"), .init(name: "国际足球", path: "all-soccer")]
        guard let c = channels("homeChannelsV1") else { return def }
        return migrated(c)
    }
    static var hideHot: Bool { get { d.bool(forKey: "hideHotV1") } set { d.set(newValue, forKey: "hideHotV1") } }
    static var hideCommonScore: Bool { get { d.bool(forKey: "hideCommonScoreV1") } set { d.set(newValue, forKey: "hideCommonScoreV1") } }
    static let allScoreGames: [(String, String)] = [
        ("commonhotsports", "热门赛事"), ("lol", "英雄联盟"), ("nba", "NBA"), ("epl", "英超"),
        ("kog", "王者荣耀"), ("cba", "CBA"), ("soccer", "国际足球"), ("cs2", "CS2"),
        ("val", "无畏契约"), ("lpl", "LPL"), ("pubg", "绝地求生"), ("pubgmobile", "和平精英"),
        ("lck", "LCK"), ("worldcup", "世界杯"), ("tennis", "网球"), ("tabletennis", "乒乓球"),
        ("badminton", "羽毛球"), ("olympics", "奥运会"), ("wnba", "WNBA"), ("cuba", "CUBA"),
        // 足球联赛独立评分频道（赛程数据留评分页，首页联赛是新闻流）
        ("league-laliga", "西甲"), ("league-bundesliga", "德甲"), ("league-seriea", "意甲"),
        ("league-ligue1", "法甲"), ("league-ucl", "欧冠"), ("league-uel", "欧联"),
        ("league-csl", "中超"), ("league-euro", "欧洲杯")]
    static var scoreGames: [(String, String)] {
        guard let ids = strings("scoreGamesV1") else { return allScoreGames }
        let m = Dictionary(uniqueKeysWithValues: allScoreGames)
        let out = ids.compactMap { id in m[id].map { (id, $0) } }
        return out
    }
    static let allHotBoards: [ChannelItem] = [
        .init(name: "社区首页", path: ""), .init(name: "NBA", path: "all-nba"), .init(name: "CBA", path: "all-cba"),
        .init(name: "英雄联盟", path: "all-lol"), .init(name: "游戏", path: "all-gg"),
        .init(name: "国际足球", path: "all-soccer"), .init(name: "中国足球", path: "all-csl"),
        .init(name: "综合体育", path: "all-sports"), .init(name: "影视娱乐", path: "all-ent"),
        .init(name: "装备", path: "all-gear")]
    static var hotBoards: [ChannelItem] {
        guard let paths = strings("hotBoardsV1") else { return allHotBoards }
        let migratedPaths = migrated(paths.map { ChannelItem(name: "", path: $0) }).map(\.path)
        let out = allHotBoards.filter { migratedPaths.contains($0.path) }
        return out.isEmpty ? allHotBoards : out
    }
    static var zoneOrder: [String]? { strings("zoneCategoriesV1") }
    static func orderedCats(_ cats: [ZoneCategory]) -> [ZoneCategory] {
        guard let order = zoneOrder else { return cats }
        let picked = order.compactMap { id in cats.first { $0.cateId == id || $0.name == id } }
        return picked.isEmpty ? cats : picked
    }
    static var startTab: Int { min(3, max(0, d.integer(forKey: "startTabV1"))) }
    static var zoneSort: String { d.string(forKey: "zoneSortV1") ?? "" }
    static var scoreSort: String { d.string(forKey: "scoreSortV1") ?? "brightest" }
    static var commentKeywords: [String] {
        get { d.stringArray(forKey: "commentKeywordsV1") ?? [] }
        set { d.set(newValue, forKey: "commentKeywordsV1") }
    }
    static var blacklist: [[String: String]] {
        get { (d.array(forKey: "blacklistV1") as? [[String: String]]) ?? [] }
        set { d.set(newValue, forKey: "blacklistV1") }
    }
    static func isBlacklisted(name: String, euid: String = "") -> Bool {
        blacklist.contains { (!name.isEmpty && $0["name"] == name) || (!euid.isEmpty && $0["euid"] == euid) }
    }
}

// MARK: - 主题（8 套 + 动态近似，照安卓 Color.kt）
struct AccentTheme: Identifiable { var id: String; var label: String; var hex: UInt32
    var color: Color { Color(red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255,
                              blue: Double(hex & 255) / 255) } }
enum Themes {
    static let all: [AccentTheme] = [
        .init(id: "blue", label: "蓝", hex: 0x00639A), .init(id: "ios", label: "iOS蓝", hex: 0x0A84FF),
        .init(id: "teal", label: "墨绿", hex: 0x2E9E75), .init(id: "purple", label: "紫", hex: 0x8B6BE0),
        .init(id: "orange", label: "橙", hex: 0xF59E0B), .init(id: "red", label: "红", hex: 0xE5484D),
        .init(id: "cyan", label: "青", hex: 0x0891B2), .init(id: "gray", label: "灰", hex: 0x6B7280),
        .init(id: "dynamic", label: "动态", hex: 0x0A84FF)]
    static var current: AccentTheme {
        let id = UserDefaults.standard.string(forKey: "colorThemeV1") ?? "blue"
        return all.first { $0.id == id } ?? all[0]
    }
}

// MARK: - 崩溃日志（开关默认关、marker 异常终止检测、查看/清除/导出）
enum CrashLog {
    static var enabled: Bool { UserDefaults.standard.bool(forKey: "crashLogEnabledV1") }
    static var file: URL { FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("huzai_crash_last.txt") }
    static func install() {
        guard enabled else { return }
        let d = UserDefaults.standard
        if d.bool(forKey: "crashMarkerV1") {
            append("检测到上次异常终止（marker 未清除）\(Date())\n")
        }
        d.set(true, forKey: "crashMarkerV1")
        NSSetUncaughtExceptionHandler { ex in
            CrashLog.append("未捕获异常 \(ex.name.rawValue): \(ex.reason ?? "")\n" +
                            ex.callStackSymbols.joined(separator: "\n") + "\n")
        }
    }
    static func markCleanExit() { UserDefaults.standard.set(false, forKey: "crashMarkerV1") }
    static func append(_ s: String) {
        guard enabled else { return }
        let old = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        try? (old + s).write(to: file, atomically: true, encoding: .utf8)
    }
    static var text: String { (try? String(contentsOf: file, encoding: .utf8)) ?? "" }
    static func clear() { try? FileManager.default.removeItem(at: file) }
}
struct CrashLogPage: View {
    @AppStorage("crashLogEnabledV1") var enabled = false
    @State var text = CrashLog.text; @State var confirmClear = false
    var body: some View {
        List {
            Section { Toggle("记录崩溃日志（仅本机，不上传）", isOn: $enabled)
                .onChange(of: enabled) { _, v in if v { CrashLog.install() } } }
            Section("日志") {
                if text.isEmpty { Text("暂无日志").foregroundStyle(.secondary) }
                else { Text(text).font(.caption.monospaced()).textSelection(.enabled) }
            }
            Section {
                ShareLink(item: CrashLog.file) { Label("导出日志", systemImage: "square.and.arrow.up") }
                Button("清除日志", role: .destructive) { confirmClear = true }
            }
        }.navigationTitle("崩溃日志")
        .confirmationDialog("清除全部崩溃日志？", isPresented: $confirmClear) {
            Button("清除", role: .destructive) { CrashLog.clear(); text = "" }
        }
    }
}

// MARK: - 检查更新（version.json 双源、忽略版本、10 分钟去重）
struct UpdateInfo { var code: Int; var name: String; var url: String; var changelog: String; var force: Bool }
enum UpdateChecker {
    static let currentCode = 219 // 对照上游安卓 versionCode，避免误报；iOS 版号独立
    static func check(force: Bool = false) async -> UpdateInfo? {
        let d = UserDefaults.standard
        if !force, Date().timeIntervalSince1970 - d.double(forKey: "lastUpdateCheckV1") < 600 { return nil }
        d.set(Date().timeIntervalSince1970, forKey: "lastUpdateCheckV1")
        for url in ["https://raw.githubusercontent.com/Kanezikiiu/Huzai/main/version.json",
                    "https://cdn.jsdelivr.net/gh/Kanezikiiu/Huzai@main/version.json"] {
            guard let s = await Api.request(url, cookie: "", referer: "https://github.com/") else { continue }
            let o = J.parse(s); let code = J.int(o, "versionCode"); let name = J.str(o, "versionName")
            guard code > 0, !name.isEmpty else { continue }
            guard code > currentCode else { return nil }
            let info = UpdateInfo(code: code, name: name,
                                  url: [J.str(o, "apkUrl"), J.str(o, "releaseUrl")].first { !$0.isEmpty } ?? "",
                                  changelog: J.str(o, "changelog"), force: J.bool(o, "forceUpdate"))
            if !force && !info.force && d.integer(forKey: "ignoredUpdateCodeV1") == code { return nil }
            return info
        }
        return nil
    }
}
struct UpdateCheckRow: View {
    @State var msg = ""; @State var info: UpdateInfo?; @State var busy = false
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button(busy ? "检查中…" : "检查更新") { Task { await run() } }.disabled(busy)
            if let info {
                Text("发现新版 v\(info.name)\n\(info.changelog)").font(.caption)
                HStack {
                    if let u = URL(string: info.url), !info.url.isEmpty { Link("去下载", destination: u) }
                    Button("忽略此版本") {
                        UserDefaults.standard.set(info.code, forKey: "ignoredUpdateCodeV1"); self.info = nil
                    }
                }.font(.caption)
            } else if !msg.isEmpty { Text(msg).font(.caption).foregroundStyle(.secondary) }
        }
    }
    func run() async {
        busy = true; defer { busy = false }
        let start = Date()
        info = await UpdateChecker.check(force: true)
        let elapsed = Date().timeIntervalSince(start)
        if elapsed < 0.7 { try? await Task.sleep(nanoseconds: UInt64((0.7 - elapsed) * 1e9)) }
        msg = info == nil ? "已是最新版（或检查失败）" : ""
    }
}

// MARK: - 图片上传（HSS 三步链，照安卓 HupuAccount.uploadReplyImage）
enum ImageUpload {
    static func upload(data: Data, ext: String, width: Int, height: Int, cookie: String) async -> String? {
        let hash = Insecure.MD5.hash(data: data).map { String(format: "%02x", $0) }.joined()
        var fields: [(String, String)] = [("action", "1"), ("appId", "sHCGmnf6Q22giqt5BD8dvZY8lB4="),
            ("fileHash", hash), ("module", "reply-oss"), ("path", "/reply"),
            ("timestamp", String(Int64(Date().timeIntervalSince1970 * 1000)))]
        if ["jpeg", "png", "gif", "webp"].contains(ext) { fields.append(("extension", ext)) }
        let signStr = fields.sorted { $0.0 < $1.0 }.map { "\($0.0)=\($0.1)" }.joined(separator: "&")
        let mac = HMAC<Insecure.SHA1>.authenticationCode(
            for: Data(signStr.utf8), using: SymmetricKey(data: Data("tsB7gwSsXPo9UTtSYFcPdtfckis=".utf8)))
        let sign = Data(mac).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
        var q = fields.map { "\($0.0)=\(Api.enc($0.1))" }.joined(separator: "&")
        if width > 0 { q += "&width=\(width)&height=\(height)" }
        q += "&hss_sign=\(Api.enc(sign))"
        guard let s = await Api.request("https://hss.hupu.com/kaleido/hss/app/file/credentials?\(q)",
                                        cookie: cookie, referer: "https://bbs.hupu.com/") else { return nil }
        let root = J.parse(s); let d = J.dict(root["data"])
        if J.str(d, "status") != "processing" {
            let src = J.str(d, "fileSrc"); return src.isEmpty ? nil : src
        }
        let bucket = J.str(d, "bucket"), region = J.str(d, "region"), key = J.str(d, "objectKey")
        let token = J.str(d, "token"), ak = J.str(d, "accessKey"), sk = J.str(d, "secretKey")
        guard !bucket.isEmpty, !key.isEmpty,
              let putURL = URL(string: "https://\(bucket).\(region).aliyuncs.com/\(key)") else { return nil }
        let fmt = DateFormatter(); fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.timeZone = TimeZone(secondsFromGMT: 0); fmt.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
        let date = fmt.string(from: Date())
        let ctype = "image/\(ext)"
        let ossSignStr = "PUT\n\n\(ctype)\n\(date)\nx-oss-security-token:\(token)\n/\(bucket)/\(key)"
        let ossMac = HMAC<Insecure.SHA1>.authenticationCode(
            for: Data(ossSignStr.utf8), using: SymmetricKey(data: Data(sk.utf8)))
        var req = URLRequest(url: putURL); req.httpMethod = "PUT"; req.httpBody = data
        req.timeoutInterval = 60
        req.setValue(ctype, forHTTPHeaderField: "Content-Type")
        req.setValue(date, forHTTPHeaderField: "Date")
        req.setValue(token, forHTTPHeaderField: "x-oss-security-token")
        req.setValue("OSS \(ak):\(Data(ossMac).base64EncodedString())", forHTTPHeaderField: "Authorization")
        guard let (_, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? false
        else { return nil }
        guard let s2 = await Api.request("https://hss.hupu.com/kaleido/hss/uploadStatus", cookie: cookie,
                                         referer: "https://bbs.hupu.com/", method: "POST",
                                         body: try? JSONSerialization.data(withJSONObject: ["fileHash": hash]),
                                         contentType: "application/json") else { return nil }
        let d2 = J.dict(J.parse(s2)["data"])
        let src = [J.str(d2, "fileSrc"), J.str(J.dict(d2["data"]), "fileSrc")].first { !$0.isEmpty }
        return src
    }
    static func uploadPhoto(_ item: PhotosPickerItem, cookie: String) async -> String? {
        guard let data = try? await item.loadTransferable(type: Data.self) else { return nil }
        var ext = "jpeg"; var w = 0, h = 0; var payload = data
        if let img = UIImage(data: data) {
            w = Int(img.size.width * img.scale); h = Int(img.size.height * img.scale)
            if data.count > 3_000_000, let jpg = img.jpegData(compressionQuality: 0.8) { payload = jpg }
            else if data.prefix(4) == Data([0x89, 0x50, 0x4E, 0x47]) { ext = "png" }
            else if data.prefix(3) == Data([0x47, 0x49, 0x46]) { ext = "gif" }
        }
        return await upload(data: payload, ext: ext, width: w, height: h, cookie: cookie)
    }
}

// MARK: - 投票参与
struct VoteOption: Identifiable { var sort: Int; var content: String; var count: Int; var id: Int { sort } }
struct VoteState { var voteId: Int; var title: String; var options: [VoteOption]
    var total: Int; var limit: Int; var canVote: Bool; var ended: Bool; var mine: [Int] }
enum VoteApi {
    static func parse(_ o: [String: Any]) -> VoteState? {
        guard [1, 200].contains(J.int(o, "code")) else { return nil }
        let d = J.dict(o["data"]); let vid = J.int(d, "voteId"); guard vid > 0 else { return nil }
        let opts = J.arr(d["voteDetailList"]).enumerated().map { i, o0 in
            let x = J.dict(o0)
            return VoteOption(sort: J.int(x, "sort") == 0 ? i + 1 : J.int(x, "sort"),
                              content: J.str(x, "content"), count: J.int(x, "optionVoteCount"))
        }
        return .init(voteId: vid, title: J.str(d, "title"), options: opts,
                     total: J.int(d, "voteCount") == 0 ? opts.reduce(0) { $0 + $1.count } : J.int(d, "voteCount"),
                     limit: max(1, J.int(d, "userOptionLimit") == 0 ? 1 : J.int(d, "userOptionLimit")),
                     canVote: J.bool(d, "canVote"), ended: J.bool(d, "end"),
                     mine: J.arr(d["userVoteRecordList"]).compactMap { ($0 as? NSNumber)?.intValue })
    }
    static func fetch(_ voteId: Int, cookie: String) async -> VoteState? {
        guard let s = await Api.request(
            "https://bbs.mobileapi.hupu.com/3/8.0.80/bbsintapi/vote/v1/getVoteInfo?voteId=\(voteId)",
            cookie: cookie, referer: "https://bbs.hupu.com/") else { return nil }
        return parse(J.parse(s))
    }
    static func voteId(from html: String) -> Int? {
        for pat in ["\\[vote\\](\\d+)\\[/vote\\]", "voteId[\"\\\\: ]+(\\d+)", "data-vote-id=\"(\\d+)\""] {
            if let r = try? NSRegularExpression(pattern: pat),
               let m = r.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
               let g = Range(m.range(at: 1), in: html), let v = Int(html[g]), v > 0 { return v }
        }
        return nil
    }
}
struct VoteView: View {
    let voteId: Int; @EnvironmentObject var store: Store
    @State var state: VoteState?; @State var selected: Set<Int> = []; @State var msg = ""; @State var busy = false
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let st = state {
                Text(st.title.isEmpty ? "投票" : st.title).font(.subheadline.bold())
                Text("\(st.total) 票\(st.limit > 1 ? " · 最多选 \(st.limit) 项" : "")\(st.ended ? " · 已结束" : "")")
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(st.options) { o in
                    Button { toggle(o.sort, st) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Image(systemName: (selected.contains(o.sort) || st.mine.contains(o.sort))
                                      ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(st.mine.contains(o.sort) ? .red : .secondary)
                                Text(o.content).foregroundStyle(.primary); Spacer()
                                Text("\(o.count) 票").font(.caption).foregroundStyle(.secondary)
                            }
                            GeometryReader { g in
                                Capsule().fill(Color.red.opacity(0.6))
                                    .frame(width: st.total > 0 ? g.size.width * CGFloat(o.count) / CGFloat(st.total) : 0)
                            }.frame(height: 6)
                        }.padding(8).background(Color.gray.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                    }.buttonStyle(.plain).disabled(!st.canVote || busy)
                }
                if st.canVote {
                    Button(busy ? "提交中…" : "投票") { Task { await submit(st) } }
                        .buttonStyle(.borderedProminent).disabled(busy || selected.isEmpty)
                }
                if !msg.isEmpty { Text(msg).font(.caption).foregroundStyle(.secondary) }
            } else {
                HStack { ProgressView().controlSize(.small); Text("加载投票…").font(.caption) }
            }
        }.task { state = await VoteApi.fetch(voteId, cookie: store.cookie) }
    }
    func toggle(_ sort: Int, _ st: VoteState) {
        if st.limit <= 1 { selected = [sort]; return }
        if selected.contains(sort) { selected.remove(sort) }
        else if selected.count < st.limit { selected.insert(sort) }
    }
    func submit(_ st: VoteState) async {
        guard store.loggedIn else { msg = "请先在「我的」页登录"; return }
        busy = true; defer { busy = false }
        let o = await Api.bbsPost("vote", ["voteId": st.voteId, "sortList": selected.sorted()],
                                  cookie: store.cookie)
        if let e = Api.err(o, okCodes: [1, 200]) {
            msg = J.str(o, "internalCode") == "PC090004" ? "你已经投过票了" : e
            state = await VoteApi.fetch(voteId, cookie: store.cookie)
        } else {
            state = VoteApi.parse(o) ?? state; msg = "已投票"
        }
    }
}

// MARK: - 编辑/删除自己的帖子
struct EditThreadPage: View {
    let tid: String; @EnvironmentObject var store: Store; @Environment(\.dismiss) var dismiss
    @State var title = ""; @State var content = ""; @State var msg = ""; @State var loaded = false
    @State var visible = "ALL_SEE"; @State var topicId = 0; @State var zoneId = 0
    var body: some View {
        Form {
            Section("标题") { TextField("标题", text: $title) }
            Section("正文（HTML）") { TextEditor(text: $content).frame(minHeight: 200) }
            Section("可见范围") {
                Picker("可见范围", selection: $visible) {
                    Text("公开可见").tag("ALL_SEE"); Text("仅自己可见").tag("SELF_SEE")
                }
            }
            Section {
                Button("保存编辑") { Task { await save() } }.disabled(!loaded)
                if !msg.isEmpty { Text(msg).font(.caption) }
            }
        }.navigationTitle("编辑帖子").task { await load() }
    }
    func load() async {
        let o = await Api.bbsGet("preCheckEdit?topicId=0&tid=\(tid)", cookie: store.cookie)
        if let e = Api.err(o) { msg = e; return }
        let d = J.dict(o["data"])
        if o["data"] != nil && !J.bool(d, "editFlag") && d["editFlag"] != nil {
            msg = J.str(d, "editMsg").isEmpty ? "该帖不可编辑" : J.str(d, "editMsg"); return
        }
        title = J.str(d, "title"); content = J.str(d, "content")
        visible = J.str(d, "visibleRange").isEmpty ? "ALL_SEE" : J.str(d, "visibleRange")
        topicId = J.int(J.dict(d["topic"]), "topicId"); zoneId = J.int(d, "zoneId")
        loaded = true
    }
    func save() async {
        var body: [String: Any] = ["tid": tid, "title": title, "content": content,
                                   "zoneId": zoneId, "creationType": "NORMAL",
                                   "visibleRange": visible, "containsAi": 0]
        if topicId > 0 { body["topicId"] = topicId }
        let o = await Api.bbsPost("editThread?tid=\(tid)", body, cookie: store.cookie)
        if let e = Api.err(o) { msg = e } else { msg = "已保存"; dismiss() }
    }
}

// MARK: - 消息中心（提到/评论/亮了 + 私信列表 + 角标）
struct Notice: Identifiable { var id: String; var user: String; var avatar: String
    var content: String; var threadTitle: String; var tid: String; var time: String; var extra: String }
enum MsgBadge {
    static var counts: [Int] {
        get { UserDefaults.standard.array(forKey: "msgBadgeV1") as? [Int] ?? [0, 0, 0, 0] }
        set { UserDefaults.standard.set(newValue, forKey: "msgBadgeV1") }
    }
    static var total: Int { counts.reduce(0, +) }
    static func refresh(cookie: String) async {
        guard !cookie.isEmpty else { return }
        var c = [0, 0, 0, 0]
        if let html = await Api.request("https://my.hupu.com/message?tabKey=1",
                                        cookie: cookie, referer: "https://my.hupu.com/"),
           let r = try? NSRegularExpression(pattern: "\"msg_type\":(\\d+),\"unread_count\":(\\d+)") {
            for m in r.matches(in: html, range: NSRange(html.startIndex..., in: html)) {
                if let a = Range(m.range(at: 1), in: html), let b = Range(m.range(at: 2), in: html),
                   let t = Int(html[a]), let n = Int(html[b]), (1...3).contains(t) { c[t - 1] = n }
            }
        }
        let pm = await Api.spacePost("pm/getPmList",
                                     ["unreadList": 0, "page": ["pageNum": 1, "pageSize": 50]], cookie: cookie)
        c[3] = J.arr(J.dict(pm["data"])["dataList"]).reduce(0) { $0 + J.int(J.dict($1), "unread") }
        counts = c
    }
}
struct MessageCenterPage: View {
    @EnvironmentObject var store: Store
    @State var counts = MsgBadge.counts
    let kinds = [(1, "提到我的", "at"), (2, "评论", "bubble.right.fill"), (3, "亮了/推荐", "hand.thumbsup.fill")]
    var body: some View {
        List {
            Section("通知") {
                ForEach(kinds, id: \.0) { k in
                    NavigationLink { NoticeListPage(kind: k.0, title: k.1) } label: {
                        HStack { Label(k.1, systemImage: k.2); Spacer()
                            if counts[safe: k.0 - 1] ?? 0 > 0 {
                                Text("\(counts[k.0 - 1])").font(.caption.bold()).foregroundStyle(.white)
                                    .padding(.horizontal, 7).padding(.vertical, 2)
                                    .background(Color.red, in: Capsule())
                            } }
                    }
                }
            }
            Section("私信") { PmListRows() }
        }.navigationTitle("消息")
        .overlay { if !store.loggedIn { ContentUnavailableView("请先登录", systemImage: "envelope") } }
        .task { await MsgBadge.refresh(cookie: store.cookie); counts = MsgBadge.counts }
        .refreshable { await MsgBadge.refresh(cookie: store.cookie); counts = MsgBadge.counts }
    }
}
struct NoticeListPage: View {
    let kind: Int; let title: String
    @EnvironmentObject var store: Store
    @State var items: [Notice] = []; @State var pageStr = ""; @State var hasNext = false
    @State var loading = true
    var endpoint: String {
        switch kind {
        case 1: return "getMentionedRemindList?plate=2&pageStr="
        case 2: return "getReplyRemindList?plat=2&pageStr="
        default: return "getLightRemindList?plat=2&pageStr="
        }
    }
    var body: some View {
        List {
            ForEach(items) { n in
                NavigationLink {
                    ThreadPage(t: .init(id: n.tid, title: n.threadTitle, author: n.user, replies: 0,
                                        lights: 0, image: nil, zone: "", time: n.time, euid: ""))
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            if let u = URL(string: n.avatar), !n.avatar.isEmpty {
                                RetryAsyncImage(url: u).frame(width: 28, height: 28).clipShape(Circle()).clipped()
                            }
                            Text(n.user).bold(); Spacer()
                            Text(n.time).font(.caption2).foregroundStyle(.secondary)
                        }
                        if !n.content.isEmpty { Text(Parser.strip(n.content)).lineLimit(3) }
                        if !n.threadTitle.isEmpty {
                            Text(n.threadTitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        if !n.extra.isEmpty { Text(n.extra).font(.caption).foregroundStyle(.red) }
                    }
                }
            }
            if hasNext { Button("加载更多") { Task { await load(more: true) } } }
            if loading { HStack { Spacer(); ProgressView(); Spacer() } }
        }.listStyle(.plain).navigationTitle(title)
        .overlay { if !loading && items.isEmpty { ContentUnavailableView("暂无通知", systemImage: "bell") } }
        .refreshable { await load(more: false) }.task { await load(more: false) }
    }
    func load(more: Bool) async {
        loading = true; defer { loading = false }
        let o = await Api.spaceGet(endpoint + Api.enc(more ? pageStr : ""), cookie: store.cookie)
        let d = J.dict(o["data"])
        var out: [Notice] = []
        for key in ["newList", "hisList"] {
            for o0 in J.arr(d[key]) {
                let x = J.dict(o0)
                if kind == 3 {
                    let post = J.dict(x["post"]); let url = J.str(x, "url")
                    var tid = J.str(post, "tid")
                    if tid.isEmpty, let r = try? NSRegularExpression(pattern: "(\\d+)\\.html"),
                       let m = r.firstMatch(in: url, range: NSRange(url.startIndex..., in: url)),
                       let g = Range(m.range(at: 1), in: url) { tid = String(url[g]) }
                    guard !tid.isEmpty else { continue }
                    out.append(.init(id: tid + J.str(post, "pid") + String(out.count),
                                     user: J.str(post, "username"), avatar: J.str(post, "header"),
                                     content: J.str(post, "content"), threadTitle: J.str(x, "title"),
                                     tid: tid, time: Api.relTime(J.long(x, "lastTime")),
                                     extra: "点亮 \(max(J.int(x, "lightNum"), J.int(x, "number")))"))
                } else {
                    let tid = J.str(x, "tid"); guard !tid.isEmpty else { continue }
                    out.append(.init(id: tid + J.str(x, "pid") + String(out.count),
                                     user: J.str(x, "username"), avatar: J.str(x, "headerUrl"),
                                     content: J.str(x, "postContent"), threadTitle: J.str(x, "threadTitle"),
                                     tid: tid, time: J.str(x, "publishTime"), extra: ""))
                }
            }
        }
        items = more ? items + out : out
        pageStr = J.str(d, "pageStr"); hasNext = J.bool(d, "hasNextPage")
    }
}
struct PmConv: Identifiable { var id: String; var puid: String; var name: String
    var avatar: String; var preview: String; var unread: Int; var time: String }
struct PmListRows: View {
    @EnvironmentObject var store: Store
    @State var items: [PmConv] = []; @State var loading = true
    var body: some View {
        Group {
            ForEach(items) { c in
                NavigationLink { PmChatPage(puid: c.puid, title: c.name) } label: {
                    HStack(spacing: 10) {
                        if let u = URL(string: c.avatar), !c.avatar.isEmpty {
                            RetryAsyncImage(url: u).frame(width: 40, height: 40).clipShape(Circle()).clipped()
                        } else { Image(systemName: "person.crop.circle.fill").font(.largeTitle) }
                        VStack(alignment: .leading, spacing: 3) {
                            Text(c.name).bold()
                            Text(Parser.strip(c.preview)).font(.caption)
                                .foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        if c.unread > 0 {
                            Text("\(c.unread)").font(.caption.bold()).foregroundStyle(.white)
                                .padding(.horizontal, 7).padding(.vertical, 2)
                                .background(Color.red, in: Capsule())
                        }
                    }
                }
            }
            if loading { HStack { Spacer(); ProgressView(); Spacer() } }
            else if items.isEmpty { Text(store.loggedIn ? "暂无私信" : "登录后查看私信")
                .foregroundStyle(.secondary) }
        }.task { await load() }
    }
    func load() async {
        loading = true; defer { loading = false }
        guard store.loggedIn else { return }
        let o = await Api.spacePost("pm/getPmList",
                                    ["unreadList": 0, "page": ["pageNum": 1, "pageSize": 20]],
                                    cookie: store.cookie)
        items = J.arr(J.dict(o["data"])["dataList"]).map { o0 in
            let x = J.dict(o0)
            return .init(id: J.str(x, "sid").isEmpty ? J.str(x, "puid") : J.str(x, "sid"),
                         puid: J.str(x, "puid"), name: J.str(x, "nickName"),
                         avatar: J.str(x, "headerPic"), preview: J.str(x, "content"),
                         unread: J.int(x, "unread"), time: J.str(x, "lastTime"))
        }
    }
}
struct PmMsg: Identifiable { var id: String; var mine: Bool; var content: String; var time: String }
struct PmChatPage: View {
    let puid: String; let title: String
    @EnvironmentObject var store: Store
    @State var msgs: [PmMsg] = []; @State var text = ""; @State var msg = ""
    @State var photo: PhotosPickerItem?; @State var sending = false
    var body: some View {
        VStack(spacing: 0) {
            List {
                ForEach(msgs) { m in
                    HStack {
                        if m.mine { Spacer() }
                        VStack(alignment: m.mine ? .trailing : .leading, spacing: 4) {
                            if let img = imgURL(m.content) {
                                RetryAsyncImage(url: img).frame(maxWidth: 220, maxHeight: 220)
                                    .clipShape(RoundedRectangle(cornerRadius: 10)).clipped()
                            }
                            let plain = Parser.strip(m.content)
                            if !plain.isEmpty {
                                Text(linked(plain)).padding(10)
                                    .background(m.mine ? Color.red.opacity(0.15) : Color.gray.opacity(0.12),
                                                in: RoundedRectangle(cornerRadius: 12))
                            }
                            if !m.time.isEmpty { Text(m.time).font(.caption2).foregroundStyle(.secondary) }
                        }
                        if !m.mine { Spacer() }
                    }.listRowSeparator(.hidden)
                }
                if !msg.isEmpty { Text(msg).font(.caption).foregroundStyle(.secondary) }
            }.listStyle(.plain)
            HStack(spacing: 8) {
                PhotosPicker(selection: $photo, matching: .images) {
                    Image(systemName: "photo").font(.title3)
                }.disabled(!store.loggedIn || sending)
                TextField(store.loggedIn ? "发私信…" : "登录后发私信", text: $text)
                    .textFieldStyle(.roundedBorder)
                Button("发送") { Task { await send(text) } }
                    .disabled(!store.loggedIn || text.isEmpty || sending)
            }.padding(8).huzaiGlass(interactive: false).padding(.horizontal, 8).padding(.bottom, 4)
        }.navigationTitle(title).navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .onChange(of: photo) { _, item in
            guard let item else { return }
            Task {
                sending = true
                if let url = await ImageUpload.uploadPhoto(item, cookie: store.cookie) {
                    await send("<img src=\"\(url)\"/>")
                } else { msg = "图片上传失败" }
                sending = false; photo = nil
            }
        }
    }
    func imgURL(_ s: String) -> URL? {
        guard let r = try? NSRegularExpression(pattern: "<img[^>]+src=\"([^\"]+)\""),
              let m = r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)),
              let g = Range(m.range(at: 1), in: s) else { return nil }
        return URL(string: String(s[g]))
    }
    func linked(_ s: String) -> AttributedString {
        var a = AttributedString(s)
        if let r = try? NSRegularExpression(pattern: "https?://[^\\s]+|bbs\\.hupu\\.com/(\\d+)\\.html") {
            for m in r.matches(in: s, range: NSRange(s.startIndex..., in: s)) {
                guard let g = Range(m.range, in: s), let ar = a.range(of: String(s[g])) else { continue }
                let raw = String(s[g])
                let urlStr = raw.hasPrefix("http") ? raw : "https://\(raw)"
                if let u = URL(string: urlStr) { a[ar].link = u; a[ar].foregroundColor = .blue }
            }
        }
        return a
    }
    func load() async {
        guard store.loggedIn, let pid = Int64(puid) else { return }
        let o = await Api.spacePost("pm/getPmDetail",
                                    ["fromPuid": pid, "page": ["pageNum": 1, "pageSize": 20]],
                                    cookie: store.cookie)
        let d = J.dict(o["data"]); let me = J.str(d, "loginPuid")
        msgs = J.arr(d["pmDetailList"]).map { o0 in
            let x = J.dict(o0)
            return .init(id: J.str(x, "pmid"), mine: J.str(x, "puid") == me,
                         content: J.str(x, "content"), time: J.str(x, "createTime"))
        }.reversed()
    }
    func send(_ content: String) async {
        guard let pid = Int64(puid) else { msg = "对方 id 无效"; return }
        sending = true; defer { sending = false }
        let o = await Api.spacePost("sendPm",
                                    ["content": content, "puid": pid, "deviceId": "", "allowLink": "1"],
                                    cookie: store.cookie)
        if let e = Api.err(o) { msg = e }
        else { text = ""; msg = ""; await load() }
    }
}

// MARK: - 用户主页完整版（资料卡 + 发帖/回帖/推荐/收藏/关注/粉丝）
struct UserProfileFullPage: View {
    let euidIn: String; let nameIn: String
    @EnvironmentObject var store: Store
    @State var euid = ""; @State var info: [String: Any] = [:]
    @State var tab = 0; @State var threads: [ThreadItem] = []
    @State var replies: [Notice] = []; @State var users: [PmConv] = []
    @State var loading = true; @State var msg = ""; @State var followed = false
    @State var page = 1; @State var maxTime = "0"; @State var isSelf = false
    let tabs = ["发帖", "回帖", "推荐", "收藏", "关注", "粉丝"]
    var name: String { [J.str(info, "nickname"), nameIn].first { !$0.isEmpty } ?? "虎扑JR" }
    var body: some View {
        List {
            Section {
                HStack(spacing: 12) {
                    if let u = URL(string: J.str(info, "header")), !J.str(info, "header").isEmpty {
                        RetryAsyncImage(url: u).frame(width: 64, height: 64).clipShape(Circle()).clipped()
                    } else { Image(systemName: "person.crop.circle.fill").font(.system(size: 56)) }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(name).font(.title3.bold())
                        HStack(spacing: 8) {
                            if !J.str(info, "bbsUserLevelDesc").isEmpty {
                                Text(J.str(info, "bbsUserLevelDesc")).font(.caption)
                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(Color.red.opacity(0.12), in: Capsule())
                            }
                            Text([J.str(info, "location_str"), J.str(info, "location")]
                                .first { !$0.isEmpty } ?? "").font(.caption).foregroundStyle(.secondary)
                        }
                        Text("注册 \(J.str(info, "reg_time_str")) · 声望 \(J.str(J.dict(info["reputation"]), "value"))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                HStack(spacing: 16) {
                    stat("关注", J.int(info, "follow_count")); stat("粉丝", J.int(info, "be_follow_count"))
                    stat("被亮", J.int(info, "be_light_count")); stat("被推荐", J.int(info, "be_recommend_count"))
                    stat("发帖", J.int(info, "bbs_post_count")); stat("回帖", J.int(info, "bbs_msg_count"))
                }
                if !isSelf {
                    HStack {
                        Button(followed ? "已关注" : "关注") { Task { await follow() } }
                            .buttonStyle(.borderedProminent)
                        NavigationLink { PmChatPage(puid: J.str(info, "puid"), title: name) } label: {
                            Label("私信", systemImage: "envelope")
                        }.buttonStyle(.bordered)
                        Button(Prefs7.isBlacklisted(name: name, euid: euid) ? "取消拉黑" : "拉黑",
                               role: .destructive) { toggleBlacklist() }.buttonStyle(.bordered)
                    }
                }
                if !msg.isEmpty { Text(msg).font(.caption).foregroundStyle(.secondary) }
            }
            Section {
                ChipRow(titles: tabs, selection: $tab)
                    .onChange(of: tab) { _, _ in Task { await loadTab(reset: true) } }
            }
            if tab == 1 {
                ForEach(replies) { r in
                    NavigationLink {
                        ThreadPage(t: .init(id: r.tid, title: r.threadTitle, author: name, replies: 0,
                                            lights: 0, image: nil, zone: "", time: r.time, euid: euid))
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(Parser.strip(r.content)).lineLimit(3)
                            HStack { Text(r.threadTitle).lineLimit(1); Spacer(); Text(r.extra) }
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            } else if tab >= 4 {
                ForEach(users) { u in
                    NavigationLink { UserProfileFullPage(euidIn: u.puid, nameIn: u.name) } label: {
                        HStack(spacing: 10) {
                            if let url = URL(string: u.avatar), !u.avatar.isEmpty {
                                RetryAsyncImage(url: url).frame(width: 40, height: 40)
                                    .clipShape(Circle()).clipped()
                            }
                            VStack(alignment: .leading) {
                                Text(u.name).bold()
                                Text(u.preview).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            } else {
                ForEach(threads) { t in NavigationLink { ThreadPage(t: t) } label: { ThreadRow(t: t) } }
            }
            if loading { HStack { Spacer(); ProgressView(); Spacer() } }
            else { Button("加载更多") { Task { await loadTab(reset: false) } } }
        }.navigationTitle("用户主页").navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }
    func stat(_ label: String, _ v: Int) -> some View {
        VStack(spacing: 2) { Text("\(v)").bold(); Text(label).font(.caption2).foregroundStyle(.secondary) }
    }
    func toggleBlacklist() {
        var list = Prefs7.blacklist
        if Prefs7.isBlacklisted(name: name, euid: euid) {
            list.removeAll { $0["name"] == name || $0["euid"] == euid }; msg = "已取消拉黑"
        } else {
            list.append(["name": name, "euid": euid, "puid": J.str(info, "puid")]); msg = "已拉黑（本地）"
            var authors = PrefsFilter.blockedAuthors
            if !authors.contains(name) { authors.append(name); PrefsFilter.blockedAuthors = authors }
        }
        Prefs7.blacklist = list
    }
    func load() async {
        loading = true; defer { loading = false }
        euid = euidIn
        if euid.isEmpty {
            let o = await Api.spaceGet("getReddot", cookie: store.cookie)
            euid = J.str(J.dict(o["data"]), "euid")
            if euid.isEmpty { msg = store.loggedIn ? "未取到我的资料" : "请先登录"; return }
        }
        let o = await Api.spaceGet("getUserInfo?euid=\(Api.enc(euid))", cookie: store.cookie)
        info = J.dict(o["data"])
        isSelf = J.bool(info, "is_self")
        if info.isEmpty, let h = await store.fetch("https://m.hupu.com/user/\(euid)", mobile: true),
           let root = Parser.nextData(h) as? [String: Any] {
            info = J.dict(J.dict(J.dict(root["props"])["pageProps"])["userInfoData"])
        }
        await loadTab(reset: true)
    }
    func threadItems(_ arr: [Any]) -> [ThreadItem] {
        arr.map { o0 in
            let x = J.dict(o0)
            let pic = J.str(J.dict(J.arr(x["picInfos"]).first), "url")
            return .init(id: J.str(x, "tid"), title: Parser.strip(J.str(x, "title")), author: name,
                         replies: J.int(x, "replies"), lights: J.int(x, "recommend_num"),
                         image: pic.isEmpty ? nil : pic,
                         zone: [J.str(x, "topic_name"), J.str(x, "forum_name")].first { !$0.isEmpty } ?? "",
                         time: Api.relTime(J.long(x, "create_time")), euid: euid)
        }.filter { !$0.id.isEmpty }
    }
    func loadTab(reset: Bool) async {
        guard !euid.isEmpty else { return }
        if reset { page = 1; maxTime = "0"; threads = []; replies = []; users = [] }
        loading = true; defer { loading = false }
        switch tab {
        case 0:
            let o = await Api.spaceGet("getThreadList?euid=\(euid)&page=\(page)&pageSize=30", cookie: store.cookie)
            threads += threadItems(J.arr(o["data"]))
        case 1:
            let o = await Api.spaceGet("getReplyList?euid=\(euid)&maxTime=\(maxTime)&page=\(page)&pageSize=10",
                                       cookie: store.cookie)
            let d = J.dict(o["data"]); maxTime = J.str(d, "maxTime").isEmpty ? maxTime : J.str(d, "maxTime")
            replies += J.arr(d["replyWithQuoteDtoList"]).map { o0 in
                let x = J.dict(o0)
                return Notice(id: J.str(x, "pid") + String(replies.count), user: name, avatar: "",
                              content: J.str(x, "content"),
                              threadTitle: [J.str(x, "title"), J.str(x, "topicName")].first { !$0.isEmpty } ?? "",
                              tid: J.str(x, "tid"), time: J.str(x, "formatTime"),
                              extra: "亮 \(J.int(x, "lightCount"))")
            }
        case 2, 3:
            let path = tab == 2 ? "getRecommendList" : "getFavoritesList"
            let o = await Api.spaceGet("\(path)?euid=\(euid)&page=\(page)&pageSize=30", cookie: store.cookie)
            threads += threadItems(J.arr(J.dict(o["data"])["content"]))
        default:
            let type = tab == 4 ? 1 : 2
            let o = await Api.spaceGet("getUserFollowList?euid=\(euid)&type=\(type)&page=\(page)&pageSize=30",
                                       cookie: store.cookie)
            users += J.arr(o["data"]).map { o0 in
                let x = J.dict(o0)
                return PmConv(id: [J.str(x, "buddyPuid"), J.str(x, "uid")].first { !$0.isEmpty } ?? UUID().uuidString,
                              puid: [J.str(x, "buddyPuid"), J.str(x, "uid")].first { !$0.isEmpty } ?? "",
                              name: J.str(x, "username"), avatar: J.str(x, "header"),
                              preview: "粉丝 \(J.int(x, "fansNum")) · 发帖 \(J.int(x, "threadsNum")) · 回帖 \(J.int(x, "repliesNum"))",
                              unread: 0, time: J.str(x, "time"))
            }
        }
        page += 1
    }
    func follow() async {
        guard store.loggedIn else { msg = "请先登录"; return }
        // 我的短 puid 经 getReddot/userInfo 取不到时退回 euid（安卓实测 euid 无效，如实提示）
        let my = await Api.spaceGet("getReddot", cookie: store.cookie)
        let myPuid = J.str(J.dict(J.dict(my["data"])["userInfo"]), "puid")
        let target = J.str(info, "puid")
        guard !myPuid.isEmpty, !target.isEmpty else { msg = "未取到短 puid，关注接口不可用"; return }
        let path = followed ? "delFollow" : "addFollow"
        let field = followed ? "delPuid" : "addPuid"
        let s = await Api.request(
            "https://bbs.mobileapi.hupu.com/1/8.0.0/user/\(path)?puid=\(myPuid)&client=",
            cookie: store.cookie, referer: "https://m.hupu.com/", method: "POST",
            body: "\(field)=\(target)".data(using: .utf8),
            contentType: "application/x-www-form-urlencoded", mobile: true)
        if let s, J.int(J.parse(s), "status") == 200 { followed.toggle(); msg = followed ? "已关注" : "已取关" }
        else { msg = "操作失败" }
    }
}

// MARK: - NBA 数据统计 / 文字实录（nba.hupu.com SSR）
struct NbaGame: Identifiable { var id: String; var home: String; var away: String; var score: String }
struct NbaTableRow: Identifiable { var id: String; var cells: [String]; var header: Bool }
enum NbaParser {
    static func games(_ html: String) -> [NbaGame] {
        var out: [NbaGame] = []; var seen = Set<String>()
        guard let r = try? NSRegularExpression(
            pattern: "/games/boxscore/(\\d+)[\\s\\S]{0,2000}?(?=/games/boxscore/|$)") else { return [] }
        for m in r.matches(in: html, range: NSRange(html.startIndex..., in: html)) {
            guard let g = Range(m.range(at: 1), in: html), let whole = Range(m.range, in: html) else { continue }
            let gid = String(html[g]); if seen.contains(gid) { continue }; seen.insert(gid)
            let seg = String(html[whole])
            let teams = matches("/teams/[^\"]*\">([^<]+)</a>", seg)
            let scores = matches("class=\"num\"[^>]*>(\\d+)<", seg)
            out.append(.init(id: gid, home: teams[safe: 1] ?? teams.first ?? "",
                             away: teams.first ?? "",
                             score: scores.count >= 2 ? "\(scores[0]) : \(scores[1])" : ""))
        }
        return out
    }
    static func matches(_ pat: String, _ s: String) -> [String] {
        guard let r = try? NSRegularExpression(pattern: pat) else { return [] }
        return r.matches(in: s, range: NSRange(s.startIndex..., in: s)).compactMap {
            Range($0.range(at: 1), in: s).map { Parser.strip(String(s[$0])) }
        }
    }
    static func tableRows(_ html: String) -> [NbaTableRow] {
        var out: [NbaTableRow] = []
        guard let r = try? NSRegularExpression(pattern: "<tr([^>]*)>([\\s\\S]*?)</tr>") else { return [] }
        for m in r.matches(in: html, range: NSRange(html.startIndex..., in: html)) {
            guard let a = Range(m.range(at: 1), in: html), let b = Range(m.range(at: 2), in: html) else { continue }
            let attrs = String(html[a]); let inner = String(html[b])
            let cells = matches("<t[dh][^>]*>([\\s\\S]*?)</t[dh]>", inner)
                .map { $0.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression) }
                .filter { !$0.isEmpty }
            guard cells.count >= 2 else { continue }
            out.append(.init(id: "\(out.count)-\(cells.joined(separator: "|"))", cells: cells,
                             header: attrs.contains("title") || inner.contains("<th")))
        }
        return out
    }
}
struct NbaStatsPage: View {
    @EnvironmentObject var store: Store
    @State var date = Date(); @State var games: [NbaGame] = []; @State var loading = false
    var dateStr: String {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
        f.timeZone = TimeZone(identifier: "Asia/Shanghai"); return f.string(from: date)
    }
    var body: some View {
        List {
            Section { DatePicker("比赛日期", selection: $date, displayedComponents: .date)
                .onChange(of: date) { _, _ in Task { await load() } } }
            Section("比赛（\(games.count)）") {
                ForEach(games) { g in
                    NavigationLink { NbaGamePage(game: g) } label: {
                        HStack { Text("\(g.away) vs \(g.home)"); Spacer()
                            Text(g.score).foregroundStyle(.secondary) }
                    }
                }
                if loading { HStack { Spacer(); ProgressView(); Spacer() } }
                else if games.isEmpty { Text("该日暂无比赛或解析失败").foregroundStyle(.secondary) }
            }
        }.navigationTitle("NBA数据").task { await load() }.refreshable { await load() }
    }
    func load() async {
        loading = true; defer { loading = false }
        if let h = await Api.request("https://nba.hupu.com/games/\(dateStr)",
                                     cookie: store.cookie, referer: "https://nba.hupu.com/") {
            games = NbaParser.games(h)
        }
        if games.isEmpty,
           let j = await fetchRaw("https://match-api.hupu.com/1/8.2.10/matchallapi/bff/standard/getScheduleListByTagForH5?businessType=common&datasource=navigation&businessId=nba",
                                  referer: "https://bbs.hupu.com/") {
            // 兜底：match-api 赛程按日期过滤（nba.hupu 解析失败时）
            let days = MatchParser.schedule(j)
            let md = String(dateStr.suffix(5)).replacingOccurrences(of: "-", with: "月") + "日"
            games = days.filter { $0.label.contains(md) || $0.id.contains(dateStr) }
                .flatMap(\.matches).map {
                    NbaGame(id: $0.id, home: $0.home?.name ?? "", away: $0.away?.name ?? "",
                            score: "\($0.home?.score ?? "")-\($0.away?.score ?? "")")
                }
            if games.isEmpty {  // 日期对不上则显示最近一天，不冒充当日
                games = days.first?.matches.map {
                    NbaGame(id: $0.id, home: $0.home?.name ?? "", away: $0.away?.name ?? "",
                            score: "\($0.home?.score ?? "")-\($0.away?.score ?? "")")
                } ?? []
            }
        }
    }
}
struct NbaGamePage: View {
    let game: NbaGame; @EnvironmentObject var store: Store
    @State var seg = 0; @State var boxRows: [NbaTableRow] = []; @State var pbpRows: [NbaTableRow] = []
    @State var loading = true; @State var pkA = ""; @State var pkB = ""
    var playerRows: [NbaTableRow] { boxRows.filter { !$0.header && $0.cells.count >= 6 } }
    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $seg) {
                Text("数据统计").tag(0); Text("文字实录").tag(1); Text("球员PK/数据帝").tag(2)
            }.pickerStyle(.segmented).padding()
            List {
                if seg == 2 {
                    Section("数据帝（按首个数值列排序）") {
                        ForEach(Array(playerRows.sorted {
                            (Double($0.cells.dropFirst().first { Double($0) != nil } ?? "") ?? 0) >
                            (Double($1.cells.dropFirst().first { Double($0) != nil } ?? "") ?? 0)
                        }.prefix(5))) { r in Text(r.cells.joined(separator: "  ")).font(.caption) }
                    }
                    Section("球员 PK") {
                        Picker("球员A", selection: $pkA) {
                            ForEach(playerRows) { r in Text(r.cells.first ?? "").tag(r.cells.first ?? "") }
                        }
                        Picker("球员B", selection: $pkB) {
                            ForEach(playerRows) { r in Text(r.cells.first ?? "").tag(r.cells.first ?? "") }
                        }
                        ForEach([pkA, pkB], id: \.self) { name in
                            if let r = playerRows.first(where: { $0.cells.first == name }) {
                                Text(r.cells.joined(separator: "  ")).font(.caption)
                            }
                        }
                    }
                } else {
                    ForEach(seg == 0 ? boxRows : pbpRows) { r in
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 14) {
                                ForEach(r.cells.indices, id: \.self) { i in
                                    Text(r.cells[i]).font(r.header ? .caption.bold() : .caption)
                                        .frame(minWidth: i == 0 ? 90 : 44, alignment: .leading)
                                }
                            }
                        }.listRowBackground(r.header ? Color.gray.opacity(0.12) : Color.clear)
                    }
                }
                if loading { HStack { Spacer(); ProgressView(); Spacer() } }
                else if (seg == 0 ? boxRows : pbpRows).isEmpty && seg != 2 {
                    Text("暂无数据（页面结构可能变化）").foregroundStyle(.secondary)
                }
            }.listStyle(.plain)
        }.navigationTitle("\(game.away) vs \(game.home)").navigationBarTitleDisplayMode(.inline)
        .task { await load() }.refreshable { await load() }
    }
    func load() async {
        loading = true; defer { loading = false }
        if let h = await Api.request("https://nba.hupu.com/games/boxscore/\(game.id)",
                                     cookie: store.cookie, referer: "https://nba.hupu.com/") {
            boxRows = NbaParser.tableRows(h)
            pkA = playerRows.first?.cells.first ?? ""; pkB = playerRows.dropFirst().first?.cells.first ?? ""
        }
        if let h = await Api.request("https://nba.hupu.com/games/playbyplay/\(game.id)",
                                     cookie: store.cookie, referer: "https://nba.hupu.com/") {
            pbpRows = NbaParser.tableRows(h)
        }
    }
}

// MARK: - 球员/评分对象评论区（清单6，对照安卓 PlayerDetailPage/Comment/Score/SubCommentSheet）
// 接入（P4 PlayerDetailPage 的 List 内一行，替换原排序+评论 Section）：
//   PlayerCommentSection(player: player)
// 独立整页：PlayerCommentPage(player: player)（含 ScoreVoteView 打分带评论 + 评论区）。
// 排序口径照安卓：brightest 走 primarySingleRow/hottest（无分页）；
// latest=order desc+publishTime now / earliest=order asc+publishTime 0 走 primarySingleRow，
// 游标续拉 publishTime=cursor。楼中楼独立页 PlayerSubCommentPage：subCommentList 首拉、
// getMore 续拉（hasMore 不可靠，实测 false 时仍有后代，故以 cursor+新增条数判定停）。
// 评论发布走 GamesWrite.publishScoreComment；服务端若限官方客户端，错误如实透传不假成功。

struct PlayerImageViewerItem: Identifiable {
    var urls: [URL]; var index: Int
    var id: String { urls.map(\.absoluteString).joined(separator: "|") + "#\(index)" }
}

/// 评论输入框（一级评论 / 回复某条；replyTarget 为 nil 时发一级评论）
struct PlayerCommentComposer: View {
    let bizType: String; let bizNo: String
    @Binding var replyTarget: ScoreComment?
    var onSent: () -> Void = {}
    @EnvironmentObject var store: Store
    @State var draft = ""; @State var sending = false; @State var msg = ""
    var trimmed: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let t = replyTarget {
                HStack {
                    Text("回复 @\(t.user)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    Spacer()
                    Button("取消回复") { replyTarget = nil }.font(.caption)
                }
            }
            HStack(alignment: .bottom, spacing: 8) {
                TextField(replyTarget == nil ? "说点什么…" : "回复 @\(replyTarget?.user ?? "")",
                          text: $draft, axis: .vertical)
                    .lineLimit(1...4)
                    .onChange(of: draft) { _, v in
                        if v.count > 500 { draft = String(v.prefix(500)) }
                    }
                    .padding(10)
                    .background(Color.gray.opacity(0.12),
                                in: RoundedRectangle(cornerRadius: 10))
                    .disabled(sending || !store.loggedIn)
                Button(sending ? "发送中" : "发送") { Task { await send() } }
                    .buttonStyle(.borderedProminent)
                    .disabled(sending || trimmed.isEmpty || !store.loggedIn)
            }
            if !store.loggedIn {
                Text("登录后可发表评论").font(.caption).foregroundStyle(.secondary)
            } else if !msg.isEmpty {
                Text(msg).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
    func send() async {
        guard store.loggedIn else { msg = "请先在「我的」页登录"; return }
        guard !trimmed.isEmpty else { return }
        sending = true; defer { sending = false }
        if let e = await GamesWrite.publishScoreComment(
            bizType: bizType, bizNo: bizNo, content: trimmed,
            parentCommentId: replyTarget?.id ?? "",
            subjectId: replyTarget?.subjectId ?? "", cookie: store.cookie) {
            msg = e  // 如服务端限官方客户端，原样透传；保留输入不清空
            ToastCenter.shared.show(e)
        } else {
            draft = ""; msg = ""; replyTarget = nil
            ToastCenter.shared.show("评论已发布")
            onSent()
        }
    }
}

/// 单条评分评论行：作者点头像/昵称进主页、图片点开大图、点亮、回复、楼中楼预览+独立页
struct PlayerCommentRow: View {
    let player: ScorePlayer
    let comment: ScoreComment
    var showSubsPreview: Bool = true
    var onReply: (ScoreComment) -> Void = { _ in }
    @EnvironmentObject var store: Store
    @State var lit = false
    @State var viewer: PlayerImageViewerItem?
    var c: ScoreComment { comment }
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                authorLink
                if c.score > 0 {
                    Text("\(c.score)分").font(.caption.bold()).foregroundStyle(.red)
                }
                Spacer()
                Button { Task { await toggleLight() } } label: {
                    Label("\(c.lights + (lit ? 1 : 0))",
                          systemImage: lit ? "heart.fill" : "heart")
                        .font(.caption)
                        .foregroundStyle(lit ? .red : .secondary)
                }.buttonStyle(.plain)
            }
            if !c.content.isEmpty { EmojiText(text: Parser.strip(c.content)) }
            ForEach(Array(c.images.enumerated()), id: \.offset) { i, img in
                if let u = URL(string: img) {
                    Button {
                        viewer = .init(urls: c.images.compactMap { URL(string: $0) },
                                       index: i)
                    } label: {
                        RetryAsyncImage(url: u).frame(maxWidth: 320, maxHeight: 240)
                            .clipShape(RoundedRectangle(cornerRadius: 10)).clipped()
                    }.buttonStyle(.plain)
                }
            }
            HStack(spacing: 14) {
                if !c.date.isEmpty {
                    Text(c.date).font(.caption2).foregroundStyle(.secondary)
                }
                Button("回复") { onReply(c) }.font(.caption).buttonStyle(.plain)
                Spacer()
            }
            if showSubsPreview && (!c.subs.isEmpty || c.subCount > 0) {
                NavigationLink {
                    PlayerSubCommentPage(player: player, parent: c)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(c.subs.prefix(2)) { s in
                            HStack(alignment: .top, spacing: 4) {
                                Text("\(s.user)：").bold().font(.caption)
                                EmojiText(text: Parser.strip(s.content)).font(.caption)
                                    .lineLimit(2)
                            }
                        }
                        if c.subCount > c.subs.prefix(2).count {
                            Text("展开全部 \(c.subCount) 条回复")
                                .font(.caption).foregroundStyle(.red)
                        } else if c.subCount > 0 {
                            Text("查看回复").font(.caption).foregroundStyle(.red)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                    .background(Color.gray.opacity(0.1),
                                in: RoundedRectangle(cornerRadius: 8))
                }.buttonStyle(.plain)
            }
        }.padding(.vertical, 2)
        .fullScreenCover(item: $viewer) { v in
            ImageViewer(urls: v.urls, index: v.index)
        }
    }
    @ViewBuilder var authorLink: some View {
        let label = HStack(spacing: 8) {
            if let u = URL(string: c.head), !c.head.isEmpty {
                RetryAsyncImage(url: u).frame(width: 30, height: 30)
                    .clipShape(Circle()).clipped()
            } else {
                Image(systemName: "person.crop.circle.fill")
                    .font(.system(size: 28)).foregroundStyle(.secondary)
            }
            Text(c.user).bold().font(.subheadline).lineLimit(1)
        }
        if store.loggedIn && !c.userId.isEmpty {
            NavigationLink {
                UserProfileFullPage(euidIn: c.userId, nameIn: c.user)
            } label: { label }.buttonStyle(.plain)
        } else {
            Button {
                ToastCenter.shared.show(
                    c.userId.isEmpty ? "该作者无主页标识" : "请先在「我的」页登录")
            } label: { label }.buttonStyle(.plain)
        }
    }
    func toggleLight() async {
        guard store.loggedIn else { ToastCenter.shared.show("请先在「我的」页登录"); return }
        guard !c.subjectId.isEmpty else { ToastCenter.shared.show("该评论无点亮标识"); return }
        let on = !lit
        lit = on  // 乐观更新，失败回滚（与 P4 同口径）
        if let e = await GamesWrite.commentLight(subjectId: c.subjectId,
                                                 commentId: c.id, on: on,
                                                 cookie: store.cookie) {
            lit = !on
            ToastCenter.shared.show(e)
        }
    }
}

/// 评论区（嵌入宿主 List 用）：输入框 + 最亮/最晚/最早 + 评论流游标分页
struct PlayerCommentSection: View {
    let player: ScorePlayer
    @EnvironmentObject var store: Store
    @State var sort = ["brightest", "latest", "earliest"].contains(Prefs7.scoreSort)
        ? Prefs7.scoreSort : "brightest"
    @State var comments: [ScoreComment] = []
    @State var cursor: Int64 = 0; @State var hasMore = false
    @State var total: Int64 = 0
    @State var loading = true; @State var loadingMore = false; @State var failed = false
    @State var replyTarget: ScoreComment?
    init(player: ScorePlayer) { self.player = player }
    init(bizType: String, bizNo: String, name: String = "") {
        self.player = .init(id: bizNo, bizType: bizType, name: name, image: "",
                            scoreAvg: "", count: 0, hot: "", intro: "", hero: "")
    }
    var body: some View {
        Group {
            Section {
                PlayerCommentComposer(bizType: player.bizType, bizNo: player.id,
                                      replyTarget: $replyTarget) {
                    Task { await load(reset: true) }
                }
                Picker("", selection: $sort) {
                    Text("最亮").tag("brightest")
                    Text("最晚").tag("latest")
                    Text("最早").tag("earliest")
                }.pickerStyle(.segmented)
                .onChange(of: sort) { _, _ in Task { await load(reset: true) } }
            }
            Section("全部评论（\(total)）") {
                ForEach(comments) { c in
                    PlayerCommentRow(player: player, comment: c) { replyTarget = $0 }
                        .onAppear {
                            if c.id == comments.last?.id { Task { await loadMore() } }
                        }
                }
                if loading {
                    HStack { Spacer(); ProgressView(); Spacer() }
                } else if failed && comments.isEmpty {
                    VStack(spacing: 8) {
                        Text("评论加载失败").foregroundStyle(.secondary)
                        Button("重试") { Task { await load(reset: true) } }
                    }.frame(maxWidth: .infinity)
                } else if comments.isEmpty {
                    Text("暂无评论").foregroundStyle(.secondary)
                }
                if hasMore && sort != "brightest" {
                    Button(loadingMore ? "加载中…" : "加载更多") {
                        Task { await loadMore() }
                    }.disabled(loadingMore)
                }
            }
        }.task { await load(reset: true) }
    }
    func loadMore() async {
        guard hasMore, !loading, !loadingMore, sort != "brightest" else { return }
        await load(reset: false)
    }
    func load(reset: Bool) async {
        guard !player.id.isEmpty else { loading = false; failed = true; return }
        if reset { loading = true; cursor = 0 } else { loadingMore = true }
        defer { loading = false; loadingMore = false }
        let reqSort = sort
        let url: String
        if reqSort == "brightest" {
            url = "https://games.mobileapi.hupu.com/1/8.0.99/bplcommentapi/bpl/comment/list/primarySingleRow/hottest?outBizType=\(player.bizType)&outBizNo=\(player.id)&clientCode=&cid="
        } else {
            let pt = (!reset && cursor > 0) ? cursor
                : (reqSort == "earliest" ? 0 : Int64(Date().timeIntervalSince1970 * 1000))
            let order = reqSort == "earliest" ? "asc" : "desc"
            url = "https://games.mobileapi.hupu.com/1/8.0.99/bplcommentapi/bpl/comment/list/primarySingleRow?outBizType=\(player.bizType)&outBizNo=\(player.id)&order=\(order)&queryType=\(reqSort)&publishTime=\(pt)&page=1&pageSize=20&clientCode=&cid="
        }
        guard let j = await fetchRaw(url, referer: "https://m.hupu.com/") else {
            if reset { failed = true }
            return
        }
        guard reqSort == sort else { return }  // 切排序后旧请求不得污染新列表
        failed = false
        let r = MatchParser.comments(j)
        if reset {
            comments = r.list
        } else {
            let seen = Set(comments.map(\.id))
            let fresh = r.list.filter { !seen.contains($0.id) }
            comments += fresh
            if fresh.isEmpty { hasMore = false; cursor = r.cursor; total = r.total; return }
        }
        cursor = r.cursor; hasMore = r.hasMore && r.cursor > 0
        total = reqSort == "brightest" ? max(total, r.total) : r.total
    }
}

/// 独立整页版：打分带评论 + 评论区（P4 若不想改 List 结构可直接跳此页）
struct PlayerCommentPage: View {
    let player: ScorePlayer
    @State var refreshTick = 0
    var body: some View {
        List {
            Section {
                ScoreVoteView(bizType: player.bizType, bizNo: player.id) {
                    refreshTick += 1
                }
            }
            PlayerCommentSection(player: player).id(refreshTick)
        }.navigationTitle(player.name.isEmpty ? "评论" : player.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// 楼中楼独立页：母评论置顶 + 子回复流（最亮/最晚/最早、getMore 分页、回复输入）
struct PlayerSubCommentPage: View {
    let player: ScorePlayer
    let parent: ScoreComment
    @EnvironmentObject var store: Store
    @State var sort = ["brightest", "latest", "earliest"].contains(Prefs7.scoreSort)
        ? Prefs7.scoreSort : "latest"
    @State var subs: [ScoreComment] = []
    @State var cursor: Int64 = 0; @State var hasMore = false
    @State var total: Int64 = 0
    @State var loading = true; @State var loadingMore = false; @State var failed = false
    @State var replyTarget: ScoreComment?
    var body: some View {
        List {
            Section {
                PlayerCommentRow(player: player, comment: parent,
                                 showSubsPreview: false) { replyTarget = $0 }
                PlayerCommentComposer(bizType: player.bizType, bizNo: player.id,
                                      replyTarget: $replyTarget) {
                    Task { await load(reset: true) }
                }
            }
            Section {
                Picker("", selection: $sort) {
                    Text("最亮").tag("brightest")
                    Text("最晚").tag("latest")
                    Text("最早").tag("earliest")
                }.pickerStyle(.segmented)
                .onChange(of: sort) { _, _ in Task { await load(reset: true) } }
            }
            Section("全部回复（\(max(total, Int64(subs.count)))）") {
                ForEach(subs) { s in
                    PlayerCommentRow(player: player, comment: s) { replyTarget = $0 }
                        .onAppear {
                            if s.id == subs.last?.id { Task { await loadMore() } }
                        }
                }
                if loading {
                    HStack { Spacer(); ProgressView(); Spacer() }
                } else if failed && subs.isEmpty {
                    VStack(spacing: 8) {
                        Text("回复加载失败").foregroundStyle(.secondary)
                        Button("重试") { Task { await load(reset: true) } }
                    }.frame(maxWidth: .infinity)
                } else if subs.isEmpty {
                    Text("还没有回复").foregroundStyle(.secondary)
                }
                if hasMore {
                    Button(loadingMore ? "加载中…" : "加载更多回复") {
                        Task { await loadMore() }
                    }.disabled(loadingMore)
                }
            }
        }.navigationTitle("全部回复").navigationBarTitleDisplayMode(.inline)
        .task {
            if replyTarget == nil { replyTarget = parent }
            await load(reset: true)
        }
    }
    func loadMore() async {
        guard hasMore, !loading, !loadingMore, cursor > 0 else { return }
        await load(reset: false)
    }
    func load(reset: Bool) async {
        if reset { loading = true; cursor = 0 } else { loadingMore = true }
        defer { loading = false; loadingMore = false }
        let reqSort = sort
        // 实测：subCommentList brightest 须 publishTime=0（传 now 返回空）；earliest 同 0
        let pt = reset ? (reqSort == "latest"
                          ? Int64(Date().timeIntervalSince1970 * 1000) : 0) : cursor
        let ep = reset ? "subCommentList" : "getMore"
        let url = "https://games.mobileapi.hupu.com/1/8.0.99/bplcommentapi/bpl/comment/list/primarySingleRow/\(ep)?publishTime=\(pt)&outBizType=\(player.bizType)&outBizNo=\(player.id)&queryType=\(reqSort)&parentCommentId=\(parent.id)&pageSize=20&clientCode=&cid="
        guard let j = await fetchRaw(url, referer: "https://m.hupu.com/") else {
            if reset { failed = true; subs = parent.subs }
            return
        }
        guard reqSort == sort else { return }
        failed = false
        let r = MatchParser.comments(j)
        if reset {
            subs = r.list.isEmpty ? parent.subs : r.list
        } else {
            let seen = Set(subs.map(\.id))
            let fresh = r.list.filter { !seen.contains($0.id) }
            subs += fresh
            if fresh.isEmpty {
                hasMore = false; cursor = r.cursor; total = r.total; return
            }
        }
        cursor = r.cursor; total = r.total
        // hasMore 服务端不可靠（实测 false 时 getMore 仍有后代）：cursor>0 且未拉满总数则续拉，
        // getMore 无新增时在上方停（fresh.isEmpty）。
        hasMore = r.cursor > 0 && (r.hasMore || Int64(subs.count) < r.total)
    }
}

// MARK: - 通用评分主题流（清单11，对照安卓 CommonScorePage/CommonDetailOverlay）
// 首页 score-home SSR 每次请求服务端随机换一批（实测两次抓取卡片不同），故不缓存、
// 下拉/「换一批」都重新抓；主题卡封面取 item.pic/subject.pic/subjectPic/forcePushPic，
// 全空时退首个子项 cover（实测主题封面常空、子项 cover 30/30 卡有）。
// 子项预览 3 个、「展开全部」展开本卡预置子项；点主题头进 CommonScoreDetailPage
// 走主题树 getCurAndSubNodeByBizKey CHILD 分页续拉全部子项（pageSize=20，实测 totalCount）。
struct CommonScoreCard: Identifiable { var id: String; var name: String; var score: String
    var count: String; var desc: String; var label: String; var bizType: String; var bizNo: String
    var children: [ScorePlayer]; var cover: String = "" }
struct CommonScorePage: View {
    @EnvironmentObject var store: Store
    @State var cards: [CommonScoreCard] = []; @State var loading = true
    @State var failed = false; @State var expanded: Set<String> = []
    var body: some View {
        List(cards) { c in
            Section {
                NavigationLink { CommonScoreDetailPage(card: c) } label: {
                    HStack(spacing: 12) {
                        coverView(c.cover.isEmpty ? (c.children.first?.image ?? "") : c.cover,
                                  size: 52)
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(c.name).bold().lineLimit(1); Spacer()
                                if !c.score.isEmpty && c.score != "-" {
                                    Text(c.score).font(.title3.bold()).foregroundStyle(.red)
                                }
                            }
                            if !c.desc.isEmpty {
                                Text(c.desc).font(.caption).foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                            Text("\(c.label.isEmpty ? "虎扑评分" : c.label) · \(c.count) 人评分")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
                ForEach(expanded.contains(c.id) ? c.children
                        : Array(c.children.prefix(3))) { p in
                    childRow(p)
                }
                if c.children.count > 3 {
                    Button(expanded.contains(c.id) ? "收起子项"
                           : "展开全部 \(c.children.count) 个子项") {
                        if expanded.contains(c.id) { expanded.remove(c.id) }
                        else { expanded.insert(c.id) }
                    }.font(.caption)
                }
            }
        }.listStyle(.plain).navigationTitle("虎扑评分")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { Task { await load() } } label: {
                    Label("换一批", systemImage: "arrow.triangle.2.circlepath")
                }.disabled(loading)
            }
        }
        .overlay {
            if loading && cards.isEmpty { ProgressView() }
            else if cards.isEmpty {
                ContentUnavailableView(failed ? "加载失败" : "暂无评分主题",
                                       systemImage: "star",
                                       description: Text(failed ? "点右上角换一批重试"
                                                                : "下拉刷新换一批"))
            }
        }
        .task { await load() }.refreshable { await load() }
    }
    func coverView(_ url: String, size: CGFloat) -> some View {
        Group {
            if let u = URL(string: url), !url.isEmpty {
                RetryAsyncImage(url: u).frame(width: size, height: size)
                    .clipShape(RoundedRectangle(cornerRadius: 10)).clipped()
            } else {
                RoundedRectangle(cornerRadius: 10).fill(Color.gray.opacity(0.15))
                    .frame(width: size, height: size)
                    .overlay { Image(systemName: "star").foregroundStyle(.secondary) }
            }
        }
    }
    func childRow(_ p: ScorePlayer) -> some View {
        NavigationLink { PlayerDetailPage(player: p) } label: {
            HStack(spacing: 10) {
                coverView(p.image, size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.name).lineLimit(1)
                    if !p.hot.isEmpty {
                        Text("「\(p.hot)」").font(.caption2).foregroundStyle(.secondary)
                            .lineLimit(1)
                    } else if !p.intro.isEmpty {
                        Text(p.intro).font(.caption2).foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(p.scoreAvg).bold().foregroundStyle(.red)
                    Text("\(p.count)人").font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
    }
    func load() async {
        loading = true; defer { loading = false }
        // 换一批：加时间戳绕本地缓存，服务端每次随机一批（curl 实测带参仍 200）
        let ts = Int64(Date().timeIntervalSince1970 * 1000)
        guard let h = await Api.request("https://m.hupu.com/score-home?t=\(ts)",
                                        cookie: store.cookie,
                                        referer: "https://m.hupu.com/"),
              let root = Parser.nextData(h) as? [String: Any] else {
            failed = cards.isEmpty; return
        }
        let list = J.arr(J.dict(J.dict(root["props"])["pageProps"])["list"])
        let parsed: [CommonScoreCard] = list.compactMap { o0 in
            let o = J.dict(o0); let item = J.dict(o["item"])
            let subject = J.dict(o["subject"])
            let url = J.str(item, "url").removingPercentEncoding ?? J.str(item, "url")
            var bizType = J.str(subject, "bizType").isEmpty ? "common_first"
                : J.str(subject, "bizType")
            var bizNo = J.str(subject, "bizNo")
            if bizNo.isEmpty,
               let r = try? NSRegularExpression(pattern: "outBizType=([a-z_]+)&outBizNo=(\\d+)"),
               let m = r.firstMatch(in: url, range: NSRange(url.startIndex..., in: url)),
               let a = Range(m.range(at: 1), in: url), let b = Range(m.range(at: 2), in: url) {
                bizType = String(url[a]); bizNo = String(url[b])
            }
            guard !bizNo.isEmpty else { return nil }
            let children = J.arr(J.dict(o["detail"])["items"]).map { c0 in
                let c = J.dict(c0)
                return ScorePlayer(id: J.str(c, "itemBizId"),
                                   bizType: J.str(c, "itemBizType").isEmpty ? "common_second" : J.str(c, "itemBizType"),
                                   name: J.str(c, "name"), image: J.str(c, "cover"),
                                   scoreAvg: J.str(c, "score").isEmpty ? "-" : J.str(c, "score"),
                                   count: J.long(c, "scoreCountNum"),
                                   hot: J.str(c, "hottestComment"),
                                   intro: J.str(c, "desc"), hero: "")
            }.filter { !$0.id.isEmpty && !$0.name.isEmpty }
            let cover = [J.str(item, "pic"), J.str(subject, "pic"),
                         J.str(subject, "subjectPic"), J.str(item, "forcePushPic")]
                .first { !$0.isEmpty } ?? ""
            return .init(id: bizType + "/" + bizNo,
                         name: J.str(item, "name").isEmpty ? J.str(subject, "label")
                             : J.str(item, "name"),
                         score: J.str(item, "score"),
                         count: J.str(item, "scoreCountNum"), desc: J.str(item, "desc"),
                         label: J.str(subject, "label"),
                         bizType: bizType, bizNo: bizNo, children: children, cover: cover)
        }
        if parsed.isEmpty { failed = cards.isEmpty } else {
            cards = parsed; expanded = []; failed = false
        }
    }
}

/// 通用评分主题详情：主题头（封面/简介展开）+ 子项流，主题树分页续拉到 totalCount
struct CommonScoreDetailPage: View {
    let card: CommonScoreCard
    @EnvironmentObject var store: Store
    @State var items: [ScorePlayer] = []
    @State var page = 0; @State var total: Int64 = 0
    @State var name = ""; @State var cover = ""; @State var desc = ""
    @State var avg = ""; @State var personCount: Int64 = 0
    @State var loading = true; @State var loadingMore = false; @State var failed = false
    @State var descExpanded = false
    var hasMore: Bool { total > 0 && Int64(items.count) < total }
    var body: some View {
        List {
            Section {
                HStack(spacing: 12) {
                    if let u = URL(string: cover.isEmpty ? card.cover : cover),
                       !(cover.isEmpty ? card.cover : cover).isEmpty {
                        RetryAsyncImage(url: u).frame(width: 64, height: 64)
                            .clipShape(RoundedRectangle(cornerRadius: 12)).clipped()
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(name.isEmpty ? card.name : name).font(.title3.bold())
                        HStack(spacing: 8) {
                            if !avg.isEmpty && avg != "-" {
                                Text(avg).font(.title3.bold()).foregroundStyle(.red)
                            }
                            Text("\(personCount > 0 ? personCount : Int64(card.count) ?? 0) 人评分")
                                .font(.caption).foregroundStyle(.secondary)
                            if total > 0 {
                                Text("共 \(total) 个子项").font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                let d = desc.isEmpty ? card.desc : desc
                if !d.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(d).font(.subheadline).foregroundStyle(.secondary)
                            .lineLimit(descExpanded ? nil : 4)
                        Button(descExpanded ? "收起" : "展开全部") {
                            descExpanded.toggle()
                        }.font(.caption)
                    }
                }
            }
            Section("全部子项") {
                ForEach(items) { p in
                    NavigationLink { PlayerDetailPage(player: p) } label: {
                        HStack(spacing: 10) {
                            if let u = URL(string: p.image), !p.image.isEmpty {
                                RetryAsyncImage(url: u).frame(width: 42, height: 42)
                                    .clipShape(RoundedRectangle(cornerRadius: 10)).clipped()
                            } else {
                                RoundedRectangle(cornerRadius: 10)
                                    .fill(Color.gray.opacity(0.15))
                                    .frame(width: 42, height: 42)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(p.name).lineLimit(1)
                                if !p.intro.isEmpty {
                                    Text(p.intro).font(.caption2)
                                        .foregroundStyle(.secondary).lineLimit(2)
                                }
                                if !p.hot.isEmpty {
                                    Text("「\(p.hot)」").font(.caption2)
                                        .foregroundStyle(.secondary).lineLimit(2)
                                }
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text(p.scoreAvg).font(.title3.bold()).foregroundStyle(.red)
                                Text("\(p.count)人").font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }.onAppear {
                        if p.id == items.last?.id { Task { await loadMore() } }
                    }
                }
                if loading {
                    HStack { Spacer(); ProgressView(); Spacer() }
                } else if failed && items.isEmpty {
                    VStack(spacing: 8) {
                        Text("子项加载失败").foregroundStyle(.secondary)
                        Button("重试") { Task { await load(reset: true) } }
                    }.frame(maxWidth: .infinity)
                } else if items.isEmpty {
                    Text("暂无子项").foregroundStyle(.secondary)
                }
                if hasMore {
                    Button(loadingMore ? "加载中…" : "加载更多子项（\(items.count)/\(total)）") {
                        Task { await loadMore() }
                    }.disabled(loadingMore)
                }
            }
        }.navigationTitle(name.isEmpty ? card.name : name)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load(reset: true) }
        .refreshable { await load(reset: true) }
    }
    func loadMore() async {
        guard hasMore, !loading, !loadingMore else { return }
        await load(reset: false)
    }
    func load(reset: Bool) async {
        if reset { loading = true; page = 0 } else { loadingMore = true }
        defer { loading = false; loadingMore = false }
        let next = page + 1
        let url = "https://games.mobileapi.hupu.com/1/8.0.99/bplcommentapi/bpl/score_tree/getCurAndSubNodeByBizKey?outBizType=\(card.bizType)&outBizNo=\(card.bizNo)&relation=CHILD&page=\(next)&pageSize=20"
        guard let j = await fetchRaw(url, referer: "https://m.hupu.com/score/detail.html",
                                     cookie: store.cookie) else {
            if reset { failed = true; items = card.children }
            return
        }
        let root = J.parse(j)
        guard J.int(root, "code") == 1 || J.int(root, "code") == 200 else {
            if reset { failed = true; items = card.children }
            return
        }
        failed = false
        let data = J.dict(root["data"])
        let selfNode = J.dict(J.dict(data["self"])["node"])
        if !J.str(selfNode, "name").isEmpty { name = J.str(selfNode, "name") }
        cover = J.arr(selfNode["image"]).first as? String ?? cover
        let info = J.dict(selfNode["infoJson"])
        let d0 = J.arr(info["desc"]).first as? String ?? J.str(info, "desc")
        if !d0.isEmpty && !d0.hasPrefix("[") && !d0.hasPrefix("{") { desc = d0 }
        let a = J.dbl(selfNode, "scoreAvg")
        avg = a <= 0 ? "" : String(format: "%.1f", a)
        personCount = max(J.long(selfNode, "summedScorePersonCount"),
                          J.long(selfNode, "scorePersonCount"))
        let pr = J.dict(data["pageResult"])
        total = J.long(pr, "totalCount")
        let fresh: [ScorePlayer] = J.arr(pr["data"]).compactMap { o0 in
            let n = J.dict(J.dict(o0)["node"])
            guard !J.str(n, "name").isEmpty, !J.str(n, "bizId").isEmpty else { return nil }
            let nInfo = J.dict(n["infoJson"])
            var intro = J.arr(nInfo["desc"]).first as? String ?? ""
            if intro.hasPrefix("[") || intro.hasPrefix("{") { intro = "" }
            let av = J.dbl(n, "scoreAvg")
            return .init(id: J.str(n, "bizId"),
                         bizType: J.str(n, "bizType").isEmpty ? "common_second"
                             : J.str(n, "bizType"),
                         name: J.str(n, "name"),
                         image: J.arr(n["image"]).first as? String ?? "",
                         scoreAvg: av <= 0 ? "-" : String(format: "%.1f", av),
                         count: max(J.long(n, "summedScorePersonCount"),
                                    J.long(n, "scorePersonCount")),
                         hot: J.str(J.dict(J.arr(n["hotCommentModels"]).first),
                                    "commentContent"),
                         intro: intro, hero: "")
        }
        if reset {
            items = fresh.isEmpty ? card.children : fresh
        } else {
            let seen = Set(items.map(\.id))
            let add = fresh.filter { !seen.contains($0.id) }
            items += add
            if add.isEmpty { total = Int64(items.count) }  // 服务端不再给新项即停
        }
        page = next
    }
}

// MARK: - 发帖完整版（图片上传/话题标签/可见范围/AI声明/建票）
struct TagItem: Identifiable { var id: String; var name: String }
struct NewPostFullPage: View {
    @EnvironmentObject var store: Store
    @State var zonePath = "bxj"; @State var zoneName = "步行街"
    @State var topicId = 0; @State var zoneId = 0
    @State var title = ""; @State var content = ""; @State var voteText = ""
    @State var voteLimit = 1; @State var visible = "ALL_SEE"; @State var containsAi = 0
    @State var creationType = "ORIGINAL"
    @State var images: [String] = []; @State var photo: PhotosPickerItem?
    @State var tags: [TagItem] = []; @State var selectedTags: Set<String> = []
    @State var msg = ""; @State var sending = false; @State var uploading = false
    @State var draftId = UUID().uuidString
    // 顶部当前登录用户（getReddot data.userInfo.username/header，对照安卓 fetchProfile；
    // 本地仅存 username 无头像，取不到头像显示占位并如实标注，不编造）
    @State var myName = ""; @State var myAvatar = ""; @State var myProfileLoaded = false
    let aiLabels = ["无需标注", "含AI生成", "含虚构演绎", "含营销", "个人观点", "转载"]
    var voteOptions: [String] {
        voteText.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    if let u = URL(string: myAvatar), !myAvatar.isEmpty {
                        RetryAsyncImage(url: u).frame(width: 44, height: 44)
                            .clipShape(Circle()).clipped()
                    } else {
                        Image(systemName: "person.crop.circle.fill")
                            .font(.system(size: 40)).foregroundStyle(.secondary)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(displayName).font(.headline)
                        Text(profileHint).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                }
            }
            Section("专区") {
                NavigationLink { ZonePickerPage(zonePath: $zonePath, zoneName: $zoneName) } label: {
                    HStack { Text("发布到"); Spacer(); Text(zoneName).foregroundStyle(.secondary) }
                }.onChange(of: zonePath) { _, _ in Task { await resolveTopic() } }
            }
            Section("标题（≤60字）") { TextField("标题", text: $title) }
            Section("正文") {
                TextEditor(text: $content).frame(minHeight: 160)
                Text("\(content.count) 字 · 草稿自动保存").font(.caption).foregroundStyle(.secondary)
            }
            Section("图片") {
                ForEach(images, id: \.self) { url in
                    HStack {
                        if let u = URL(string: url) {
                            RetryAsyncImage(url: u).frame(width: 56, height: 56)
                                .clipShape(RoundedRectangle(cornerRadius: 8)).clipped()
                        }
                        Text(url).font(.caption2).lineLimit(2)
                        Spacer()
                        Button(role: .destructive) { images.removeAll { $0 == url } } label: {
                            Image(systemName: "trash")
                        }
                    }
                }
                PhotosPicker(selection: $photo, matching: .images) {
                    Label(uploading ? "上传中…" : "添加图片", systemImage: "photo.badge.plus")
                }.disabled(!store.loggedIn || uploading)
                if !store.loggedIn { Text("登录后可上传图片").font(.caption).foregroundStyle(.secondary) }
            }
            Section("话题标签（最多2个）") {
                if tags.isEmpty { Text("选专区后加载热门话题").font(.caption).foregroundStyle(.secondary) }
                ForEach(tags) { t in
                    Button {
                        if selectedTags.contains(t.id) { selectedTags.remove(t.id) }
                        else if selectedTags.count < 2 { selectedTags.insert(t.id) }
                    } label: {
                        HStack { Text("#\(t.name)").foregroundStyle(.primary); Spacer()
                            if selectedTags.contains(t.id) {
                                Image(systemName: "checkmark").foregroundStyle(.red) } }
                    }
                }
            }
            Section("投票（可选，每行一个选项，2~30个）") {
                TextEditor(text: $voteText).frame(minHeight: 64)
                if voteOptions.count > 1 {
                    Stepper("每人最多选 \(voteLimit) 项", value: $voteLimit, in: 1...max(1, voteOptions.count))
                }
            }
            Section("发布设置") {
                Picker("可见范围", selection: $visible) {
                    Text("公开可见").tag("ALL_SEE"); Text("仅自己可见").tag("SELF_SEE")
                }
                Picker("内容声明", selection: $containsAi) {
                    ForEach(aiLabels.indices, id: \.self) { Text(aiLabels[$0]).tag($0) }
                }
                Picker("创作类型", selection: $creationType) {
                    Text("原创").tag("ORIGINAL"); Text("转载").tag("REPRINT")
                }
            }
            Section {
                Button(sending ? "发布中…" : "发布") { Task { await publish() } }
                    .disabled(sending || title.trimmingCharacters(in: .whitespaces).isEmpty
                              || title.count > 60)
                if !store.loggedIn { Text("未登录：可先写草稿，登录后发布").font(.caption).foregroundStyle(.secondary) }
                if !msg.isEmpty { Text(msg).font(.caption) }
            }
            Section("草稿箱") {
                ForEach(DraftStore.load()) { d in
                    Button {
                        draftId = d.id; zonePath = d.zonePath
                        zoneName = zones.first { $0.path == d.zonePath }?.name ?? d.zonePath
                        title = d.title; content = d.content
                        voteText = d.voteOptions.joined(separator: "\n")
                    } label: {
                        VStack(alignment: .leading) {
                            Text(d.title.isEmpty ? "（无标题）" : d.title).lineLimit(1)
                            Text(Date(timeIntervalSince1970: d.savedAt), style: .date)
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }.swipeActions { Button("删除", role: .destructive) { DraftStore.remove(d.id) } }
                }
            }
        }.navigationTitle("发帖")
        .onChange(of: title) { _, _ in autosave() }
        .onChange(of: content) { _, _ in autosave() }
        .onChange(of: voteText) { _, _ in autosave() }
        .onChange(of: photo) { _, item in
            guard let item else { return }
            Task {
                uploading = true
                if let url = await ImageUpload.uploadPhoto(item, cookie: store.cookie) {
                    images.append(url); msg = "图片已上传"
                } else { msg = "图片上传失败" }
                uploading = false; photo = nil
            }
        }
        .task { await loadMyProfile(); await resolveTopic() }
    }
    var displayName: String {
        if !myName.isEmpty { return myName }
        if !store.username.isEmpty { return store.username }
        return store.loggedIn ? "已登录用户" : "未登录"
    }
    var profileHint: String {
        if !store.loggedIn { return "登录后以你的账号发布" }
        if !myAvatar.isEmpty { return "以你的账号发布" }
        return myProfileLoaded ? "未取到头像，显示占位" : "正在取头像…"
    }
    func loadMyProfile() async {
        myName = store.username
        // 本地缓存头像（若其它页写入过）；无则靠 getReddot 现取并回存
        myAvatar = UserDefaults.standard.string(forKey: "myAvatar") ?? ""
        guard store.loggedIn else { myProfileLoaded = true; return }
        let o = await Api.spaceGet("getReddot", cookie: store.cookie)
        let data = J.dict(o["data"]); let u = J.dict(data["userInfo"])
        if !J.str(u, "username").isEmpty { myName = J.str(u, "username") }
        if !J.str(u, "header").isEmpty {
            myAvatar = J.str(u, "header")
            UserDefaults.standard.set(myAvatar, forKey: "myAvatar")
        }
        if myName.isEmpty || myAvatar.isEmpty {
            // getReddot 未给全时再走 getUserInfo(euid) 补 nickname/header
            let euid = J.str(data, "euid")
            if !euid.isEmpty {
                let info = J.dict(await Api.spaceGet(
                    "getUserInfo?euid=\(Api.enc(euid))", cookie: store.cookie)["data"])
                if myName.isEmpty { myName = J.str(info, "nickname") }
                if myAvatar.isEmpty, !J.str(info, "header").isEmpty {
                    myAvatar = J.str(info, "header")
                    UserDefaults.standard.set(myAvatar, forKey: "myAvatar")
                }
            }
        }
        myProfileLoaded = true
    }
    func autosave() {
        guard !title.isEmpty || !content.isEmpty else { return }
        DraftStore.upsert(.init(id: draftId, zonePath: zonePath, title: title, content: content,
                                voteOptions: voteOptions, savedAt: Date().timeIntervalSince1970))
    }
    func resolveTopic() async {
        selectedTags = []
        let o = await Api.bbsGet("topic/search?search=\(Api.enc(zoneName))&page=1&client=0",
                                 cookie: store.cookie)
        let list = J.arr(J.dict(o["data"])["list"])
        if let hit = list.map({ J.dict($0) }).first(where: { J.str($0, "name") == zoneName })
            ?? list.first.map({ J.dict($0) }) {
            topicId = J.int(hit, "topic_id"); zoneId = J.int(hit, "zoneId")
        }
        guard topicId > 0 else { tags = []; return }
        let t = await Api.bbsGet("tag/search?topicId=\(topicId)&name=&pageNum=1&pageSize=50",
                                 cookie: store.cookie)
        tags = J.arr(J.dict(t["data"])["content"]).map {
            let x = J.dict($0); return TagItem(id: J.str(x, "tagId"), name: J.str(x, "name"))
        }.filter { !$0.id.isEmpty && !$0.name.isEmpty }
    }
    func publish() async {
        guard store.loggedIn else { msg = "请先登录，草稿已保存"; return }
        sending = true; defer { sending = false }
        var html = content.split(separator: "\n", omittingEmptySubsequences: false)
            .map { "<p>\($0.isEmpty ? "<br>" : String($0))</p>" }.joined()
        for url in images { html += "<p><img src=\"\(url)\"/></p>" }
        var format: String? = nil
        var type = creationType
        if voteOptions.count >= 2 {
            let limit = min(max(1, voteLimit), voteOptions.count)
            let voteBody: [String: Any] = ["title": title, "choices": voteOptions,
                                           "type": limit > 1 ? "checkbox" : "radio", "limit": limit]
            guard let d = try? JSONSerialization.data(withJSONObject: voteBody),
                  let s = await Api.request("https://bbs.hupu.com/api/v1/votes", cookie: store.cookie,
                                            referer: "https://bbs.hupu.com/newpost", method: "POST",
                                            body: d, contentType: "application/json"),
                  J.int(J.parse(s), "code") == 200,
                  J.int(J.dict(J.parse(s)["data"]), "voteId") > 0 else {
                msg = "创建投票失败"; return
            }
            let voteId = J.int(J.dict(J.parse(s)["data"]), "voteId")
            html += "<p>[vote]\(voteId)[/vote]</p>"
            type = "NORMAL"
            let node: [String: Any] = ["choices": voteOptions, "limit": limit,
                                       "title": title, "type": limit > 1 ? "checkbox" : "radio"]
            let nodeJson = (try? JSONSerialization.data(withJSONObject: node))
                .flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
            let escNode = nodeJson.replacingOccurrences(of: "\"", with: "&quot;")
            let fmt: [String: Any] = [
                "htmlV3": html + "<div data-hupu-node=\"vote\" data-hupu-data=\"\(escNode)\"></div>",
                "jsonV3": ["type": "doc", "content": [["type": "vote",
                    "attrs": ["voteId": voteId, "limit": limit, "title": title,
                              "type": limit > 1 ? "checkbox" : "radio", "choices": voteOptions]]]],
                "imgList": images.map { ["remoteUrl": $0, "key": $0] },
                "videoInfo": ["extra": 1]]
            format = (try? JSONSerialization.data(withJSONObject: fmt))
                .flatMap { String(data: $0, encoding: .utf8) }
        }
        var body: [String: Any] = ["title": title, "content": html, "zoneId": zoneId,
                                   "creationType": type, "visibleRange": visible,
                                   "containsAi": containsAi]
        if topicId > 0 { body["topicId"] = topicId }
        if !selectedTags.isEmpty { body["tagIdList"] = selectedTags.sorted().joined(separator: ",") + "," }
        if let format { body["format"] = format }
        let o = await Api.bbsPost("createThread", body, cookie: store.cookie)
        if let e = Api.err(o) { msg = e }
        else {
            msg = "已发布"; DraftStore.remove(draftId)
            title = ""; content = ""; voteText = ""; images = []
        }
    }
}

// MARK: - 频道自定义 / 默认事项
struct ChannelPickerPage: View {
    let title: String; let all: [ChannelItem]; let key: String; let limit: Int
    @State var selected: [ChannelItem] = []
    @State var query = ""
    var body: some View {
        List {
            Section("已选 \(selected.count)/\(limit)（点按移除，上下移动排序）") {
                ForEach(selected) { c in
                    HStack { Text(c.name); Spacer()
                        Button(role: .destructive) {
                            selected.removeAll { $0.path == c.path }; save()
                        } label: { Image(systemName: "minus.circle.fill") } }
                }.onMove { from, to in selected.move(fromOffsets: from, toOffset: to); save() }
            }
            Section("全部") {
                ForEach(all.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }) { c in
                    Button {
                        if selected.contains(where: { $0.path == c.path }) {
                            selected.removeAll { $0.path == c.path }
                        } else if selected.count < limit { selected.append(c) }
                        save()
                    } label: {
                        HStack { Text(c.name).foregroundStyle(.primary); Spacer()
                            if selected.contains(where: { $0.path == c.path }) {
                                Image(systemName: "checkmark").foregroundStyle(.red) } }
                    }
                }
            }
            Section {
                Button("重置为默认", role: .destructive) {
                    Prefs7.setChannels(key, nil); selected = Prefs7.channels(key) ?? defaultSel()
                }
            }
        }.navigationTitle(title).searchable(text: $query, prompt: "搜索频道")
        .toolbar { EditButton() }
        .onAppear { selected = Prefs7.channels(key) ?? defaultSel() }
    }
    func defaultSel() -> [ChannelItem] {
        key == "homeChannelsV1" ? Prefs7.homeChannels : all
    }
    func save() { Prefs7.setChannels(key, selected) }
}
struct CustomSettingsPage: View {
    @EnvironmentObject var store: Store
    @State var hideHot = Prefs7.hideHot; @State var hideCommon = Prefs7.hideCommonScore
    @State var cats: [ZoneCategory] = ZoneStore.cached
    var homeAll: [ChannelItem] {
        // 足球优先：联赛频道（英超/西甲/德甲/意甲/法甲/欧冠/欧联/中超/世界杯）置顶可选
        var out = DqData.leagueChannels
        out += zones.map { ChannelItem(name: $0.name, path: $0.path) }
        for c in cats { for t in c.topics {
            let item = ChannelItem(name: t.name, path: t.zone.path)
            if !out.contains(where: { $0.path == item.path }) { out.append(item) }
        } }
        return out
    }
    var body: some View {
        List {
            Section("首页频道") {
                Toggle("隐藏固定「热帖」", isOn: $hideHot)
                    .onChange(of: hideHot) { _, v in Prefs7.hideHot = v }
                NavigationLink {
                    ChannelPickerPage(title: "首页频道", all: homeAll, key: "homeChannelsV1", limit: 20)
                } label: { Label("选择首页频道（上限20）", systemImage: "house") }
                NavigationLink {
                    ChannelPickerPage(title: "热帖来源版块", all: Prefs7.allHotBoards,
                                      key: "hotBoardsChannelsV1", limit: 10)
                } label: { Label("热帖来源版块", systemImage: "flame") }
            }
            Section("专区频道") {
                NavigationLink { ZoneCategoryPickerPage(cats: cats) } label: {
                    Label("专区类别顺序", systemImage: "square.grid.2x2")
                }
            }
            Section("评分频道") {
                Toggle("隐藏固定「虎扑评分」", isOn: $hideCommon)
                    .onChange(of: hideCommon) { _, v in Prefs7.hideCommonScore = v }
                NavigationLink {
                    ChannelPickerPage(title: "评分频道",
                                      all: Prefs7.allScoreGames.map { .init(name: $0.1, path: $0.0) },
                                      key: "scoreChannelsV1", limit: 20)
                } label: { Label("选择评分频道（上限20）", systemImage: "star") }
            }
        }.navigationTitle("自定义事项")
        .task {
            if cats.isEmpty, let h = await store.fetch("https://bbs.hupu.com/all-gambia") {
                cats = ZoneStore.parseCategories(h)
                if !cats.isEmpty { ZoneStore.cached = cats }
            }
            // 热帖来源与评分频道落到各自 key（ChannelPicker 通用存储的桥接）
            if let c = Prefs7.channels("hotBoardsChannelsV1") {
                Prefs7.setStrings("hotBoardsV1", c.map(\.path))
            }
            if let c = Prefs7.channels("scoreChannelsV1") {
                Prefs7.setStrings("scoreGamesV1", c.map(\.path))
            }
        }
        .onDisappear {
            if let c = Prefs7.channels("hotBoardsChannelsV1") {
                Prefs7.setStrings("hotBoardsV1", c.map(\.path))
            }
            if let c = Prefs7.channels("scoreChannelsV1") {
                Prefs7.setStrings("scoreGamesV1", c.map(\.path))
            }
        }
    }
}
struct ZoneCategoryPickerPage: View {
    let cats: [ZoneCategory]
    @State var selected: [String] = []
    var body: some View {
        List {
            Section("已选类别（至少1个，可排序）") {
                ForEach(selected, id: \.self) { id in
                    HStack { Text(cats.first { $0.cateId == id }?.name ?? id); Spacer()
                        if selected.count > 1 {
                            Button(role: .destructive) { selected.removeAll { $0 == id }; save() } label: {
                                Image(systemName: "minus.circle.fill") } } }
                }.onMove { f, t in selected.move(fromOffsets: f, toOffset: t); save() }
            }
            Section("全部类别") {
                ForEach(cats) { c in
                    Button {
                        if selected.contains(c.cateId) {
                            if selected.count > 1 { selected.removeAll { $0 == c.cateId } }
                        } else { selected.append(c.cateId) }
                        save()
                    } label: {
                        HStack { Text(c.name).foregroundStyle(.primary)
                            Text("\(c.topics.count) 专区").font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            if selected.contains(c.cateId) {
                                Image(systemName: "checkmark").foregroundStyle(.red) } }
                    }
                }
            }
            Section { Button("重置为全部类别", role: .destructive) {
                Prefs7.setStrings("zoneCategoriesV1", nil); selected = cats.map(\.cateId) } }
        }.navigationTitle("专区类别").toolbar { EditButton() }
        .onAppear { selected = Prefs7.zoneOrder ?? cats.map(\.cateId) }
    }
    func save() { Prefs7.setStrings("zoneCategoriesV1", selected) }
}
struct DefaultSettingsPage: View {
    @AppStorage("startTabV1") var startTab = 0
    @AppStorage("zoneSortV1") var zoneSort = ""
    @AppStorage("huzaiDefaultSort") var replySort = 0
    @AppStorage("scoreSortV1") var scoreSort = "brightest"
    @AppStorage("videoMutedV1") var muted = false
    @AppStorage("highRefreshV1") var highRefresh = true
    var body: some View {
        List {
            Section("默认事项") {
                Picker("默认启动页", selection: $startTab) {
                    Text("首页").tag(0); Text("专区").tag(1); Text("评分").tag(2); Text("我的").tag(3)
                }
                Picker("专区默认排序", selection: $zoneSort) {
                    Text("跟随服务器").tag(""); Text("最新回复").tag("最新回复")
                    Text("最新发布").tag("最新发布"); Text("24小时榜").tag("24小时榜")
                }
                Picker("帖子回复默认排序", selection: $replySort) {
                    Text("默认").tag(0); Text("最新").tag(1); Text("最热").tag(2)
                }
                Picker("评分评论默认排序", selection: $scoreSort) {
                    Text("最亮").tag("brightest"); Text("最晚").tag("latest"); Text("最早").tag("earliest")
                }
                Toggle("视频默认静音", isOn: $muted)
            }
            Section("显示") {
                Toggle("高刷新率（ProMotion 120Hz）", isOn: $highRefresh)
                Text("iOS 刷新率由系统调度，此开关记录偏好并请求高帧率渲染。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }.navigationTitle("默认事项")
    }
}

// MARK: - 主题 / 换图标
struct ThemeSettingsPage: View {
    @AppStorage("colorThemeV1") var theme = "blue"
    @AppStorage("huzaiAppearance") var appearance = 0
    var body: some View {
        List {
            Section("深浅模式") {
                Picker("外观", selection: $appearance) {
                    Text("跟随系统").tag(0); Text("浅色").tag(1); Text("深色").tag(2)
                }.pickerStyle(.segmented)
            }
            Section("色彩主题") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 5), spacing: 16) {
                    ForEach(Themes.all) { t in
                        Button { theme = t.id } label: {
                            VStack(spacing: 6) {
                                Circle().fill(t.id == "dynamic"
                                    ? AnyShapeStyle(AngularGradient(
                                        colors: [.red, .orange, .yellow, .green, .blue, .purple, .red],
                                        center: .center))
                                    : AnyShapeStyle(t.color))
                                    .frame(width: 44, height: 44)
                                    .overlay { if theme == t.id {
                                        Image(systemName: "checkmark").foregroundStyle(.white).bold() } }
                                Text(t.label).font(.caption)
                            }
                        }.buttonStyle(.plain)
                    }
                }.padding(.vertical, 8)
                Text("动态取色在 iOS 无壁纸取色对应物，以系统蓝近似。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }.navigationTitle("主题")
    }
}
struct IconSettingsPage: View {
    @State var msg = ""
    var body: some View {
        List {
            Section("应用图标") {
                Button { setIcon(nil, "经典") } label: {
                    HStack { Image(systemName: "app.fill"); Text("经典").foregroundStyle(.primary); Spacer()
                        if UIApplication.shared.alternateIconName == nil {
                            Image(systemName: "checkmark").foregroundStyle(.red) } }
                }
                Button { setIcon("Peek", "左侧探头") } label: {
                    HStack { Image(systemName: "app.badge"); Text("左侧探头").foregroundStyle(.primary); Spacer()
                        if UIApplication.shared.alternateIconName == "Peek" {
                            Image(systemName: "checkmark").foregroundStyle(.red) } }
                }
                if !msg.isEmpty { Text(msg).font(.caption).foregroundStyle(.secondary) }
            }
        }.navigationTitle("换图标")
    }
    func setIcon(_ name: String?, _ label: String) {
        guard UIApplication.shared.supportsAlternateIcons else { msg = "当前签名不支持换图标"; return }
        UIApplication.shared.setAlternateIconName(name) { err in
            msg = err == nil ? "已切换为\(label)" : "切换失败：\(err!.localizedDescription)"
        }
    }
}

// MARK: - 关于子页 / 引导
struct AboutSubPage: View {
    let title: String; let paragraphs: [String]
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(paragraphs.indices, id: \.self) { Text(paragraphs[$0]).font(.body) }
            }.frame(maxWidth: .infinity, alignment: .leading).padding()
        }.navigationTitle(title).navigationBarTitleDisplayMode(.inline)
    }
}
enum AboutTexts {
    static let privacy = [
        "虎仔 iOS 是非官方虎扑客户端，基于开源项目 Kanezikiiu/Huzai（GPL-3.0）移植，与虎扑官方无关。",
        "登录通过虎扑官方页面完成，登录 Cookie 仅保存在本机，不经过开发者服务器；本应用没有自有服务器。",
        "收藏、历史、屏蔽、草稿、设置等数据保存在本机；iCloud 同步与局域网互传均由你主动触发，内容不含登录 Cookie。",
        "崩溃日志默认关闭，开启后也只保存在本机，不自动上传。",
        "请遵守虎扑社区规则，妥善保管账号。"]
    static let disclaimer = [
        "帖子、评论、图片与视频等内容版权归虎扑及其用户所有，本应用仅作浏览工具，禁止商业用途。",
        "接口与网页结构可能变化，部分功能可能暂时不可用；写操作（发帖、评论、投票等）以服务端返回为准。",
        "使用本应用产生的账号风险由使用者自行承担。"]
    static let license = [
        "本应用基于 Kanezikiiu/Huzai，遵循 GNU General Public License v3.0 开源，完整许可文本随包附带（LICENSE 文件）。",
        "第三方组件：SwiftUI / UIKit / AVKit / Network（Apple 系统框架），Kotlin Multiplatform 共享层（Apache-2.0）。",
        "源码仓库：github.com/Cici0225/Huzai-ios，上游：github.com/Kanezikiiu/Huzai。"]
}
struct OnboardingPage: View {
    @Binding var done: Bool
    @State var step = 0
    @AppStorage("huzaiFontSize") var fontSize = 16.0
    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            switch step {
            case 0:
                Image(systemName: "bubble.left.and.bubble.right.fill").font(.system(size: 64))
                    .foregroundStyle(Themes.current.color)
                Text("欢迎使用虎仔").font(.title.bold())
                Text("虎扑网页版第三方客户端").foregroundStyle(.secondary)
                Button("开始设置") { step = 1 }.buttonStyle(.borderedProminent)
                Button("跳过全部") { done = true }
            case 1:
                Text("外观").font(.title2.bold())
                ThemeSettingsPage()
            case 2:
                Text("阅读字号").font(.title2.bold())
                Text("虎扑热帖标题预览文字").font(.system(size: fontSize))
                LiquidSlider(value: $fontSize, range: 12...22).padding(.horizontal, 40)
                Button("恢复默认") { fontSize = 16 }
            case 3:
                Text("首页频道").font(.title2.bold())
                ChannelPickerPage(title: "首页频道",
                                  all: zones.map { .init(name: $0.name, path: $0.path) },
                                  key: "homeChannelsV1", limit: 20)
            default:
                Text("评分频道").font(.title2.bold())
                ChannelPickerPage(title: "评分频道",
                                  all: Prefs7.allScoreGames.map { .init(name: $0.1, path: $0.0) },
                                  key: "scoreChannelsV1", limit: 20)
            }
            HStack(spacing: 6) {
                ForEach(0..<5) { i in
                    Circle().fill(i == step ? Themes.current.color : Color.gray.opacity(0.3))
                        .frame(width: 8, height: 8)
                }
            }
            if step > 0 {
                HStack {
                    Button("上一步") { step -= 1 }
                    Spacer()
                    Button(step == 4 ? "完成" : "下一步") {
                        if step == 4 {
                            if let c = Prefs7.channels("scoreChannelsV1") {
                                Prefs7.setStrings("scoreGamesV1", c.map(\.path))
                            }
                            done = true
                        } else { step += 1 }
                    }.buttonStyle(.borderedProminent)
                }.padding(.horizontal, 24)
            }
            Spacer()
        }.interactiveDismissDisabled(true)
    }
}

// MARK: - 局域网 WiFi 互传（Bonjour 发现 + TCP 长度前缀 JSON，合并/覆盖双语义）
enum SyncItems {
    static func payload() -> [String: Any] {
        let p = CloudSync.currentPayload()
        let enc = JSONEncoder()
        func json<T: Encodable>(_ v: T) -> String {
            (try? enc.encode(v)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
        }
        return ["schema": 1, "versionName": "1.18.0", "items": [
            "favorites": json(p.favorites), "history": json(p.history),
            "blockedAuthors": json(p.blockedAuthors), "blockedKeywords": json(p.blockedKeywords),
            "drafts": json(p.drafts),
            "homeChannels": json(Prefs7.homeChannels),
            "scoreGames": json(Prefs7.scoreGames.map(\.0)),
            "hotBoards": json(Prefs7.hotBoards.map(\.path)),
            "blacklist": json(Prefs7.blacklist)]]
    }
    static func apply(_ root: [String: Any]) -> String {
        guard J.int(root, "schema") == 1 else { return "数据格式不兼容，已拒绝" }
        let items = J.dict(root["items"]); let dec = JSONDecoder()
        func arr<T: Decodable>(_ k: String, _ t: T.Type) -> T? {
            J.str(items, k).data(using: .utf8).flatMap { try? dec.decode(t, from: $0) }
        }
        var notes: [String] = []
        // 合并类：本地在前去重追加
        if let v = arr("favorites", [SavedThread].self) {
            let local = LocalStore.load("favorites")
            let merged = local + v.filter { x in !local.contains { $0.id == x.id } }
            LocalStore.save("favorites", merged); notes.append("收藏合并 \(merged.count)")
        }
        if let v = arr("history", [SavedThread].self) {
            let local = LocalStore.load("history")
            let merged = Array((local + v.filter { x in !local.contains { $0.id == x.id } }).prefix(300))
            LocalStore.save("history", merged); notes.append("历史合并 \(merged.count)")
        }
        if let v = arr("blockedAuthors", [String].self) {
            PrefsFilter.blockedAuthors = Array(Set(PrefsFilter.blockedAuthors + v)).sorted()
            notes.append("屏蔽作者合并")
        }
        if let v = arr("blockedKeywords", [String].self) {
            PrefsFilter.blockedKeywords = Array(Set(PrefsFilter.blockedKeywords + v)).sorted()
            notes.append("屏蔽关键词合并")
        }
        if let v = arr("drafts", [Draft].self) {
            let local = DraftStore.load()
            DraftStore.save(Array((local + v.filter { x in !local.contains { $0.id == x.id } }).prefix(50)))
            notes.append("草稿合并")
        }
        if let v = arr("blacklist", [[String: String]].self) {
            var local = Prefs7.blacklist
            for x in v where !local.contains(where: { $0["name"] == x["name"] }) { local.append(x) }
            Prefs7.blacklist = local; notes.append("黑名单合并")
        }
        // 覆盖类
        if let v = arr("homeChannels", [ChannelItem].self) {
            Prefs7.setChannels("homeChannelsV1", v); notes.append("首页频道覆盖")
        }
        if let v = arr("scoreGames", [String].self) {
            Prefs7.setStrings("scoreGamesV1", v); notes.append("评分频道覆盖")
        }
        if let v = arr("hotBoards", [String].self) {
            Prefs7.setStrings("hotBoardsV1", v); notes.append("热帖来源覆盖")
        }
        return notes.isEmpty ? "无可同步数据" : notes.joined(separator: "、")
    }
}
@MainActor final class WifiSyncModel: ObservableObject {
    @Published var status = "未开始"
    @Published var peers: [String] = []
    @Published var pending: [String: Any]? = nil
    private var listener: NWListener?
    private var browser: NWBrowser?
    private var results: [NWBrowser.Result] = []
    func startListening() {
        stop()
        do {
            let l = try NWListener(using: .tcp)
            l.service = NWListener.Service(name: UIDevice.current.name, type: "_huzai._tcp")
            l.newConnectionHandler = { [weak self] conn in
                Task { @MainActor in self?.receive(conn) }
            }
            l.stateUpdateHandler = { [weak self] st in
                Task { @MainActor in
                    if case .ready = st { self?.status = "等待接收中（\(UIDevice.current.name)）" }
                }
            }
            l.start(queue: .main); listener = l
            status = "正在开启接收…"
        } catch { status = "开启失败：\(error.localizedDescription)" }
    }
    func discover() {
        browser?.cancel(); peers = []; results = []
        let b = NWBrowser(for: .bonjour(type: "_huzai._tcp", domain: nil), using: .tcp)
        b.browseResultsChangedHandler = { [weak self] res, _ in
            Task { @MainActor in
                self?.results = Array(res)
                self?.peers = res.map {
                    if case .service(let name, _, _, _) = $0.endpoint { return name }
                    return "设备"
                }
                self?.status = res.isEmpty ? "未发现设备（需同一 WiFi）" : "发现 \(res.count) 台设备"
            }
        }
        b.start(queue: .main); browser = b
        status = "正在发现设备…"
    }
    func send(to index: Int) {
        guard let r = results[safe: index],
              let data = try? JSONSerialization.data(withJSONObject: SyncItems.payload()) else { return }
        let conn = NWConnection(to: r.endpoint, using: .tcp)
        var frame = Data()
        var len = UInt32(data.count).bigEndian
        frame.append(Data(bytes: &len, count: 4)); frame.append(data)
        conn.stateUpdateHandler = { [weak self] st in
            if case .ready = st {
                conn.send(content: frame, completion: .contentProcessed { err in
                    Task { @MainActor in
                        self?.status = err == nil ? "已发送，等待对方确认" : "发送失败"
                    }
                    conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { d, _, _, _ in
                        Task { @MainActor in
                            self?.status = d.flatMap { String(data: $0, encoding: .utf8) } ?? "对方无回执"
                        }
                        conn.cancel()
                    }
                })
            }
        }
        conn.start(queue: .main)
        status = "正在连接…"
    }
    func sendManual(host: String, port: UInt16 = 8765) {
        guard let data = try? JSONSerialization.data(withJSONObject: SyncItems.payload()) else { return }
        let conn = NWConnection(host: NWEndpoint.Host(host),
                                port: NWEndpoint.Port(rawValue: port)!, using: .tcp)
        var frame = Data(); var len = UInt32(data.count).bigEndian
        frame.append(Data(bytes: &len, count: 4)); frame.append(data)
        conn.stateUpdateHandler = { [weak self] st in
            if case .ready = st {
                conn.send(content: frame, completion: .contentProcessed { err in
                    Task { @MainActor in self?.status = err == nil ? "已发送（手动地址）" : "发送失败" }
                    conn.cancel()
                })
            } else if case .failed(let e) = st {
                Task { @MainActor in self?.status = "连接失败：\(e.localizedDescription)" }
            }
        }
        conn.start(queue: .main)
    }
    private func receive(_ conn: NWConnection) {
        conn.start(queue: .main)
        conn.receive(minimumIncompleteLength: 4, maximumLength: 4) { [weak self] d, _, _, _ in
            guard let d, d.count == 4 else { conn.cancel(); return }
            let len = d.withUnsafeBytes { $0.load(as: UInt32.self).bigEndian }
            guard len > 0, len <= 8_000_000 else { conn.cancel(); return }
            conn.receive(minimumIncompleteLength: Int(len), maximumLength: Int(len)) { body, _, _, _ in
                Task { @MainActor in
                    if let body, let obj = try? JSONSerialization.jsonObject(with: body) as? [String: Any] {
                        self?.pending = obj
                        self?.status = "收到同步请求，请确认"
                        self?.pendingConn = conn
                    } else { conn.cancel() }
                }
            }
        }
    }
    private var pendingConn: NWConnection?
    func confirmPending(_ accept: Bool) {
        guard let pending else { return }
        let result = accept ? SyncItems.apply(pending) : "对方已拒绝"
        status = accept ? "已接收：\(result)" : "已拒绝同步"
        pendingConn?.send(content: result.data(using: .utf8),
                          completion: .contentProcessed { _ in })
        pendingConn?.cancel(); pendingConn = nil; self.pending = nil
    }
    func stop() { listener?.cancel(); listener = nil; browser?.cancel(); browser = nil }
}
struct WifiSyncPage: View {
    @StateObject var model = WifiSyncModel()
    @State var manualHost = ""
    var body: some View {
        List {
            Section("接收") {
                Button("开始等待接收") { model.startListening() }
                Text("另一台设备在同一 WiFi 下选择本机推送，收到后需你确认才落地。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("发送") {
                Button("发现局域网设备") { model.discover() }
                ForEach(model.peers.indices, id: \.self) { i in
                    Button("推送到 \(model.peers[i])") { model.send(to: i) }
                }
                HStack {
                    TextField("手动输入对方 IP", text: $manualHost).keyboardType(.decimalPad)
                    Button("推送") { model.sendManual(host: manualHost) }
                        .disabled(manualHost.isEmpty)
                }
            }
            Section { Text(model.status).font(.caption) }
        }.navigationTitle("局域网互传")
        .alert("收到同步请求", isPresented: Binding(
            get: { model.pending != nil },
            set: { if !$0 { model.confirmPending(false) } })) {
            Button("拒绝", role: .cancel) { model.confirmPending(false) }
            Button("接收并合并") { model.confirmPending(true) }
        } message: {
            Text("收藏/历史/屏蔽/草稿/黑名单将合并，频道设置将覆盖。不含登录 Cookie。")
        }
        .onDisappear { model.stop() }
    }
}

// MARK: - 球队过滤 / 系统音量 / 附件
struct TeamFilterSheet: View {
    let teams: [String]; @Binding var selected: Set<String>
    @Environment(\.dismiss) var dismiss
    @State var query = ""
    var shown: [String] { query.isEmpty ? teams : teams.filter { $0.localizedCaseInsensitiveContains(query) } }
    var body: some View {
        NavigationStack {
            List {
                ForEach(shown, id: \.self) { t in
                    Button {
                        if selected.contains(t) { selected.remove(t) } else { selected.insert(t) }
                    } label: {
                        HStack { Text(t).foregroundStyle(.primary); Spacer()
                            if selected.contains(t) {
                                Image(systemName: "checkmark").foregroundStyle(.red) } }
                    }
                }
            }.navigationTitle("球队过滤").searchable(text: $query, prompt: "搜索球队")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("清除") { selected = [] }
                }
                ToolbarItem(placement: .topBarTrailing) { Button("完成") { dismiss() } }
            }
        }
    }
}
struct SystemVolumeView: UIViewRepresentable {
    func makeUIView(context: Context) -> MPVolumeView {
        let v = MPVolumeView(); v.showsRouteButton = false; v.alpha = 0.01
        return v
    }
    func updateUIView(_ v: MPVolumeView, context: Context) {}
}
enum MediaExtract {
    static func urls(_ html: String, exts: [String]) -> [URL] {
        var out: [URL] = []
        let pat = "https?://[^\"'\\s<>]+\\.(?:\(exts.joined(separator: "|")))(?:\\?[^\"'\\s<>]*)?"
        guard let r = try? NSRegularExpression(pattern: pat, options: .caseInsensitive) else { return [] }
        for m in r.matches(in: html, range: NSRange(html.startIndex..., in: html)) {
            if let g = Range(m.range, in: html), let u = URL(string: String(html[g])),
               !out.contains(u) { out.append(u) }
        }
        return out
    }
}
struct AttachmentRow: View {
    let html: String
    var body: some View {
        let videos = MediaExtract.urls(html, exts: ["mp4", "m3u8", "mov"])
        let audios = MediaExtract.urls(html, exts: ["mp3", "m4a", "aac", "wav"])
        VStack(alignment: .leading, spacing: 8) {
            ForEach(videos, id: \.absoluteString) { u in HuzaiVideoPlayer(url: u) }
            ForEach(audios, id: \.absoluteString) { u in
                HStack {
                    Image(systemName: "waveform")
                    Text(u.lastPathComponent).font(.caption).lineLimit(1)
                    Spacer()
                    Link("播放", destination: u).font(.caption)
                }
            }
        }
    }
}
