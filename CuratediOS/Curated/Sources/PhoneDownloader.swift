import AVFoundation
import Foundation

/// Downloading creators' new short videos on the phone itself, for when the Mac is out of reach (Settings → Sync →
/// Download on This iPhone). It follows each creator's rules from the Mac (the manifest's `shortRules`, API 13, plus
/// `days`, `seeLess` and `snoozedUntil`) and only fetches posts newer than the newest video the Mac ever downloaded
/// for them, so it picks up where the Mac left off. yt-dlp runs in the app's own Python (`curated_dl.py`); YouTube's
/// challenge is solved in JavaScriptCore, and separate video and audio are joined with AVFoundation (no ffmpeg).
///
/// The videos it downloads are the phone's own (`Video.own`, in `library/own/`): the Mac doesn't know about them and
/// downloads the same ones at its next run, as it would have anyway. `AppState.runSync` never fetches the Mac's copy
/// of a video the phone already has, and drops an own video once the Mac has downloaded since without keeping it.
enum PhoneDownloader {
    /// A post found by a listing.
    struct Listed: Hashable {
        let id: String
        let date: Date
        let views: Int?
        let title: String?
    }

    /// Never more than this many new videos for one creator in one go.
    static let maxPerCreator = 15

    // MARK: Listing

    /// A creator's recent posts, newest first, back to about `since`.
    static func listRecent(_ rules: ShortRules, since: Date?, cacheDir: URL) async throws -> [Listed] {
        rules.isYouTube ? try await listYouTube(rules) : try await listTikTok(rules, since: since, cacheDir: cacheDir)
    }

    /// TikTok, through yt-dlp: newest first until a few posts older than `since` in a row (pinned posts come first).
    private static func listTikTok(_ rules: ShortRules, since: Date?, cacheDir: URL) async throws -> [Listed] {
        struct Reply: Decodable {
            struct Entry: Decodable { let id: String; let timestamp: Double?; let views: Int?; let title: String? }
            let entries: [Entry]
            let error: String?
        }
        let job: [String: Any] = ["handle": rules.handle, "stopBefore": since?.timeIntervalSince1970 ?? 0,
                                  "max": 40, "cacheDir": cacheDir.path]
        let reply = try JSONDecoder().decode(Reply.self, from: Data(try await Python.call("curated_dl", "list_tiktok", json(job)).utf8))
        if reply.entries.isEmpty, let error = reply.error { throw PythonError(message: error) }
        return reply.entries.compactMap { entry in
            entry.timestamp.map { Listed(id: entry.id, date: Date(timeIntervalSince1970: $0), views: entry.views, title: entry.title) }
        }
    }

    /// YouTube: the channel's Shorts feed (its "UUSH…" playlist), the latest 15 with dates and views, as the Mac reads it.
    private static func listYouTube(_ rules: ShortRules) async throws -> [Listed] {
        guard let channelID = rules.channelID, channelID.hasPrefix("UC") else {
            throw PythonError(message: "The Mac hasn't found this channel yet")
        }
        let feed = URL(string: "https://www.youtube.com/feeds/videos.xml?playlist_id=UUSH\(channelID.dropFirst(2))")!
        let (data, response) = try await URLSession.shared.data(from: feed)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 404 { return [] }  // never posted a Short
        guard status == 200 else { throw PythonError(message: "YouTube's Shorts feed answered HTTP \(status)") }
        let dates = ISO8601DateFormatter()
        return String(decoding: data, as: UTF8.self).components(separatedBy: "<entry>").dropFirst().compactMap { entry in
            guard let id = firstMatch(#"<yt:videoId>([^<]+)</yt:videoId>"#, in: entry),
                  let published = firstMatch(#"<published>([^<]+)</published>"#, in: entry).flatMap(dates.date(from:))
            else { return nil }
            return Listed(id: id, date: published,
                          views: firstMatch(#"<media:statistics views="(\d+)""#, in: entry).flatMap(Int.init),
                          title: firstMatch(#"<title>([^<]*)</title>"#, in: entry))
        }
    }

    // MARK: Choosing, as the Mac would

    /// Where a listing can stop: posts before this are never picked.
    static func listingStart(_ creator: Creator, rules: ShortRules, now: Date = Date()) -> Date? {
        let window = now.addingTimeInterval(-Double(creator.days) * 86_400)
        if rules.keepVideos != nil && creator.seeLess != true { return rules.newestDownload }
        return max(window, rules.newestDownload ?? .distantPast)
    }

    /// Which listed posts to download. `have` is the creator's short videos the Mac has (the manifest) plus the
    /// phone's own. Only posts newer than the Mac's newest download: older ones it already passed over.
    static func pick(_ listed: [Listed], creator: Creator, rules: ShortRules, seeLess: Bool, have: [Video],
                     played: Set<String>, bookmarked: Set<String>, now: Date = Date()) -> [Listed] {
        let window = now.addingTimeInterval(-Double(creator.days) * 86_400)
        let haveIDs = Set(have.map(\.id))
        var fresh = listed.filter { !haveIDs.contains($0.id) && !played.contains($0.id) }
        if let newest = rules.newestDownload { fresh = fresh.filter { $0.date > newest } }
        if let minViews = rules.minViews { fresh = fresh.filter { ($0.views ?? 0) >= minViews } }

        if seeLess {
            // One video per day window: the most viewed, and only while none from the window is here yet.
            guard !have.contains(where: { $0.date >= window }) else { return [] }
            return fresh.filter { $0.date >= window }.max { ($0.views ?? 0) < ($1.views ?? 0) }.map { [$0] } ?? []
        }
        if let keep = rules.keepVideos {
            // Kept by count: just enough to get back to `keep` unwatched (bookmarks don't count), new posts oldest first.
            let unwatched = have.count { !played.contains($0.id) && !bookmarked.contains($0.id) }
            let needed = min(keep - unwatched, maxPerCreator)
            guard needed > 0 else { return [] }
            let ordered = rules.newestDownload == nil ? fresh.sorted { $0.date > $1.date } : fresh.sorted { $0.date < $1.date }
            return Array(ordered.prefix(needed))
        }
        return Array(fresh.filter { $0.date >= window }.sorted { $0.date > $1.date }.prefix(maxPerCreator))
    }

    // MARK: Downloading

    struct NoVideo: LocalizedError {
        var errorDescription: String? { "a photo post, with no video" }
    }

    /// Downloads one post into `store.ownDir` and returns it as an own `Video` of `creator`.
    static func download(_ post: Listed, creator: Creator, rules: ShortRules, store: Store) async throws -> Video {
        struct Reply: Decodable {
            struct File: Decodable { let path: String; let vcodec: String?; let acodec: String? }
            struct Info: Decodable {
                let title: String?
                let description: String?
                let timestamp: Double?
                let duration: Double?
                let view_count: Int?
            }
            let ok: Bool
            let files: [File]
            let info: Info?
            let error: String?
            let log: [String]?
        }
        let work = store.ownWorkDir.appendingPathComponent(post.id, isDirectory: true)
        try? FileManager.default.removeItem(at: work)
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: work) }

        let url = rules.isYouTube ? "https://www.youtube.com/shorts/\(post.id)"
            : "https://www.tiktok.com/@\(rules.handle)/video/\(post.id)"
        let job: [String: Any] = ["url": url, "outdir": work.path, "name": post.id,
                                  "cacheDir": store.ownWorkDir.appendingPathComponent("cache").path]
        let reply = try JSONDecoder().decode(Reply.self, from: Data(try await Python.call("curated_dl", "download", json(job)).utf8))
        guard reply.ok, let first = reply.files.first else {
            let error = reply.error ?? "no file"
            if error.contains("Requested format is not available") { throw NoVideo() }
            Diagnostics.log("Phone download \(post.id) failed: \(error)\n" + (reply.log ?? []).suffix(8).joined(separator: "\n"))
            throw PythonError(message: error)
        }

        // Separate streams (no single file with both): join them without re-encoding.
        var file = URL(fileURLWithPath: first.path)
        if reply.files.count == 2 {
            let joined = work.appendingPathComponent("\(post.id).joined.mp4")
            try await join(video: URL(fileURLWithPath: reply.files[0].path), audio: URL(fileURLWithPath: reply.files[1].path), to: joined)
            file = joined
        }
        guard try await AVURLAsset(url: file).load(.isPlayable) else { throw PythonError(message: "the video won't play") }

        let ext = file.pathExtension.lowercased().isEmpty ? "mp4" : file.pathExtension.lowercased()
        let info = reply.info
        let caption = [info?.description, info?.title, post.title].compactMap { $0 }.first { !$0.isEmpty } ?? ""
        let video = Video(id: post.id, creator: creator.username,
                          date: info?.timestamp.map(Date.init(timeIntervalSince1970:)) ?? post.date,
                          caption: caption, duration: info?.duration, viewCount: info?.view_count ?? post.views,
                          size: store.fileSize(file) ?? 0, fileExtension: ext, own: true, downloadedAt: Date())
        let destination = store.videoFile(video)
        try? FileManager.default.removeItem(at: destination)
        try FileManager.default.moveItem(at: file, to: destination)
        return video
    }

    /// Puts a video-only and an audio-only file together in one MP4, copying the streams as they are.
    static func join(video: URL, audio: URL, to output: URL) async throws {
        let videoAsset = AVURLAsset(url: video), audioAsset = AVURLAsset(url: audio)
        guard let videoTrack = try await videoAsset.loadTracks(withMediaType: .video).first,
              let audioTrack = try await audioAsset.loadTracks(withMediaType: .audio).first
        else { throw PythonError(message: "missing the video or the sound") }
        let length = try await videoAsset.load(.duration)
        let audioLength = try await audioAsset.load(.duration)
        let composition = AVMutableComposition()
        guard let videoOut = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid),
              let audioOut = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
        else { throw PythonError(message: "couldn't join the video and sound") }
        try videoOut.insertTimeRange(CMTimeRange(start: .zero, duration: length), of: videoTrack, at: .zero)
        videoOut.preferredTransform = try await videoTrack.load(.preferredTransform)
        try audioOut.insertTimeRange(CMTimeRange(start: .zero, duration: min(length, audioLength)), of: audioTrack, at: .zero)
        guard let export = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetPassthrough) else {
            throw PythonError(message: "couldn't join the video and sound")
        }
        try? FileManager.default.removeItem(at: output)
        try await export.export(to: output, as: .mp4)
    }

    // MARK: Helpers

    private static func json(_ object: [String: Any]) throws -> String {
        String(decoding: try JSONSerialization.data(withJSONObject: object), as: UTF8.self)
    }

    private static func firstMatch(_ pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[range])
    }
}
