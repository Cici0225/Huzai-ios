import SwiftUI
import Foundation

// P6: iCloud KVS 云同步（收藏/历史/屏蔽/草稿 + 时间戳冲突 newer-wins）
// 需签名含 iCloud KVS entitlement 才真正跨设备；侧载重签无 entitlement 时
// NSUbiquitousKeyValueStore 写入仅本机缓存，界面如实提示，不冒充已同步。
enum CloudSync {
    static let key = "huzaiSyncPayloadV1"
    static let tsKey = "huzaiSyncUpdatedAt"
    static var store: NSUbiquitousKeyValueStore { .default }

    static func currentPayload() -> SyncPayload {
        SyncPayload(favorites: LocalStore.load("favorites"), history: LocalStore.load("history"),
                    blockedAuthors: PrefsFilter.blockedAuthors,
                    blockedKeywords: PrefsFilter.blockedKeywords, drafts: DraftStore.load())
    }
    static func apply(_ p: SyncPayload) {
        LocalStore.save("favorites", p.favorites); LocalStore.save("history", p.history)
        PrefsFilter.blockedAuthors = p.blockedAuthors; PrefsFilter.blockedKeywords = p.blockedKeywords
        DraftStore.save(p.drafts)
    }
    @discardableResult
    static func push() -> String {
        guard let data = try? JSONEncoder().encode(currentPayload()) else { return "编码失败" }
        if data.count > 900_000 { return "数据 \(data.count / 1024)KB 超 iCloud KVS 上限，请用 JSON 导出" }
        let now = Date().timeIntervalSince1970
        store.set(data, forKey: key); store.set(now, forKey: tsKey)
        UserDefaults.standard.set(now, forKey: tsKey)
        let ok = store.synchronize()
        return ok ? "已推送云端（\(data.count / 1024)KB）" : "已写入本机缓存，云端同步待系统（可能缺 iCloud 权限）"
    }
    static func pull() -> String {
        store.synchronize()
        guard let data = store.data(forKey: key),
              let p = try? JSONDecoder().decode(SyncPayload.self, from: data) else {
            return "云端暂无数据（或本机无 iCloud 权限读不到）"
        }
        let remote = store.double(forKey: tsKey)
        let local = UserDefaults.standard.double(forKey: tsKey)
        if remote > 0 && local > remote { return "本机数据更新，未覆盖；先推送再拉取" }
        apply(p); UserDefaults.standard.set(remote, forKey: tsKey)
        return "已从云端拉取：收藏 \(p.favorites.count)、历史 \(p.history.count)、草稿 \(p.drafts.count)"
    }
}

struct CloudSyncSection: View {
    @State var msg = ""
    var kmpNote: String { "KMP 共享层已链入：" + HupuThreadDTO(tid: "0", title: "").kmpDetailUrl }
    var body: some View {
        Section {
            Button("推送到 iCloud") { msg = CloudSync.push() }
            Button("从 iCloud 拉取") { msg = CloudSync.pull() }
            Text(kmpNote).font(.caption).foregroundStyle(.secondary)
            if !msg.isEmpty { Text(msg).font(.caption) }
        } header: { Text("iCloud 云同步") } footer: {
            Text("同步收藏、浏览记录、屏蔽名单、草稿，不含登录 Cookie。冲突以较新为准。侧载签名若无 iCloud 权限则仅本机缓存。")
        }
    }
}
