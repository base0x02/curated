package local.curated.phone

import android.content.Context
import org.json.JSONObject
import java.io.File

/** Everything the phone keeps, in the app's private storage. */
class Store(context: Context) {
    private val root = context.filesDir
    private val library = File(root, "library")
    val videosDir = File(library, "videos")
    private val avatarsDir = File(library, "avatars")
    /** Long videos' thumbnails from the Mac, "<video id>.jpg". */
    private val postersDir = File(library, "posters")
    private val manifestFile = File(library, "manifest.json")
    private val playedFile = File(root, "played.json")
    private val pairingFile = File(root, "pairing.json")
    private val watchLaterFile = File(root, "watchlater.json")
    private val bookmarksFile = File(root, "bookmarks.json")
    /** Before positions synced: `{videoID: seconds}`. Only read, to carry them over into `positionMarksFile`. */
    private val positionsFile = File(root, "positions.json")
    private val positionMarksFile = File(root, "positionmarks.json")
    private val nowPlayingFile = File(root, "nowplaying.json")
    private val playbackRulesFile = File(root, "playbackrules.json")
    /** Suggested creators to add on the Mac at the next sync (`PendingFollow`). */
    private val pendingFollowsFile = File(root, "pendingfollows.json")

    @Synchronized
    fun loadPendingFollows(): List<PendingFollow> = runCatching {
        val array = org.json.JSONArray(pendingFollowsFile.readText())
        (0 until array.length()).map { PendingFollow.fromJson(array.getJSONObject(it)) }
    }.getOrDefault(emptyList())

    @Synchronized
    fun savePendingFollows(follows: List<PendingFollow>) {
        if (follows.isEmpty()) pendingFollowsFile.delete()
        else writeAtomically(pendingFollowsFile, org.json.JSONArray(follows.map { it.toJson() }).toString())
    }
    /** See Less and Snooze waiting for the next sync (`PendingRule`). */
    private val pendingRulesFile = File(root, "pendingrules.json")

    @Synchronized
    fun loadPendingRules(): List<PendingRule> = runCatching {
        val array = org.json.JSONArray(pendingRulesFile.readText())
        (0 until array.length()).map { PendingRule.fromJson(array.getJSONObject(it)) }
    }.getOrDefault(emptyList())

    @Synchronized
    fun savePendingRules(rules: List<PendingRule>) {
        if (rules.isEmpty()) pendingRulesFile.delete()
        else writeAtomically(pendingRulesFile, org.json.JSONArray(rules.map { it.toJson() }).toString())
    }

    /** Creators added from Add Creator while the Mac was out of reach (`PendingCreator`). */
    private val pendingCreatorsFile = File(root, "pendingcreators.json")
    /** The last add-creator form the Mac sent, so creators can be added while it's out of reach. */
    private val creatorFormFile = File(root, "creatorform.json")

    @Synchronized
    fun loadPendingCreators(): List<PendingCreator> = runCatching {
        val array = org.json.JSONArray(pendingCreatorsFile.readText())
        (0 until array.length()).map { PendingCreator.fromJson(array.getJSONObject(it)) }
    }.getOrDefault(emptyList())

    @Synchronized
    fun savePendingCreators(creators: List<PendingCreator>) {
        if (creators.isEmpty()) pendingCreatorsFile.delete()
        else writeAtomically(pendingCreatorsFile, org.json.JSONArray(creators.map { it.toJson() }).toString())
    }

    fun loadCreatorForm(): String? = runCatching { creatorFormFile.readText() }.getOrNull()

    fun saveCreatorForm(text: String?) {
        if (text == null) creatorFormFile.delete() else writeAtomically(creatorFormFile, text)
    }

    val prefs = context.getSharedPreferences("curated", Context.MODE_PRIVATE)

    init {
        videosDir.mkdirs()
        avatarsDir.mkdirs()
        postersDir.mkdirs()
    }

    fun loadManifest(): Manifest? =
        runCatching { Manifest.parse(manifestFile.readText()) }.getOrNull()

    fun saveManifest(text: String) = writeAtomically(manifestFile, text)

    fun videoFile(video: Video) = File(videosDir, "${video.id}.${video.fileExtension}")
    fun partialFile(video: Video) = File(videosDir, "${video.id}.${video.fileExtension}.part")
    fun avatarFile(username: String) = File(avatarsDir, "$username.jpg")
    fun posterFile(video: Video) = File(postersDir, "${video.id}.jpg")
    /** By name, for ArtworkProvider, which is only given a video's id. */
    fun posterFile(id: String) = File(postersDir, "$id.jpg")

    /** Only complete files count; downloads land as .part and are renamed when done. */
    fun isDownloaded(video: Video): Boolean = videoFile(video).let { it.exists() && (video.size <= 0 || it.length() == video.size) }

    /** Deletes files for videos the Mac no longer has (or that are no longer synced), and their posters. */
    fun removeVideosExcept(keep: Collection<Video>): Int {
        val names = keep.flatMap { listOf(videoFile(it).name, partialFile(it).name) }.toSet()
        val posters = keep.map { posterFile(it).name }.toSet()
        postersDir.listFiles().orEmpty().filter { it.name !in posters }.forEach { it.delete() }
        return videosDir.listFiles().orEmpty().count { it.name !in names && it.delete() && !it.name.endsWith(".part") }
    }

    fun removeAllVideos() {
        videosDir.listFiles().orEmpty().forEach { it.delete() }
        avatarsDir.listFiles().orEmpty().forEach { it.delete() }
        postersDir.listFiles().orEmpty().forEach { it.delete() }
        manifestFile.delete()
        // After any save still waiting to be written.
        val files = listOf(positionsFile, positionMarksFile, nowPlayingFile, playbackRulesFile)
        writer.execute { files.forEach { it.delete() } }
    }

    fun bytesUsed(): Long = library.walkTopDown().filter { it.isFile }.sumOf { it.length() }

    @Synchronized
    fun loadPlayed(): Map<String, PlayedMark> =
        runCatching { PlayedMark.fromJson(JSONObject(playedFile.readText())) }.getOrDefault(emptyMap())

    fun savePlayed(marks: Map<String, PlayedMark>) = writeLater(playedFile) { PlayedMark.toJson(marks).toString() }

    @Synchronized
    fun loadWatchLater(): Map<String, WatchLaterMark> =
        runCatching { WatchLaterMark.fromJson(JSONObject(watchLaterFile.readText())) }.getOrDefault(emptyMap())

    fun saveWatchLater(marks: Map<String, WatchLaterMark>) = writeLater(watchLaterFile) { WatchLaterMark.toJson(marks).toString() }

    @Synchronized
    fun loadBookmarks(): Map<String, WatchLaterMark> =
        runCatching { WatchLaterMark.fromJson(JSONObject(bookmarksFile.readText())) }.getOrDefault(emptyMap())

    fun saveBookmarks(marks: Map<String, WatchLaterMark>) = writeLater(bookmarksFile) { WatchLaterMark.toJson(marks).toString() }

    @Synchronized
    fun loadPositions(): Map<String, PositionMark> = runCatching {
        PositionMark.fromJson(org.json.JSONObject(positionMarksFile.readText()))
    }.getOrElse {
        // These had no dates before they synced. Date them long ago so any newer change wins.
        runCatching {
            val json = org.json.JSONObject(positionsFile.readText())
            json.keys().asSequence().associateWith { PositionMark(json.getDouble(it), java.time.Instant.EPOCH) }
        }.getOrDefault(emptyMap())
    }

    fun savePositions(marks: Map<String, PositionMark>) = writeLater(positionMarksFile) { PositionMark.toJson(marks).toString() }

    fun loadNowPlaying(): NowPlayingMark =
        runCatching { NowPlayingMark.fromJson(JSONObject(nowPlayingFile.readText())) }.getOrNull() ?: NowPlayingMark.NONE

    fun saveNowPlaying(mark: NowPlayingMark) = writeLater(nowPlayingFile) { mark.toJson().toString() }

    fun loadPlaybackRules(): PlaybackRules =
        runCatching { PlaybackRules.fromJson(JSONObject(playbackRulesFile.readText())) }.getOrNull() ?: PlaybackRules()

    fun savePlaybackRules(rules: PlaybackRules) = writeLater(playbackRulesFile) { rules.toJson().toString() }

    fun loadPairing(): Pairing? = runCatching { Pairing.fromJson(JSONObject(pairingFile.readText())) }.getOrNull()

    fun savePairing(pairing: Pairing?) {
        if (pairing == null) pairingFile.delete() else writeAtomically(pairingFile, pairing.toJson().toString())
    }

    /**
     * Marks and the other small files are saved off the main thread, in order, so marking a video watched never waits on
     * the disk. The maps passed in are never changed afterwards (the state holds a new map for each change).
     */
    private val writer = java.util.concurrent.Executors.newSingleThreadExecutor()

    private fun writeLater(file: File, text: () -> String) {
        writer.execute { writeAtomically(file, text()) }
    }

    @Synchronized
    private fun writeAtomically(file: File, text: String) {
        try {
            file.parentFile?.mkdirs()
            val tmp = File(file.parentFile, "${file.name}.tmp")
            tmp.writeText(text)
            if (!tmp.renameTo(file)) android.util.Log.w("Curated", "Couldn't replace ${file.name}")
        } catch (e: java.io.IOException) {
            android.util.Log.w("Curated", "Couldn't save ${file.name}: ${e.message}")
        }
    }
}
