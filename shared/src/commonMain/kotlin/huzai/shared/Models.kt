package huzai.shared
// GPL-3.0 derivative of Kanezikiiu/Huzai data/HupuModels.kt (commonMain port, stage1)
data class HupuAuthor(val puid: String = "", val name: String = "", val url: String = "", val euid: String = "")
data class HupuTopic(val topicId: String = "", val name: String = "", val url: String = "")
data class HupuThread(
    val tid: String, val title: String, val fid: String = "", val cover: String? = null,
    val desc: String? = null, val lights: Int = 0, val replies: Int = 0, val read: Int = 0,
    val createdAt: Long = 0L, val createdAtText: String = "", val location: String = "",
    val hasVideo: Boolean = false, val video: String = "", val videoCover: String = "",
    val author: HupuAuthor? = null, val topic: HupuTopic? = null, val url: String = "",
) { val detailUrl: String get() = if (url.isNotEmpty()) url else "/$tid.html" }
data class HupuReply(
    val pid: String, val contentHtml: String = "", val floor: Int = 0, val lights: Int = 0,
    val totalReplies: Int = 0, val createdAtText: String = "", val isStarter: Boolean = false,
    val location: String = "", val author: HupuAuthor? = null, val quotePid: String = "",
    val videoUrl: String = "", val videoCover: String = "", val audioUrl: String = "",
    val audioDurationSec: Int = 0, val page: Int = 0,
) { val isSubReply: Boolean get() = quotePid.isNotEmpty() }
