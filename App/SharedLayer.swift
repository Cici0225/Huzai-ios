import Foundation
// Swift mirror of shared/commonMain Models.kt until KMP framework is linked via macOS CI.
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
enum HuzaiStage { static let version = "1.2.0"; static let note = "P1 core chain" }
