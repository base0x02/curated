import Foundation

/// Everything the phone keeps, in Application Support (videos are excluded from iCloud backups).
struct Store {
    let root: URL
    var library: URL { root.appendingPathComponent("library", isDirectory: true) }
    var videosDir: URL { library.appendingPathComponent("videos", isDirectory: true) }
    var avatarsDir: URL { library.appendingPathComponent("avatars", isDirectory: true) }
    /// Short videos this phone downloaded itself while away from the Mac, "<video id>.<ext>" (`Video.own`).
    var ownDir: URL { library.appendingPathComponent("own", isDirectory: true) }
    /// The videos in `ownDir`, as `[Video]`.
    private var ownVideosFile: URL { library.appendingPathComponent("ownvideos.json") }
    /// Where the phone's own downloads are made, before they're checked and moved into `ownDir`.
    var ownWorkDir: URL { library.appendingPathComponent("own-work", isDirectory: true) }
    /// Long videos' thumbnails from the Mac, "<video id>.jpg".
    var postersDir: URL { library.appendingPathComponent("posters", isDirectory: true) }
    private var manifestFile: URL { library.appendingPathComponent("manifest.json") }
    private var playedFile: URL { root.appendingPathComponent("played.json") }
    private var pairingFile: URL { root.appendingPathComponent("pairing.json") }
    private var watchLaterFile: URL { root.appendingPathComponent("watchlater.json") }
    private var bookmarksFile: URL { root.appendingPathComponent("bookmarks.json") }
    /// Before positions synced: `{videoID: seconds}`. Only read, to carry them over into `positionMarksFile`.
    private var positionsFile: URL { root.appendingPathComponent("positions.json") }
    private var positionMarksFile: URL { root.appendingPathComponent("positionmarks.json") }
    private var nowPlayingFile: URL { root.appendingPathComponent("nowplaying.json") }
    private var playbackRulesFile: URL { root.appendingPathComponent("playbackrules.json") }
    /// Suggested creators to add on the Mac at the next sync (`PendingFollow`).
    var pendingFollowsFile: URL { root.appendingPathComponent("pendingfollows.json") }

    func loadPendingFollows() -> [PendingFollow] {
        read([PendingFollow].self, from: pendingFollowsFile) ?? []
    }

    func savePendingFollows(_ follows: [PendingFollow]) {
        write(follows, to: pendingFollowsFile, with: .curated)
    }

    /// Creators added from Add Creator while the Mac was out of reach (`PendingCreator`).
    var pendingCreatorsFile: URL { root.appendingPathComponent("pendingcreators.json") }
    /// The last add-creator form the Mac sent, so creators can be added while it's out of reach.
    var creatorFormFile: URL { root.appendingPathComponent("creatorform.json") }

    func loadPendingCreators() -> [PendingCreator] {
        read([PendingCreator].self, from: pendingCreatorsFile) ?? []
    }

    func savePendingCreators(_ creators: [PendingCreator]) {
        write(creators, to: pendingCreatorsFile, with: .curated)
    }

    /// See Less and Snooze waiting for the next sync (`PendingRule`).
    var pendingRulesFile: URL { root.appendingPathComponent("pendingrules.json") }

    func loadPendingRules() -> [PendingRule] {
        read([PendingRule].self, from: pendingRulesFile) ?? []
    }

    func savePendingRules(_ rules: [PendingRule]) {
        write(rules, to: pendingRulesFile, with: .curated)
    }

    /// Saves marks off the main thread, in order, so marking a video watched doesn't hold up the next one starting.
    private static let writer = DispatchQueue(label: "local.curated.store", qos: .utility)

    private func write<T: Encodable>(_ value: T, to file: URL, with encoder: JSONEncoder) {
        Self.writer.async {
            do {
                try encoder.encode(value).write(to: file, options: .atomic)
            } catch {
                Diagnostics.log("Couldn't save \(file.lastPathComponent): \(error.localizedDescription)")
            }
        }
    }

    /// A JSON file's contents, or nil if it's missing or unreadable.
    private func read<T: Decodable>(_ type: T.Type, from file: URL, with decoder: JSONDecoder = .curated) -> T? {
        (try? Data(contentsOf: file)).flatMap { try? decoder.decode(type, from: $0) }
    }

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        root = base.appendingPathComponent("Curated", isDirectory: true)
        for dir in [videosDir, avatarsDir, postersDir, ownDir] {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var lib = library
        try? lib.setResourceValues(values)
    }

    func loadManifest() -> Manifest? {
        (try? Data(contentsOf: manifestFile)).flatMap { try? Manifest.decode($0) }
    }

    func saveManifest(_ data: Data) {
        try? data.write(to: manifestFile, options: .atomic)
    }

    func videoFile(_ video: Video) -> URL {
        (video.own == true ? ownDir : videosDir).appendingPathComponent("\(video.id).\(video.fileExtension)")
    }

    func loadOwnVideos() -> [Video] { read([Video].self, from: ownVideosFile) ?? [] }

    func saveOwnVideos(_ videos: [Video]) { write(videos, to: ownVideosFile, with: .curated) }

    /// Deletes the phone's own downloads not in `keep`. Returns how many went.
    func removeOwnVideos(except keep: [Video]) -> Int {
        let names = Set(keep.map { videoFile($0).lastPathComponent })
        let files = (try? FileManager.default.contentsOfDirectory(at: ownDir, includingPropertiesForKeys: nil)) ?? []
        return files.filter { !names.contains($0.lastPathComponent) }
            .filter { (try? FileManager.default.removeItem(at: $0)) != nil }
            .count
    }
    func partialFile(_ video: Video) -> URL { videosDir.appendingPathComponent("\(video.id).\(video.fileExtension).part") }
    func avatarFile(_ username: String) -> URL { avatarsDir.appendingPathComponent("\(username).jpg") }
    func posterFile(_ video: Video) -> URL { postersDir.appendingPathComponent("\(video.id).jpg") }

    /// Only complete files count; downloads land as .part and are renamed when done.
    func isDownloaded(_ video: Video) -> Bool {
        guard let size = fileSize(videoFile(video)) else { return false }
        return video.size <= 0 || size == video.size
    }

    func fileSize(_ url: URL) -> Int? {
        (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize
    }

    /// Deletes files for videos the Mac no longer has (or that are no longer synced), and their posters. Returns how
    /// many videos went.
    func removeVideos(except keep: [Video]) -> Int {
        let posters = Set(keep.map { posterFile($0).lastPathComponent })
        for file in (try? FileManager.default.contentsOfDirectory(at: postersDir, includingPropertiesForKeys: nil)) ?? []
        where !posters.contains(file.lastPathComponent) {
            try? FileManager.default.removeItem(at: file)
        }
        let names = Set(keep.flatMap { [videoFile($0).lastPathComponent, partialFile($0).lastPathComponent] })
        let files = (try? FileManager.default.contentsOfDirectory(at: videosDir, includingPropertiesForKeys: nil)) ?? []
        return files.filter { !names.contains($0.lastPathComponent) }
            .filter { (try? FileManager.default.removeItem(at: $0)) != nil }
            .filter { $0.pathExtension != "part" }
            .count
    }

    func removeAllVideos() {
        try? FileManager.default.removeItem(at: library)
        // After any position save still waiting to be written.
        let positionFiles = [positionsFile, positionMarksFile, nowPlayingFile, playbackRulesFile]
        Self.writer.async { for file in positionFiles { try? FileManager.default.removeItem(at: file) } }
        for dir in [videosDir, avatarsDir, postersDir, ownDir] {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
    }

    func bytesUsed() -> Int {
        let files = FileManager.default.enumerator(at: library, includingPropertiesForKeys: [.fileSizeKey])?
            .compactMap { $0 as? URL } ?? []
        return files.reduce(0) { $0 + (fileSize($1) ?? 0) }
    }

    func loadPlayed() -> [String: PlayedMark] {
        read([String: PlayedMark].self, from: playedFile) ?? [:]
    }

    func savePlayed(_ marks: [String: PlayedMark]) {
        write(marks, to: playedFile, with: JSONEncoder.curated)
    }

    func loadWatchLater() -> [String: WatchLaterMark] {
        read([String: WatchLaterMark].self, from: watchLaterFile) ?? [:]
    }

    func saveWatchLater(_ marks: [String: WatchLaterMark]) {
        write(marks, to: watchLaterFile, with: JSONEncoder.curated)
    }

    func loadBookmarks() -> [String: WatchLaterMark] {
        read([String: WatchLaterMark].self, from: bookmarksFile) ?? [:]
    }

    func saveBookmarks(_ marks: [String: WatchLaterMark]) {
        write(marks, to: bookmarksFile, with: JSONEncoder.curated)
    }

    func loadPositions() -> [String: PositionMark] {
        if let marks = read([String: PositionMark].self, from: positionMarksFile) { return marks }
        // These had no dates before they synced. Date them long ago so any newer change wins.
        let old = read([String: Double].self, from: positionsFile, with: JSONDecoder()) ?? [:]
        return old.mapValues { PositionMark(seconds: $0, at: Date(timeIntervalSince1970: 0)) }
    }

    func savePositions(_ marks: [String: PositionMark]) {
        write(marks, to: positionMarksFile, with: JSONEncoder.curated)
    }

    func loadNowPlaying() -> NowPlayingMark {
        read(NowPlayingMark.self, from: nowPlayingFile) ?? .none
    }

    func saveNowPlaying(_ mark: NowPlayingMark) {
        write(mark, to: nowPlayingFile, with: JSONEncoder.curated)
    }

    func loadPlaybackRules() -> PlaybackRules {
        read(PlaybackRules.self, from: playbackRulesFile) ?? PlaybackRules()
    }

    func savePlaybackRules(_ rules: PlaybackRules) {
        write(rules, to: playbackRulesFile, with: JSONEncoder.curated)
    }

    func loadPairing() -> Pairing? {
        read(Pairing.self, from: pairingFile, with: JSONDecoder())
    }

    func savePairing(_ pairing: Pairing?) {
        if let pairing {
            try? JSONEncoder().encode(pairing).write(to: pairingFile, options: .atomic)
        } else {
            try? FileManager.default.removeItem(at: pairingFile)
        }
    }
}
