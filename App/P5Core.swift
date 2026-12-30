import SwiftUI

// P5 挂账：评分打分/取消、评分评论点亮/取消（对照安卓 HupuAccount games 写端点）、
// 发帖专区全量选择（256 专区，复用 ZoneStore 缓存/全量抓取）。
// 写端点要点（安卓实测注释）：score/save 走 /1/8.2.99（写死 8.0.99 被判版本过旧），
// comment light/cancelLight 走 /9/8.0.99，subjectId 必须用评论 commentKey.subjectId；
// 成功 code==1/200，401/LOGIN=未登录。评分评论发布（comment/m/publish）安卓实测被虎扑
// 限官方客户端、非 App 请求恒回「请使用客户端互动」故安卓已停用入口；本版按清单接通
// 输入与请求，服务端拒绝时如实把错误文案透传给用户，绝不假报成功。

enum GamesWrite {
    static func post(prefix: Int, version: String, path: String,
                     body: [String: Any], cookie: String) async -> [String: Any]? {
        guard let url = URL(string: "https://games.mobileapi.hupu.com/\(prefix)/\(version)/bplcommentapi\(path)"),
              let data = try? JSONSerialization.data(withJSONObject: body) else { return nil }
        var req = URLRequest(url: url); req.timeoutInterval = 20; req.httpMethod = "POST"
        req.httpBody = data
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/124.0 Safari/537.36",
                     forHTTPHeaderField: "User-Agent")
        req.setValue(UUID().uuidString, forHTTPHeaderField: "reqId")
        req.setValue("https://m.hupu.com/score/detail.html", forHTTPHeaderField: "Referer")
        req.setValue("https://m.hupu.com", forHTTPHeaderField: "Origin")
        if !cookie.isEmpty { req.setValue(cookie, forHTTPHeaderField: "Cookie") }
        guard let (d, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? true
        else { return nil }
        return (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
    }
    /// 返回 nil=成功，否则错误文案（对照安卓 gamesErrOf）
    static func err(_ o: [String: Any]?) -> String? {
        guard let o else { return "网络异常，请稍后再试" }
        let code = J.int(o, "code")
        if code == 1 || code == 200 { return nil }
        if J.str(o, "type") == "LOGIN" || code == 401 { return "请先在「我的」页登录" }
        let m = [J.str(o, "msg"), J.str(o, "message")].first { !$0.isEmpty }
        return m ?? "操作失败（code=\(code)）"
    }
    static func isVersionTooOld(_ o: [String: Any]?) -> Bool {
        guard let o else { return false }
        let t = J.str(o, "msg") + J.str(o, "message")
        return t.contains("版本过旧") || t.contains("升级到最新版本")
    }
    /// 版本过旧自愈（对照安卓 gamesWriteHealing/versionLadder，简化为内存阶梯不持久化）
    static func healing(prefix: Int, base: String, path: String,
                        body: [String: Any], cookie: String) async -> [String: Any]? {
        var o = await post(prefix: prefix, version: base, path: path, body: body, cookie: cookie)
        guard isVersionTooOld(o) else { return o }
        let p = base.split(separator: ".").map(String.init)
        guard p.count == 3, let major = Int(p[0]), let minor = Int(p[1]) else { return o }
        var ladder = (1...6).map { "\(major).\(minor + $0).\(p[2])" }
        ladder += ["\(major + 1).\(minor).\(p[2])", "\(major + 2).\(minor).\(p[2])"]
        for v in ladder {
            let r = await post(prefix: prefix, version: v, path: path, body: body, cookie: cookie)
            if r != nil && !isVersionTooOld(r) { return r }
            o = r
        }
        return o
    }
    /// 评分评论发布/回复（对照安卓 buildScorePublishBody/publishScoreComment）：
    /// 一级评论 parentCommentId/subjectId 传空；回复传被回复评论 id 与其自带 subjectId。
    /// images 必须是 URL 字符串数组（传对象服务端 JSON parse error，安卓实测）。
    static func publishScoreComment(bizType: String, bizNo: String, content: String,
                                    parentCommentId: String = "", subjectId: String = "",
                                    images: [String] = [], cookie: String) async -> String? {
        var body: [String: Any] = ["content": content,
                                   "outBizKey": ["outBizType": bizType, "outBizNo": bizNo],
                                   "subjectId": subjectId, "source": "m"]
        if !parentCommentId.isEmpty { body["parentCommentId"] = parentCommentId }
        if !images.isEmpty { body["images"] = images }
        return err(await healing(prefix: 1, base: "8.2.99", path: "/bpl/comment/m/publish",
                                 body: body, cookie: cookie))
    }
    /// 打分（可带评论）结果：分数与评论分开报，避免评论被拒时误报打分失败。
    struct ScoreSaveOutcome { var scoreError: String?; var commentError: String? }
    /// 对照安卓一体流：先 score/save 落分，成功后评论以一级评论发出（parent/subject 空）。
    static func scoreSaveWithComment(bizType: String, bizNo: String, score: Int,
                                     comment: String = "", cookie: String) async -> ScoreSaveOutcome {
        let e = err(await healing(prefix: 1, base: "8.2.99", path: "/bpl/score/save",
                                  body: ["outBizKey": ["outBizType": bizType, "outBizNo": bizNo],
                                         "score": score, "source": ""], cookie: cookie))
        guard e == nil else { return .init(scoreError: e, commentError: nil) }
        let text = comment.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return .init(scoreError: nil, commentError: nil) }
        let ce = await publishScoreComment(bizType: bizType, bizNo: bizNo, content: text,
                                           cookie: cookie)
        return .init(scoreError: nil, commentError: ce)
    }
    static func scoreSave(bizType: String, bizNo: String, score: Int,
                          comment: String = "", cookie: String) async -> String? {
        let o = await scoreSaveWithComment(bizType: bizType, bizNo: bizNo, score: score,
                                           comment: comment, cookie: cookie)
        if let e = o.scoreError { return e }
        if let e = o.commentError { return "已打 \(score) 分，但评论发布失败：\(e)" }
        return nil
    }
    static func scoreDelete(bizType: String, bizNo: String, cookie: String) async -> String? {
        err(await healing(prefix: 1, base: "8.0.99", path: "/bpl/user/record/comment/delete",
                          body: ["outBizType": bizType, "outBizNo": bizNo, "type": "score"],
                          cookie: cookie))
    }
    static func commentLight(subjectId: String, commentId: String, on: Bool,
                             cookie: String) async -> String? {
        err(await healing(prefix: 9, base: "8.0.99",
                          path: on ? "/bpl/comment/light" : "/bpl/comment/cancelLight",
                          body: ["commentKey": ["subjectId": subjectId, "commentId": commentId]],
                          cookie: cookie))
    }
}

/// 我的评分本地记录（服务端无匿名查询，本地为真源，登出不清——与安卓收藏态同口径简化）
enum MyScoreStore {
    static func get(_ key: String) -> Int {
        (UserDefaults.standard.dictionary(forKey: "myScores")?[key] as? NSNumber)?.intValue ?? 0
    }
    static func set(_ key: String, _ score: Int) {
        var d = UserDefaults.standard.dictionary(forKey: "myScores") ?? [:]
        if score > 0 { d[key] = score } else { d.removeValue(forKey: key) }
        UserDefaults.standard.set(d, forKey: "myScores")
    }
}

struct ScoreVoteView: View {
    let bizType: String; let bizNo: String
    /// 打分（及带评论）提交成功后回调，供宿主刷新评论流；旧调用点不传不受影响。
    var onSubmitted: (() -> Void)? = nil
    @EnvironmentObject var store: Store
    @State var my = 0; @State var picked = 0; @State var busy = false; @State var msg = ""
    @State var comment = ""
    var key: String { bizType + "/" + bizNo }
    var trimmedComment: String { comment.trimmingCharacters(in: .whitespacesAndNewlines) }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(my > 0 ? "我的评分 \(my) 分" : "为他打分").font(.subheadline.bold())
                Spacer()
                if my > 0 {
                    Button("取消评分", role: .destructive) { Task { await cancel() } }
                        .font(.caption).disabled(busy)
                }
            }
            HStack(spacing: 6) {
                ForEach(1...10, id: \.self) { s in
                    Button { picked = s } label: {
                        Text("\(s)").font(.subheadline.bold())
                            .frame(maxWidth: .infinity, minHeight: 36)
                            .background(s == picked ? Color.red
                                        : (s == my ? Color.red.opacity(0.35)
                                                   : Color.gray.opacity(0.15)),
                                        in: RoundedRectangle(cornerRadius: 8))
                            .foregroundStyle(s == picked ? .white : .primary)
                    }.buttonStyle(.plain).disabled(busy)
                }
            }
            // 打分带评论（对照安卓 ScorePanelOverlay：选分 + 选填评论 ≤500 字 + 确认一体提交）
            TextField("说点什么…（选填，随评分一起发布）", text: $comment, axis: .vertical)
                .lineLimit(1...3)
                .onChange(of: comment) { _, v in
                    if v.count > 500 { comment = String(v.prefix(500)) }
                }
                .padding(10)
                .background(Color.gray.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                .disabled(busy || !store.loggedIn)
            HStack {
                if !store.loggedIn {
                    Text("登录后可打分").font(.caption).foregroundStyle(.secondary)
                } else if !msg.isEmpty {
                    Text(msg).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button(busy ? "提交中…"
                       : (trimmedComment.isEmpty ? "确认打分" : "打分并发布评论")) {
                    Task { await vote() }
                }
                .buttonStyle(.borderedProminent).disabled(busy || picked == 0)
            }
        }.task { my = MyScoreStore.get(key); picked = my }
    }
    func vote() async {
        guard store.loggedIn else { msg = "请先在「我的」页登录"; return }
        guard picked > 0 else { msg = "先选一个分数"; return }
        busy = true; defer { busy = false }
        let o = await GamesWrite.scoreSaveWithComment(
            bizType: bizType, bizNo: bizNo, score: picked,
            comment: trimmedComment, cookie: store.cookie)
        if let e = o.scoreError { msg = e; return }
        my = picked; MyScoreStore.set(key, picked)
        if let e = o.commentError {
            // 分已落、评论被服务端拒（如限官方客户端）：如实分开说，保留输入不清空
            msg = "已打 \(picked) 分，但评论发布失败：\(e)"
            ToastCenter.shared.show(msg)
        } else {
            msg = trimmedComment.isEmpty ? "已打 \(picked) 分" : "已打 \(picked) 分，评论已发布"
            ToastCenter.shared.show(msg)
            comment = ""
        }
        onSubmitted?()
    }
    func cancel() async {
        guard store.loggedIn else { msg = "请先在「我的」页登录"; return }
        busy = true; defer { busy = false }
        if let e = await GamesWrite.scoreDelete(bizType: bizType, bizNo: bizNo,
                                                cookie: store.cookie) {
            msg = e
        } else {
            my = 0; picked = 0; MyScoreStore.set(key, 0); msg = "已取消评分"
        }
    }
}

/// 发帖专区全量选择：收藏优先 + 13 大类分组 + 搜索（数据复用 ZoneStore）
struct ZonePickerPage: View {
    @Binding var zonePath: String
    @Binding var zoneName: String
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    @State var cats: [ZoneCategory] = ZoneStore.cached
    @State var query = ""; @State var loading = false
    var total: Int { cats.reduce(0) { $0 + $1.topics.count } }
    var body: some View {
        List {
            if !ZoneStore.favorites.isEmpty && query.isEmpty {
                Section("收藏专区") { ForEach(ZoneStore.favorites) { row($0) } }
            }
            ForEach(cats) { c in
                let shown = query.isEmpty ? c.topics
                    : c.topics.filter { $0.name.localizedCaseInsensitiveContains(query) }
                if !shown.isEmpty {
                    Section(c.name) { ForEach(shown) { row($0) } }
                }
            }
            if cats.isEmpty && !loading {
                Section("常用专区") {
                    ForEach(zones) { z in
                        Button { pick(path: z.path, name: z.name) } label: {
                            HStack { Text(z.name).foregroundStyle(.primary); Spacer()
                                if zonePath == z.path {
                                    Image(systemName: "checkmark").foregroundStyle(.red) } }
                        }
                    }
                }
            }
        }
        .navigationTitle("选择专区（共 \(total) 个）").navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, prompt: "搜索专区")
        .overlay { if loading && cats.isEmpty { ProgressView() } }
        .task { await load() }
    }
    func row(_ t: TopicInfo) -> some View {
        Button { pick(path: t.zone.path, name: t.name) } label: {
            HStack(spacing: 10) {
                if let u = URL(string: t.logo), !t.logo.isEmpty {
                    RetryAsyncImage(url: u).frame(width: 28, height: 28)
                        .clipShape(RoundedRectangle(cornerRadius: 6)).clipped()
                }
                Text(t.name).foregroundStyle(.primary)
                Spacer()
                if zonePath == t.zone.path {
                    Image(systemName: "checkmark").foregroundStyle(.red)
                }
            }
        }
    }
    func pick(path: String, name: String) { zonePath = path; zoneName = name; dismiss() }
    func load() async {
        if !cats.isEmpty { return }
        loading = true; defer { loading = false }
        if let h = await store.fetch("https://bbs.hupu.com/all-gambia") {
            let c = ZoneStore.parseCategories(h)
            if !c.isEmpty { cats = c; ZoneStore.cached = c }
        }
    }
}
