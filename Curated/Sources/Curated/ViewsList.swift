import Charts
import SwiftUI

/// One video from a creator's listing, downloaded or not.
struct ListedVideo: Identifiable, Hashable {
    let id: String
    var date: Date?
    var title: String?
    var views: Int?
}

/// `DownloadEngine.viewsList`'s answer.
struct ViewsListing {
    var videos: [ListedVideo] = []
    var error: String?
    /// YouTube's feed stops at the latest 15, so a long window may have more than it shows.
    var feedLimited = false
}

/// The average views of a creator's videos, and which ones stand well outside it.
///
/// View counts are lopsided (most videos near one level, a few far above), so the outliers are found on the log of
/// the views, around the median, with the median absolute deviation (MAD) as the spread: unlike the mean and standard
/// deviation, neither is dragged up by the very hits being looked for. A video is popular when its views are more than
/// `median × 10^(3σ)`, where σ = 1.4826 × MAD of log10(views) (1.4826 makes the MAD match a standard deviation for
/// normally spread values), and quiet when under `median ÷ 10^(3σ)`. The factor is never under 2, so a creator whose
/// videos all do about the same doesn't get "outliers" a few percent off. Needs at least 5 counted videos.
struct ViewStats {
    static let minimumVideos = 5
    static let sigmas = 3.0
    static let smallestFactor = 2.0

    let counted: Int
    let mean: Int
    let median: Int
    /// The bounds outside which a video stands out; nil with too few videos.
    let popularAbove: Int?
    let quietBelow: Int?

    init(_ views: [Int]) {
        counted = views.count
        guard !views.isEmpty else {
            mean = 0; median = 0; popularAbove = nil; quietBelow = nil
            return
        }
        mean = Int((Double(views.reduce(0, +)) / Double(views.count)).rounded())
        median = Int(Self.median(views.map(Double.init)).rounded())
        guard views.count >= Self.minimumVideos else {
            popularAbove = nil; quietBelow = nil
            return
        }
        let logs = views.map { log10(Double(max($0, 1))) }
        let center = Self.median(logs)
        let sigma = 1.4826 * Self.median(logs.map { abs($0 - center) })
        let spread = max(Self.sigmas * sigma, log10(Self.smallestFactor))
        popularAbove = Int(pow(10, center + spread).rounded())
        quietBelow = Int(pow(10, center - spread).rounded())
    }

    func isPopular(_ views: Int?) -> Bool { views.map { popularAbove != nil && $0 > popularAbove! } ?? false }
    func isQuiet(_ views: Int?) -> Bool { views.map { quietBelow != nil && $0 < quietBelow! } ?? false }

    private static func median(_ values: [Double]) -> Double {
        let sorted = values.sorted()
        let mid = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[mid - 1] + sorted[mid]) / 2 : sorted[mid]
    }
}

/// Right-clicking a creator's views button: every video posted in their day window with its views, newest listing
/// from TikTok or YouTube, with the average and the ones well above or below it.
struct ViewsListView: View {
    private var model: AppModel { .shared }
    @Environment(\.dismiss) private var dismiss
    let library: CreatorLibrary

    @State private var listing: ViewsListing?
    @State private var runner = ProcessRunner()
    /// nil: the creator's own download window.
    @State private var days: Int?
    static let otherWindows = [30, 60]
    @State private var sortOrder = [KeyPathComparator(\Row.sortViews, order: .reverse)]

    private var creator: Creator { library.creator }
    private var shownDays: Int { days ?? creator.days }
    private var form: VideoForm { creator.downloadsShorts ? .short : .long }

    struct Row: Identifiable {
        let id: String
        let date: Date?
        let title: String
        let views: Int?
        let status: String
        var sortViews: Int { views ?? -1 }
        var sortDate: Date { date ?? .distantPast }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                AvatarView(library: library, size: 36)
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(library.displayName) · Views").font(.headline)
                    Text("Videos posted in the last \(KeepButton.days(shownDays))"
                         + (creator.minViews.map { " · minimum \(compactViews($0)) views" } ?? ""))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Picker("Last", selection: $days) {
                    Text("Download Window (\(KeepButton.days(creator.days)))").tag(Int?.none)
                    // A window the same as the creator's would be listed twice.
                    ForEach(Self.otherWindows.filter { $0 != creator.days }, id: \.self) {
                        Text(KeepButton.days($0)).tag(Int?.some($0))
                    }
                }
                .fixedSize()
                .help("How far back to list videos")
            }
            content
            HStack {
                if let listing, listing.feedLimited {
                    Text("YouTube's feed lists only the latest 15 videos.").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if let floor = popularFloor {
                    Button("Use \(compactViews(floor)) as Minimum") {
                        model.setMinViews(floor, for: creator.id)
                    }
                    .help("Download only videos with at least \(compactViews(floor)) views, the least viewed of the popular ones")
                }
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(minWidth: 640, idealWidth: 700, minHeight: 640, idealHeight: 760)
        .task(id: days) {
            // A new choice stops the listing still running for the last one.
            runner.cancel()
            let runner = ProcessRunner()
            self.runner = runner
            listing = nil
            let settings = model.settings
            let result = await DownloadEngine.viewsList(creator, form: form, days: days, settings: settings, runner: runner)
            if !runner.isCancelled { listing = result }
        }
        .onDisappear { runner.cancel() }
    }

    @ViewBuilder private var content: some View {
        if let listing {
            let rows = rows(listing)
            let stats = ViewStats(rows.compactMap(\.views))
            if rows.isEmpty {
                ContentUnavailableView(listing.error == nil ? "No Videos in the Window" : "Couldn't List Videos",
                                       systemImage: "eye.slash",
                                       description: Text(listing.error ?? "Nothing posted in the last \(KeepButton.days(shownDays))."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                summary(stats, rows: rows)
                charts(rows: rows, stats: stats, listing: listing)
                table(rows.sorted(using: sortOrder), stats: stats)
                if let error = listing.error {
                    Text("The listing stopped early: \(error)").font(.caption).foregroundStyle(.orange).lineLimit(2)
                }
            }
        } else {
            VStack(spacing: 8) {
                ProgressView()
                Text("Listing \(library.displayName)'s videos…").foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func summary(_ stats: ViewStats, rows: [Row]) -> some View {
        let popular = rows.filter { stats.isPopular($0.views) }.compactMap(\.views)
        let quiet = rows.filter { stats.isQuiet($0.views) }.compactMap(\.views)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 18) {
                stat("Average", "\(compactViews(stats.mean)) views")
                stat("Typical (median)", "\(compactViews(stats.median)) views")
                stat("Videos", "\(rows.count)")
            }
            if stats.popularAbove == nil {
                Text("Too few videos with view counts to pick out popular ones (needs \(ViewStats.minimumVideos)).")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                HStack(spacing: 18) {
                    stat("Popular videos", popular.isEmpty ? "None"
                         : "\(popular.count) · \(compactViews(popular.min()!))+")
                        .foregroundStyle(popular.isEmpty ? AnyShapeStyle(.primary) : AnyShapeStyle(Color.orange))
                    stat("Quiet videos", quiet.isEmpty ? "None" : "\(quiet.count) · under \(compactViews(stats.quietBelow!))")
                }
                .help("Popular: over \(compactViews(stats.popularAbove!)) views. Quiet: under \(compactViews(stats.quietBelow!)). "
                      + "Worked out from the spread around the median on a log scale, so a few hits don't move it.")
            }
        }
    }

    /// Videos per view-count range, then the same ranges as videos per week over the listed span.
    private func charts(rows: [Row], stats: ViewStats, listing: ViewsListing) -> some View {
        let buckets = ViewBucket.make(rows.compactMap(\.views))
        let weeks = listedWeeks(rows: rows, listing: listing)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top, spacing: 16) {
                ViewsHistogram(title: "Videos", buckets: buckets, stats: stats,
                               value: { Double($0.count) }, format: { "\(Int($0)) video\(Int($0) == 1 ? "" : "s")" })
                ViewsHistogram(title: "Videos per week", buckets: buckets, stats: stats,
                               value: { Double($0.count) / weeks },
                               format: { String(format: "%.1f a week", $0) })
            }
            .frame(height: 150)
            if stats.popularAbove != nil {
                HStack(spacing: 12) {
                    legendSwatch(.accentColor, "Typical")
                    legendSwatch(.orange, "Popular")
                    legendSwatch(.gray, "Quiet")
                    Text("· per week over \(String(format: "%.1f", weeks)) weeks").foregroundStyle(.secondary)
                }
                .font(.caption)
            }
        }
    }

    /// The span the listing covers, in weeks: the window, or for a feed cut short, back to its oldest video.
    private func listedWeeks(rows: [Row], listing: ViewsListing) -> Double {
        var days = Double(shownDays)
        if listing.feedLimited, let oldest = rows.compactMap(\.date).min() {
            days = min(days, max(1, Date().timeIntervalSince(oldest) / 86_400))
        }
        return max(days / 7, 1.0 / 7)
    }

    private func legendSwatch(_ color: Color, _ label: String) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 10, height: 10)
            Text(label)
        }
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title3.weight(.semibold)).monospacedDigit()
        }
    }

    private func table(_ rows: [Row], stats: ViewStats) -> some View {
        Table(rows, sortOrder: $sortOrder) {
            TableColumn("Posted", value: \.sortDate) { row in
                Text(row.date?.formatted(date: .abbreviated, time: .omitted) ?? "–").monospacedDigit()
            }
            .width(min: 80, ideal: 95, max: 110)
            TableColumn("Video") { row in
                Text(row.title).lineLimit(1).help(row.title)
            }
            TableColumn("Views", value: \.sortViews) { row in
                HStack(spacing: 4) {
                    if stats.isPopular(row.views) {
                        Image(systemName: "flame.fill").foregroundStyle(.orange).help("Popular")
                    }
                    Spacer(minLength: 0)
                    Text(row.views?.formatted() ?? "–").monospacedDigit()
                }
                .foregroundStyle(stats.isQuiet(row.views) ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
            }
            .width(min: 90, ideal: 110, max: 140)
            TableColumn("Status") { row in
                Text(row.status).foregroundStyle(.secondary)
            }
            .width(min: 90, ideal: 120, max: 150)
        }
    }

    /// The listing joined with what's on disk: titles for videos the listing gave none, and each one's state.
    private func rows(_ listing: ViewsListing) -> [Row] {
        let onDisk = Dictionary((model.library(for: creator.id, form: form)?.videos ?? []).map { ($0.id, $0) },
                                uniquingKeysWith: { a, _ in a })
        return listing.videos.map { video in
            let local = onDisk[video.id]
            let title = [video.title, local?.title, local?.caption]
                .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first { !$0.isEmpty } ?? video.id
            let status: String
            if let local { status = model.isPlayed(local) ? "Watched" : "Downloaded" }
            else if model.played.contains(video.id) { status = "Watched" }
            else if let min = creator.minViews, (video.views ?? 0) < min { status = "Under minimum" }
            else { status = "Not downloaded" }
            return Row(id: video.id, date: video.date ?? local?.date, title: title, views: video.views ?? local?.viewCount,
                       status: status)
        }
    }

    /// The least-viewed popular video's views, rounded down to two significant figures, for a one-click minimum.
    private var popularFloor: Int? {
        guard let listing else { return nil }
        let rows = rows(listing)
        let stats = ViewStats(rows.compactMap(\.views))
        guard let least = rows.filter({ stats.isPopular($0.views) }).compactMap(\.views).min(), least >= 100 else { return nil }
        let scale = Int(pow(10, floor(log10(Double(least))) - 1))
        return least / scale * scale
    }
}

/// A range of view counts, on 1-2-5 steps (1K, 2K, 5K, 10K…), so lopsided counts spread over the chart.
struct ViewBucket: Identifiable {
    let lower: Int
    let upper: Int
    let count: Int
    var id: Int { lower }
    var label: String { compactViews(lower) }
    var range: String { "\(compactViews(lower))–\(compactViews(upper))" }

    /// Every step from the lowest count's to the highest's, empty ones included so the shape isn't squeezed.
    static func make(_ views: [Int]) -> [ViewBucket] {
        guard let low = views.min(), let high = views.max() else { return [] }
        // 1, 2, 5, 10, 20, 50… from the last one at or under the lowest count to the first one over the highest.
        var all: [Int] = []
        var decade = 1
        while all.last.map({ $0 <= high }) ?? true {
            all += [decade, decade * 2, decade * 5]
            decade *= 10
        }
        let start = all.lastIndex { $0 <= max(low, 1) } ?? 0
        let end = all.firstIndex { $0 > high } ?? all.count - 1
        let edges = Array(all[start...end])
        return zip(edges, edges.dropFirst()).map { lower, upper in
            // The first range also takes counts under it (0 views).
            ViewBucket(lower: lower, upper: upper, count: views.count { ($0 >= lower || lower == edges[0]) && $0 < upper })
        }
    }
}

/// A bar per view-count range. Popular ranges orange, quiet ones gray, as in the table; hovering shows the value.
struct ViewsHistogram: View {
    let title: String
    let buckets: [ViewBucket]
    let stats: ViewStats
    let value: (ViewBucket) -> Double
    let format: (Double) -> String
    @State private var hovered: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            Chart(buckets) { bucket in
                BarMark(x: .value("Views", bucket.label), y: .value(title, value(bucket)))
                    .foregroundStyle(color(bucket))
                    .cornerRadius(3)
                    .opacity(hovered == nil || hovered == bucket.label ? 1 : 0.5)
                    .annotation(position: .top, spacing: 2) {
                        if hovered == bucket.label {
                            VStack(spacing: 0) {
                                Text(format(value(bucket))).font(.caption2.weight(.semibold)).monospacedDigit()
                                Text("\(bucket.range) views").font(.caption2).foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 5).padding(.vertical, 2)
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Radius.small))
                            .fixedSize()
                        }
                    }
            }
            .chartXSelection(value: $hovered)
            .chartXAxis {
                AxisMarks { _ in AxisValueLabel().font(.caption2) }
            }
            .chartYAxis {
                AxisMarks(position: .leading) { _ in
                    AxisGridLine().foregroundStyle(.quaternary)
                    AxisValueLabel().font(.caption2)
                }
            }
            .chartPlotStyle { $0.padding(.top, 28) }
        }
        .frame(maxWidth: .infinity)
    }

    private func color(_ bucket: ViewBucket) -> Color {
        if let above = stats.popularAbove, bucket.lower > above { return .orange }
        if let below = stats.quietBelow, bucket.upper <= below { return .gray }
        return .accentColor
    }
}
