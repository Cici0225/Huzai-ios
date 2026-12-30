import Foundation
import HuzaiShared
// KMP HuzaiShared framework linked (Actions #4 artifact); DTOs remain UI-facing mirror.
// GPL-3.0 derivative of Kanezikiiu/Huzai.
struct HupuAuthorDTO: Hashable { var puid = ""; var name = ""; var url = ""; var euid = "" }
struct HupuTopicDTO: Hashable { var topicId = ""; var name = ""; var url = "" }
struct HupuThreadDTO: Identifiable, Hashable {
    var tid: String; var title: String; var fid = ""; var cover: String?; var desc: String?
    var lights = 0; var replies = 0; var read = 0; var createdAt: Int64 = 0
    var createdAtText = ""; var location = ""; var hasVideo = false
    var author: HupuAuthorDTO?; var topic: HupuTopicDTO?; var url = ""
    var id: String { tid }
    var detailUrl: String { url.isEmpty ? "/\(tid).html" : url }
}
enum HuzaiStage { static let version = "1.18.0"; static let note = "P6 KMP linked + iCloud sync" }
extension HupuThreadDTO {
    // 真调用 KMP 共享模型，detailUrl 逻辑以 Kotlin commonMain 为准。
    var kmpDetailUrl: String {
        HupuThread(tid: tid, title: title, fid: fid, cover: cover, desc: nil,
                   lights: Int32(lights), replies: Int32(replies), read: Int32(read),
                   createdAt: createdAt, createdAtText: createdAtText, location: location,
                   hasVideo: hasVideo, video: "", videoCover: "",
                   author: author.map { HupuAuthor(puid: $0.puid, name: $0.name, url: $0.url, euid: $0.euid) },
                   topic: topic.map { HupuTopic(topicId: $0.topicId, name: $0.name, url: $0.url) },
                   url: url).detailUrl
    }
}
