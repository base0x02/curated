import AppKit
import SwiftUI

/// Creators & Downloads: every creator in a table (click a column header to sort), the category filter above it, and
/// the totals and download buttons below. Selecting a creator shows their settings in the inspector; Add Creator is
/// the toolbar's primary action, and right-clicking a row (or several) has the rest.
struct ManageView: View {
    private var model: AppModel { .shared }
    @State private var search = ""
    @State private var removing: [CreatorLibrary] = []
    @State private var filter = CreatorFilter.all
    /// Only creators with long videos turned on (combined with the category filter).
    @State private var longOnly = false
    @AppStorage("groupCreatorsByCategory") private var grouped = false
    @AppStorage("creatorInspectorShown") private var inspectorShown = true
    @State private var selection = Set<String>()
    @State private var sortOrder = [KeyPathComparator(\CreatorRow.added)]
    @State private var editingCategories = false

    /// Creators in the chosen category whose name or handle contains the search text.
    private var shownLibraries: [CreatorLibrary] {
        var libraries = model.libraries
        switch filter {
        case .all: break
        case .uncategorized: libraries = model.uncategorizedLibraries
        case .playlists: libraries = model.playlistManageLibraries
        case .category(let id): if model.category(id) != nil { libraries = model.libraries(in: id) }
        }
        if longOnly { libraries = libraries.filter(\.creator.downloadsLongForm) }
        let query = search.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "@"))
        if !query.isEmpty {
            libraries = libraries.filter {
                $0.displayName.localizedStandardContains(query) || $0.creator.username.localizedStandardContains(query)
            }
        }
        return libraries
    }

    /// The shown creators as table rows, in the chosen order.
    private var rows: [CreatorRow] {
        let order = Dictionary(model.config.creators.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
        return shownLibraries.map { library in
            let long = library.creator.downloadsLongForm ? model.library(for: library.id, form: .long) : nil
            return CreatorRow(library: library, added: order[library.id] ?? .max,
                              name: library.displayName,
                              unwatched: (library.creator.downloadsShorts ? model.unplayedCount(library) : 0)
                                  + (long.map(model.unplayedCount) ?? 0),
                              checked: model.runState.creators[library.id]?.date ?? .distantPast)
        }
        .sorted(using: sortOrder)
    }

    /// The rows split by category, in the category bar's order, then No Category and Playlists; empty groups are left out.
    private var groups: [(title: String, rows: [CreatorRow])] {
        let rows = rows
        var groups = model.categories.map { category in
            (title: category.name, rows: rows.filter { $0.library.creator.category == category.id })
        }
        groups.append((title: "No Category",
                       rows: rows.filter { model.category($0.library.creator.category) == nil && !$0.library.creator.playlist }))
        groups.append((title: "Playlists", rows: rows.filter(\.library.creator.playlist)))
        return groups.filter { !$0.rows.isEmpty }
    }

    private var selectedLibraries: [CreatorLibrary] { model.libraries.filter { selection.contains($0.id) } }

    /// Vine's row heads the list while it's turned on, unless a filter or search leaves it out.
    private var showsVine: Bool {
        guard model.settings.vineEnabled, filter == .all, !longOnly else { return false }
        let query = search.trimmingCharacters(in: .whitespaces)
        return query.isEmpty || "Vine".localizedStandardContains(query)
    }

    var body: some View {
        VStack(spacing: 0) {
            CategoryBar(filter: $filter, longOnly: $longOnly, isEditing: $editingCategories)
                .padding(.top, 10)
            if showsVine {
                Divider()
                VineManageRow()
                    .padding(.horizontal, 16)
                    .padding(.vertical, 4)
            }
            Divider()
            if model.config.creators.isEmpty && !showsVine {
                ContentUnavailableView {
                    Label("No Creators Yet", systemImage: "person.2")
                } description: {
                    Text("Add the creators you actually want to watch. Curated downloads their recent videos so you can skip the feed.")
                } actions: {
                    Button("Add Creator…") { model.addingCreator = true }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if shownLibraries.isEmpty && !search.isEmpty {
                ContentUnavailableView.search(text: search)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if shownLibraries.isEmpty && longOnly {
                ContentUnavailableView("No Long-Video Creators Here", systemImage: "rectangle.stack",
                                       description: Text("Turn on Long Videos in a YouTube creator's details to download their long videos."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if shownLibraries.isEmpty {
                ContentUnavailableView("No Creators Here", systemImage: "person.2",
                                       description: Text("Pick a creator's category in their details."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                table
            }
            Divider()
            downloadBar
        }
        .navigationTitle("Creators & Downloads")
        .searchable(text: $search, placement: .toolbar, prompt: "Search creators")
        .inspector(isPresented: $inspectorShown) {
            CreatorInspector(libraries: selectedLibraries) { removing = $0 }
                .inspectorColumnWidth(min: 290, ideal: 320, max: 420)
        }
        .sheet(isPresented: Binding(get: { model.addingCreator }, set: { model.addingCreator = $0 })) {
            AddCreatorSheet()
        }
        // One dialog for the whole list rather than one per row, which redraw constantly while downloading.
        .confirmationDialog(removeTitle, isPresented: Binding(get: { !removing.isEmpty }, set: { if !$0 { removing = [] } })) {
            Button("Remove and Delete Videos", role: .destructive) { remove(removing, deleteFiles: true) }
            Button("Remove, Keep Videos on Disk") { remove(removing, deleteFiles: false) }
        } message: {
            Text(removing.count == 1 ? "They won't be downloaded anymore." : "They won't be downloaded anymore.")
        }
        .onChange(of: model.libraries.map(\.id)) { _, ids in selection.formIntersection(ids) }
        .onAppear {
            #if DEBUG
            // CURATED_TEST_PICK_LONG=1 opens the long-video picker, for tests.
            if ProcessInfo.processInfo.environment["CURATED_TEST_PICK_LONG"] != nil { model.pickLongDownload() }
            // CURATED_TEST_PICK_SUGGESTED=1 opens the suggestions picker (CURATED_TEST_SUGGESTIONS fakes the feed).
            if ProcessInfo.processInfo.environment["CURATED_TEST_PICK_SUGGESTED"] != nil { model.pickSuggested() }
            // CURATED_TEST_SELECT_CREATOR=<id> selects a creator, CURATED_TEST_ADD=1 opens Add Creator, for snapshots.
            if let id = ProcessInfo.processInfo.environment["CURATED_TEST_SELECT_CREATOR"] { selection = [id] }
            if ProcessInfo.processInfo.environment["CURATED_TEST_ADD"] != nil { model.addingCreator = true }
            #endif
        }
    }

    private var removeTitle: String {
        removing.count == 1 ? "Remove \(removing[0].displayName)?" : "Remove \(removing.count) Creators?"
    }

    private var table: some View {
        Table(of: CreatorRow.self, selection: $selection, sortOrder: $sortOrder) {
            TableColumn("Creator", value: \.name) { row in
                CreatorNameCell(library: row.library)
            }
            .width(min: 180, ideal: 220)
            TableColumn("Unwatched", value: \.unwatched) { row in
                let summary = CreatorSummary(model: model, library: row.library)
                VStack(alignment: .leading, spacing: 0) {
                    Text(summary.shortCounts ?? summary.longCounts ?? "")
                    if summary.shortCounts != nil, let long = summary.longCounts {
                        Text(long).font(.caption)
                    }
                }
                .monospacedDigit()
                .foregroundStyle(.secondary)
            }
            .width(min: 95, ideal: 110)
            TableColumn("Last Checked", value: \.checked) { row in
                CreatorCheckedCell(status: CreatorSummary(model: model, library: row.library))
            }
            .width(min: 140, ideal: 190)
            TableColumn("Keep") { row in
                Text(row.library.creator.playlist
                     ? row.library.creator.playlistLimit.map { "Newest \($0)" } ?? "All videos"
                     : KeepRule(row.library.creator).summary(shorts: row.library.creator.downloadsShorts))
                    .foregroundStyle(.secondary)
            }
            .width(min: 75, ideal: 95)
            TableColumn("Min Views") { row in
                Text(row.library.creator.minViews.map { "\(compactViews($0))+" } ?? "All")
                    .foregroundStyle(.secondary)
            }
            .width(min: 55, ideal: 65)
            TableColumn("Category") { row in
                let category = model.category(row.library.creator.category)
                Label(row.library.creator.playlist ? "Playlists" : category?.name ?? "None",
                      systemImage: row.library.creator.playlist ? "list.bullet.rectangle" : category?.symbol ?? "tray")
                    .foregroundStyle(category == nil ? .secondary : .primary)
            }
            .width(min: 95, ideal: 110)
            TableColumn("") { row in
                CreatorDownloadButton(creator: row.library.creator)
            }
            .width(28)
        } rows: {
            if grouped {
                ForEach(groups, id: \.title) { group in
                    Section {
                        ForEach(group.rows) { TableRow($0) }
                    } header: {
                        Text(group.title)
                    }
                }
            } else {
                ForEach(rows) { TableRow($0) }
            }
        }
        .contextMenu(forSelectionType: String.self) { ids in
            let libraries = model.libraries.filter { ids.contains($0.id) }
            if libraries.count == 1, let library = libraries.first {
                CreatorMenuItems(library: library) { removing = [library] }
            } else if !libraries.isEmpty {
                Button("Download \(libraries.count) Creators Now") { model.download(libraries.map(\.creator)) }
                    .disabled(model.isDownloading)
                Divider()
                Button("Remove \(libraries.count) Creators…", role: .destructive) { removing = libraries }
            }
        } primaryAction: { ids in
            // Double-click: show the details.
            selection = ids
            inspectorShown = true
        }
        .onDeleteCommand { if !selectedLibraries.isEmpty { removing = selectedLibraries } }
    }

    /// Sections for Short, Long, Suggested, Vine (while it's turned on) and Total, each headed by its mark and name, when it last
    /// downloaded, its numbers and a download button whose arrow pulses while that download runs.
    private var downloadBar: some View {
        // Full sections when they fit; otherwise just each one's mark, name and unwatched count (with the inspector open,
        // or Vine on, there may not be room), scrolling sideways as a last resort. Never wrapped letter by letter.
        return TimelineView(.periodic(from: .now, by: 30)) { context in
            ViewThatFits(in: .horizontal) {
                sections(compact: false, now: context.date)
                sections(compact: true, now: context.date)
                ScrollView(.horizontal, showsIndicators: false) { sections(compact: true, now: context.date) }
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 12)
        }
    }

    private func sections(compact: Bool, now: Date) -> some View {
        let short = model.libraries.flatMap(\.videos), long = model.longLibraries.flatMap(\.videos)
        let suggested = model.library(for: Creator.suggestions.id, form: .long)?.videos ?? []
        // A download from the suggestions picker is a long one, but its own button pulses for it.
        let suggesting = model.longPick?.kind == .suggested
        let vine = model.settings.vineEnabled
        let vines = model.vineLibraries.flatMap(\.videos)
        // Builds from before the per-form times fall back on the last download of any kind.
        let run = model.runState
        return HStack(spacing: 0) {
                downloadSection(compact: compact, "Short", mark: FormMark(name: "short", height: 24), videos: short, forms: [.short],
                                last: run.lastShortRun ?? run.lastRun, now: now,
                                help: "Download only short videos: TikTok, and YouTube Shorts",
                                disabled: !model.config.creators.contains(where: \.downloadsShorts),
                                action: model.downloadShortForm)
                Divider().frame(height: 44)
                downloadSection(compact: compact, "Long", mark: FormMark(name: "long", height: 24), videos: long, forms: [.long],
                                running: suggesting ? false : nil, last: run.lastLongRun ?? run.lastRun, now: now,
                                help: "Pick which new long videos to download: YouTube creators with them turned on, and playlists",
                                disabled: !model.config.creators.contains(where: \.downloadsLongForm),
                                action: { model.pickLongDownload() })
                Divider().frame(height: 44)
                downloadSection(compact: compact, "Suggested", mark: FormMark(name: "suggested", height: 24), videos: suggested, forms: [.long],
                                running: suggesting && model.isDownloading,
                                last: run.creators[Creator.suggestions.id]?.date, now: now,
                                help: "Pick from the long videos suggested on your YouTube home feed (signed in through "
                                    + "\(model.settings.youtubeCookieBrowser == .none ? "the browser picked in Settings" : model.settings.youtubeCookieBrowser.label))",
                                disabled: false, action: model.pickSuggested)
                Divider().frame(height: 44)
                if vine {
                    downloadSection(compact: compact, "Vine", mark: FormMark(name: "vine", height: 24), videos: vines, forms: [], vine: true,
                                    last: run.creators[Vine.feedID]?.date, now: now,
                                    help: "Top Vine back up to \(model.settings.vineBatchSize) unwatched",
                                    disabled: false, action: model.downloadVine)
                    Divider().frame(height: 44)
                }
                downloadSection(compact: compact, "Total", mark: FormMark(name: "all", height: 24), videos: short + long + vines,
                                forms: Set(VideoForm.allCases), vine: vine,
                                help: vine ? "Download everything: short and long videos, and Vines"
                                           : "Download everything: short and long videos",
                                disabled: model.config.creators.isEmpty && !vine,
                                action: model.downloadAll)
                Spacer(minLength: 0)
            }
        .fixedSize(horizontal: true, vertical: false)
    }

    /// One of the bar's sections: its mark and name with how long ago it last downloaded ("32m ago"), "120 videos · 45
    /// unwatched", "3h 10m · 2.1 GB", and a download button, Apple's download arrow, which pulses while a download of
    /// `forms` (and Vine, with `vine`) runs.
    private func downloadSection(compact: Bool = false, _ title: String, mark: some View, videos: [Video], forms: Set<VideoForm>,
                                 vine: Bool = false, running: Bool? = nil, last: Date? = nil, now: Date = Date(), help: String, disabled: Bool,
                                 action: @escaping () -> Void) -> some View {
        let running = running ?? (model.isDownloading && model.downloadingForms == forms && model.downloadingVine == vine)
        let unwatched = videos.count { !model.isPlayed($0) }
        let size = videos.reduce(Int64(0)) { $0 + $1.size }
        return HStack(spacing: compact ? 8 : 12) {
            mark
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(title).font(.callout.weight(.semibold))
                    if let last {
                        Text(timeAgo(last, now: now)).font(.callout).foregroundStyle(.secondary)
                            .help("Last downloaded \(last.formatted(date: .abbreviated, time: .shortened))")
                    }
                }
                Group {
                    if videos.isEmpty {
                        Text("No videos")
                    } else if compact {
                        Text("\(unwatched) unwatched")
                    } else {
                        Text("\(videos.count) video\(videos.count == 1 ? "" : "s") · \(unwatched) unwatched")
                        Text("\(formatLength(model.totalDuration(videos))) · \(size.formatted(.byteCount(style: .file)))")
                    }
                }
                .lineLimit(1)
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
            }
            Button(action: action) {
                Image(systemName: "arrow.down.circle")
                    .font(.system(size: 20))
                    .symbolEffect(.pulse, options: .repeating, isActive: running)
                    .foregroundStyle(running ? Color.accentColor : Color.primary)
                    .frame(width: 30, height: 30)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            // The running one stays enabled so its animation isn't dimmed; a second download can't start anyway.
            .disabled(disabled || (model.isDownloading && !running))
            .help(running ? (forms == [.long] && model.longPick != nil ? "Downloading… Click to see the videos" : "Downloading…")
                  : model.longPick?.shown == false ? "Another pick is downloading" : help)
            .accessibilityLabel("Download \(title == "Total" ? "everything" : title.lowercased() + " videos")")
        }
        .padding(.horizontal, compact ? 10 : 18)
    }


    private func remove(_ libraries: [CreatorLibrary], deleteFiles: Bool) {
        for library in libraries { model.removeCreator(library.id, deleteFiles: deleteFiles) }
        selection.subtract(libraries.map(\.id))
        // A search that only matched the removed creators goes back to the full list.
        if !search.isEmpty && shownLibraries.isEmpty { search = "" }
    }
}

/// A creator in the table, with what its columns sort by.
struct CreatorRow: Identifiable {
    let library: CreatorLibrary
    /// Its place in the order creators were added (config.json's order).
    let added: Int
    let name: String
    let unwatched: Int
    let checked: Date
    var id: String { library.id }
}

/// Which creators Creators & Downloads lists, picked from the category bar.
enum CreatorFilter: Hashable {
    case all, uncategorized, playlists
    case category(UUID)
}

extension KeepRule {
    /// "Last 3 days", "Newest 5", "Newest 5 + older".
    func summary(shorts: Bool) -> String {
        guard let videos, shorts else { return "Last \(KeepButton.days(days))" }
        return "Newest \(videos)\(historical ? " + older" : "")"
    }
}

/// The platform, avatar, name and @handle at the start of a creator's row.
struct CreatorNameCell: View {
    let library: CreatorLibrary

    var body: some View {
        let creator = library.creator
        HStack(spacing: 8) {
            Group {
                if creator.playlist {
                    FormMark(name: "all", height: 12).help("YouTube playlist")
                } else {
                    PlatformIcon(platform: creator.platform, size: 13)
                }
            }
            .frame(width: 16)
            AvatarView(library: library, size: 26)
            VStack(alignment: .leading, spacing: 0) {
                Text(library.displayName).lineLimit(1)
                if library.nickname != nil, !creator.playlist, !(creator.platform == .youtube && creator.username.hasPrefix("UC")) {
                    Text("@\(creator.username)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
        .padding(.vertical, 2)
        .help(library.displayName)
    }
}

/// When the creator was last checked, then any break, videos left under the minimum views, or error.
struct CreatorCheckedCell: View {
    let status: CreatorSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            status.checked
            if let note = status.breakText ?? status.waiting {
                Text(note).font(.caption).foregroundStyle(.secondary)
            }
            if let error = status.error {
                error.font(.caption).help(status.errorMessage ?? "")
            }
        }
        .lineLimit(1)
    }
}

/// A creator's download button: a spinner while downloading, a clock while queued.
struct CreatorDownloadButton: View {
    private var model: AppModel { .shared }
    let creator: Creator

    var body: some View {
        switch model.statuses[creator.id] ?? .idle {
        case .downloading: ProgressView().controlSize(.small)
        case .queued: Image(systemName: "clock").foregroundStyle(.secondary).help("Waiting to download")
        case .idle:
            // Long videos only (and playlists): pick which, as the download bar's Long does.
            Button {
                if creator.downloadsShorts { model.download([creator]) } else { model.pickLongDownload([creator]) }
            } label: {
                Image(systemName: "arrow.down.circle")
            }
            .buttonStyle(.borderless)
            .disabled(model.isDownloading || creator.isSnoozed)
            .help(creator.isSnoozed ? "Snoozed. Wake them up to download" : "Download now")
            .accessibilityLabel("Download \(creator.username) now")
        }
    }
}

/// What a creator's row and details say about it.
@MainActor struct CreatorSummary {
    let model: AppModel
    let library: CreatorLibrary
    private var creator: Creator { library.creator }
    private var id: String { library.id }

    /// Short videos: "3 of 12" unwatched.
    var shortCounts: String? {
        creator.downloadsShorts ? "\(model.unplayedCount(library)) of \(library.videos.count)" : nil
    }

    /// Long videos: "1 of 4 long" ("1 of 4" for a playlist).
    var longCounts: String? {
        guard creator.downloadsLongForm, let long = model.library(for: id, form: .long) else { return nil }
        return "\(model.unplayedCount(long)) of \(long.videos.count)\(creator.playlist ? "" : " long")"
    }

    /// "3 of 12" unwatched, with a "… long" part when long videos are on.
    var counts: String {
        var counts: [String] = []
        if creator.downloadsShorts { counts.append("\(model.unplayedCount(library)) of \(library.videos.count)") }
        if creator.downloadsLongForm, let long = model.library(for: id, form: .long) {
            counts.append(creator.playlist ? "\(model.unplayedCount(long)) of \(long.videos.count)"
                          : "\(model.unplayedCount(long)) of \(long.videos.count) long")
        }
        return counts.joined(separator: " · ")
    }

    /// "Snoozed until 26 Dec", "See Less: one video per 3 days".
    var breakText: String? {
        var parts: [String] = []
        if creator.isSnoozed, let until = creator.snoozedUntil {
            parts.append("Snoozed until \(until.formatted(date: .abbreviated, time: .omitted))")
        }
        if creator.seeLess { parts.append("See Less: one video per \(KeepButton.days(creator.days))") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// "12 under 500K views", when the last check left some for having too few.
    var waiting: String? {
        guard let minViews = creator.minViews, let waiting = model.runState.creators[id]?.belowMinViews, waiting > 0
        else { return nil }
        return "\(waiting) under \(compactViews(minViews)) views"
    }

    /// "13 hours ago, 0 new", or "Never".
    var checked: Text {
        guard let info = model.runState.creators[id] else { return Text("Never").foregroundColor(.secondary) }
        return Text("\(info.date.formatted(.relative(presentation: .named))), \(info.newVideos) new")
    }

    var errorMessage: String? { model.runState.creators[id]?.error }

    /// The last check's error: orange if some videos still came down, red if none did.
    var error: Text? {
        guard let info = model.runState.creators[id], let error = info.error else { return nil }
        return Text(error).foregroundColor(info.newVideos > 0 ? .orange : .red)
    }
}

/// A creator's right-click menu: Finder, their page, older long videos, See Less and Snooze, marking, trimming, removing.
struct CreatorMenuItems: View {
    private var model: AppModel { .shared }
    let library: CreatorLibrary
    let onRemove: () -> Void

    var body: some View {
        let creator = library.creator
        let id = library.id
        Button("Download Now") {
            if creator.downloadsShorts { model.download([creator]) } else { model.pickLongDownload([creator]) }
        }
        .disabled(model.isDownloading || creator.isSnoozed)
        if creator.canPickOlderLong {
            Button("Older Long Videos…") { model.pickOlderLong(creator) }
                .disabled(model.isDownloading)
        }
        Divider()
        Button("Show in Finder") {
            NSWorkspace.shared.open(Library.folder(for: id, settings: model.settings))
        }
        if creator.downloadsLongForm && !creator.playlist {
            Button("Show Long Videos in Finder") {
                NSWorkspace.shared.open(Library.folder(for: creator, form: .long, settings: model.settings))
            }
        }
        Button("Open on \(creator.platform.name)") {
            NSWorkspace.shared.open(creator.profileURL)
        }
        if !creator.playlist {
            Divider()
            Toggle(isOn: Binding(get: { creator.seeLess }, set: { model.setSeeLess($0, for: id) })) {
                Label("See Less", systemImage: CreatorBreak.seeLessSymbol)
            }
            if creator.isSnoozed {
                Button("Wake Up", systemImage: "alarm") { model.setSnoozed(false, for: id) }
            } else {
                Button("Snooze for \(KeepButton.days(model.settings.snoozeDays))", systemImage: CreatorBreak.snoozeSymbol) {
                    model.setSnoozed(true, for: id)
                }
            }
        }
        Divider()
        MarkAllMenuItems(model: model, library: creator.playlist ? model.library(for: id, form: .long) ?? library : library)
        if creator.keepsByCount, let extra = model.trimmableVideos([creator])[id]?.count {
            Divider()
            Button("Trim to \(KeepButton.videos(creator.keepVideos ?? 0)) Unwatched (\(extra) to Trash)…") {
                confirmTrim(model, creators: [creator])
            }
        }
        Divider()
        Button("Remove…", role: .destructive, action: onRemove)
    }
}

/// Vine's entry in the creator list, laid out like a creator's row. Its one setting is how many Vines each download
/// fetches; the authors come with whichever Vines those are.
struct VineManageRow: View {
    private var model: AppModel { .shared }

    var body: some View {
        let all = Vine.mixLibrary(model.vineLibraries)
        HStack(spacing: 12) {
            VineLogo(size: 18).frame(width: 26)
            // Round, where a creator's avatar would be.
            VineLogo(size: 40).clipShape(Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text("Vine").font(.headline)
                Text("Classics").foregroundStyle(.secondary)
            }
            .frame(width: 150, alignment: .leading)
            VStack(alignment: .leading, spacing: 1) {
                Text("\(model.unplayedCount(all)) unwatched of \(all.videos.count)"
                     + " · \(model.vineLibraries.count) creator\(model.vineLibraries.count == 1 ? "" : "s")")
                checkedText
            }
            .font(.caption)
            .lineLimit(1)
            .frame(minWidth: 150, maxWidth: .infinity, alignment: .leading)
            .help(model.runState.creators[Vine.feedID]?.error ?? "")
            Picker("Unwatched Vines to keep", selection: Binding(get: { model.settings.vineBatchSize },
                                                             set: { model.setVineBatchSize($0) })) {
                // Also lists a value set some other way (e.g. by editing config.json), so it never shows blank.
                ForEach(Set(Vine.batchSizes + [model.settings.vineBatchSize]).sorted(), id: \.self) {
                    Text("Keep \($0) unwatched").tag($0)
                }
            }
            .labelsHidden()
            .fixedSize()
            .help("How many unwatched Vines to keep. Each download fetches just enough new classics to get back to it")
            Group {
                switch model.statuses[Vine.feedID] ?? .idle {
                case .downloading: ProgressView().controlSize(.small)
                case .queued: Image(systemName: "clock").foregroundStyle(.secondary)
                case .idle:
                    Button(action: model.downloadVine) {
                        Image(systemName: "arrow.down.circle")
                            .font(.system(size: RowControl.iconSize))
                            .frame(width: RowControl.height, height: RowControl.height)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .disabled(model.isDownloading)
                    .help("Top up to \(model.settings.vineBatchSize) unwatched now")
                }
            }
            .frame(width: RowControl.height)
            Menu {
                Button("Open divine.video") { NSWorkspace.shared.open(Vine.classicsURL) }
                Divider()
                MarkAllMenuItems(model: model, library: all)
                if let extra = model.trimmableVideos([], vine: true)[Vine.feedID]?.count {
                    Divider()
                    Button("Trim to \(model.settings.vineBatchSize) Unwatched (\(extra) to Trash)…") {
                        confirmTrim(model, creators: [], vine: true)
                    }
                }
                Divider()
                Button("Turn Off Vine") { model.settings.vineEnabled = false }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.system(size: RowControl.iconSize))
                    .frame(width: RowControl.height, height: RowControl.height)
                    .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .padding(.vertical, 4)
    }

    /// "checked 13 hours ago, 25 new", then any error.
    private var checkedText: Text {
        guard let info = model.runState.creators[Vine.feedID] else { return Text("never downloaded").foregroundColor(.secondary) }
        let checked = Text("checked \(info.date.formatted(.relative(presentation: .named))), \(info.newVideos) new")
            .foregroundColor(.secondary)
        guard let error = info.error else { return checked }
        return Text("\(checked)\(Text(" · \(error)").foregroundColor(info.newVideos > 0 ? .orange : .red))")
    }
}

/// How many of a playlist's videos to download: all of them, or only the newest few.
struct PlaylistLimitPicker: View {
    @Binding var selection: Int?

    var body: some View {
        Picker("Videos", selection: $selection) {
            Text("All videos").tag(Int?.none)
            Divider()
            // Also lists a value set some other way (e.g. by editing config.json), so it never shows blank.
            ForEach(Set(Creator.playlistLimits + [selection].compactMap { $0 }).sorted(), id: \.self) {
                Text("Newest \($0)").tag(Int?.some($0))
            }
        }
        .labelsHidden()
        .fixedSize()
        .help("Download every video in the playlist, or only its newest ones (by upload date, whatever order the playlist is in). Videos already downloaded stay.")
    }
}

/// The Keep popover: two choices, each with its number, and the Historical checkbox for keeping by count.
struct KeepOptions: View {
    @Binding var rule: KeepRule
    let shorts: Bool
    let longForm: Bool
    /// The count to go back to when switching from days to videos.
    @State private var lastCount = 5

    private var byCount: Bool { rule.videos != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Keep").font(.headline)
            choice(selected: !byCount, select: { rule.videos = nil }) {
                Image(systemName: KeepButton.daysSymbol).frame(width: 22)
                Text("Videos from the last")
                stepper(Binding(get: { rule.days }, set: { rule.days = $0 }), in: 1...365, label: KeepButton.days)
                    .disabled(byCount)
            }
            VStack(alignment: .leading, spacing: 6) {
                choice(selected: byCount, select: { rule.videos = lastCount }) {
                    Image(systemName: KeepButton.videosSymbol).frame(width: 22)
                    Text("The newest")
                    stepper(Binding(get: { rule.videos ?? lastCount }, set: { rule.videos = $0; lastCount = $0 }),
                            in: 1...100, label: { "\($0) unwatched" })
                        .disabled(!byCount)
                }
                Toggle(isOn: Binding(get: { rule.historical }, set: { rule.historical = $0 })) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Historical")
                        Text("When there aren't enough new videos, also download older ones not yet downloaded")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .toggleStyle(.checkbox)
                .disabled(!byCount)
                .padding(.leading, 26)
            }
            .disabled(!shorts)
            if let footnote {
                Divider()
                Text(footnote)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if byCount && longForm {
                Divider()
                HStack {
                    Text("Long videos from the last")
                    stepper(Binding(get: { rule.days }, set: { rule.days = $0 }), in: 1...365, label: KeepButton.days)
                }
            }
        }
        .padding(16)
        .frame(width: 330)
        .onAppear { if let videos = rule.videos { lastCount = videos } }
    }

    private var footnote: String? {
        if !shorts { return "Keeping a number of videos is for short videos. Long videos are kept until you watch or delete them." }
        if byCount { return nil }
        return longForm ? "How far back to look for new videos. Long videos are kept until you watch or delete them."
                        : "How far back to look for new videos."
    }

    /// A radio button with its row; clicking anywhere on the row's text picks it.
    private func choice(selected: Bool, select: @escaping () -> Void, @ViewBuilder content: () -> some View) -> some View {
        HStack(spacing: 8) {
            Button(action: select) {
                Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                    .font(.system(size: 15))
                    .foregroundStyle(selected ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.secondary))
                    .frame(width: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            content()
        }
    }

    private func stepper(_ value: Binding<Int>, in range: ClosedRange<Int>, label: @escaping (Int) -> String) -> some View {
        HStack(spacing: 4) {
            Text(label(value.wrappedValue)).monospacedDigit().fontWeight(.semibold)
            Stepper("", value: value, in: range).labelsHidden()
        }
    }
}

/// The minimum view counts offered for a creator (here, and in the phones' add-creator form).
enum MinViews {
    static let presets = [5_000, 10_000, 20_000, 35_000, 50_000, 75_000, 100_000, 200_000, 500_000, 1_000_000]
}

/// Wording and symbols for a creator's keep rule.
enum KeepButton {
    static let daysSymbol = "square.and.arrow.down.badge.clock"
    static let videosSymbol = "square.and.arrow.down.on.square"

    static func days(_ n: Int) -> String { "\(n) day\(n == 1 ? "" : "s")" }
    static func videos(_ n: Int) -> String { "\(n) video\(n == 1 ? "" : "s")" }
}

/// "500K", "1.2M".
func compactViews(_ views: Int) -> String { views.formatted(.number.notation(.compactName)) }

/// The one height every button on a creator's row shares: the squircles (resolution, Keep, views), the category
/// glyph, and the download and More buttons, whose circles fill it.
enum RowControl {
    static let height: CGFloat = 30
    static let iconSize: CGFloat = 26
}

/// Category pills over the table: click one to show only its creators. The toolbar's View Options menu groups the
/// table by category, adds a category, and edits them: the pills wiggle like icons on iOS, clicking one edits or
/// deletes it, and dragging one onto another reorders them. That order is the sidebar's, and the phones'.
/// Without room for every name, the pills drop to their glyph, with the name on hover.
struct CategoryBar: View {
    private var model: AppModel { .shared }
    @Binding var filter: CreatorFilter
    @Binding var longOnly: Bool
    @Binding var isEditing: Bool
    @AppStorage("groupCreatorsByCategory") private var grouped = false
    @State private var editing: CategoryDraft?
    @State private var deleting: Category?
    /// The pill whose Edit/Delete choices are showing.
    @State private var actionsFor: UUID?
    /// While editing: the pill being dragged, how far it's moved, and the slot it would drop into. The bar keeps its
    /// layout during the drag (the pills it passes just slide aside), and is reordered once when it's let go.
    @State private var dragging: UUID?
    @State private var dragTranslation: CGFloat = 0
    @State private var dropIndex = 0
    /// The pills' frames when the drag started, which don't change until it ends.
    @State private var dragFrames: [UUID: CGRect] = [:]
    /// The dropped pill gliding from where it was let go into its slot.
    @State private var settling: UUID?
    @State private var settleOffset: CGFloat = 0
    @State private var pillFrames: [UUID: CGRect] = [:]
    /// Letting go of a drag also counts as a click on the pill; this tells the two apart.
    @State private var dragEnded = Date.distantPast

    var body: some View {
        HStack(spacing: 8) {
            ViewThatFits(in: .horizontal) {
                pills(showNames: true)
                pills(showNames: false)
                ScrollView(.horizontal, showsIndicators: false) { pills(showNames: false) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if isEditing {
                Button("Done") {
                    isEditing = false
                    actionsFor = nil
                }
                .help("Stop editing categories")
            }
            Menu {
                Toggle("Group by Category", isOn: $grouped)
                Toggle("Only Creators with Long Videos", isOn: $longOnly)
                Divider()
                Button("New Category…") { editing = CategoryDraft(nil) }
                Button(isEditing ? "Done Editing Categories" : "Edit Categories") {
                    isEditing.toggle()
                    actionsFor = nil
                }
                .disabled(model.categories.isEmpty && !isEditing)
            } label: {
                Label("View Options", systemImage: longOnly ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                    .labelStyle(.iconOnly)
            }
            .menuStyle(.button)
            .buttonStyle(.borderless)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Group, filter and edit categories")
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 10)
        // A deleted category, or the last uncategorized creator getting one, falls back to everyone.
        .onChange(of: model.categories) {
            if !isAvailable(filter) { filter = .all }
            if model.categories.isEmpty { isEditing = false }
        }
        .onChange(of: model.uncategorizedLibraries.count) { if !isAvailable(filter) { filter = .all } }

        .sheet(item: $editing) { draft in
            CategoryEditor(draft: draft)
        }
        .confirmationDialog("Delete \(deleting?.name ?? "")?",
                            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button("Delete Category", role: .destructive) { if let deleting { model.deleteCategory(deleting.id) } }
        } message: {
            Text("Its creators and videos stay — they just won't be in a category.")
        }
    }

    private func pills(showNames: Bool) -> some View {
        HStack(spacing: 6) {
            ForEach(Array(model.categories.enumerated()), id: \.element.id) { index, category in
                Group {
                    if isEditing {
                        editablePill(category, index: index, showName: showNames)
                    } else {
                        pill(title: category.name, count: model.libraries(in: category.id).count, symbol: category.symbol,
                             showName: showNames, for: .category(category.id))
                    }
                }
                // The dragged (or settling) pill passes over the others, not under them.
                .zIndex(dragging == category.id || settling == category.id ? 1 : 0)
            }
            if !model.categories.isEmpty, !model.uncategorizedLibraries.isEmpty, !isEditing {
                pill(title: "No Category", count: model.uncategorizedLibraries.count, symbol: "tray",
                     showName: showNames, for: .uncategorized)
            }
            if !model.playlistManageLibraries.isEmpty, !isEditing {
                pill(title: "Playlists", count: model.playlistManageLibraries.count, symbol: "list.bullet.rectangle",
                     showName: showNames, for: .playlists)
            }
        }
        .fixedSize()
        .coordinateSpace(name: "pills")
        .onPreferenceChange(PillFrames.self) { pillFrames = $0 }
    }

    /// With no pill chosen, everyone shows; clicking the chosen pill again goes back to that.
    private func pill(title: String, count: Int, symbol: String, showName: Bool, for pillFilter: CreatorFilter) -> some View {
        let selected = filter == pillFilter
        return Button {
            filter = selected && pillFilter != .all ? .all : pillFilter
        } label: {
            pillLabel(title: title, count: count, symbol: symbol, showName: showName, selected: selected)
        }
        .buttonStyle(.plain)
        .help(showName ? "Show only \(title)" : "\(title) (\(count))")
    }

    /// While editing: wiggles; click for Edit and Delete. Dragging it along the bar moves it where it's let go.
    private func editablePill(_ category: Category, index: Int, showName: Bool) -> some View {
        Button {
            if dragging == nil && Date().timeIntervalSince(dragEnded) > 0.3 { actionsFor = category.id }
        } label: {
            pillLabel(title: category.name, count: model.libraries(in: category.id).count, symbol: category.symbol,
                      showName: showName, selected: actionsFor == category.id || dragging == category.id)
        }
        .buttonStyle(.plain)
        // Everything holds still during a drag, so the pills don't move under the pointer.
        .modifier(Wiggle(seed: index, paused: dragging != nil))
        .scaleEffect(dragging == category.id ? 1.08 : 1)
        .shadow(color: .black.opacity(dragging == category.id ? 0.3 : 0), radius: 6, y: 2)
        .background(GeometryReader { geo in
            Color.clear.preference(key: PillFrames.self, value: [category.id: geo.frame(in: .named("pills"))])
        })
        .offset(x: offset(for: category.id))
        .animation(dragging == category.id ? nil : .snappy(duration: 0.2), value: dropIndex)
        .simultaneousGesture(
            DragGesture(minimumDistance: 3, coordinateSpace: .named("pills"))
                .onChanged { value in drag(category.id, by: value.translation.width) }
                .onEnded { _ in drop(category.id) }
        )
        .popover(isPresented: Binding(get: { actionsFor == category.id }, set: { if !$0 { actionsFor = nil } }),
                 arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 4) {
                Button("Edit…", systemImage: "pencil") {
                    actionsFor = nil
                    editing = CategoryDraft(category)
                }
                Button("Delete…", systemImage: "trash", role: .destructive) {
                    actionsFor = nil
                    deleting = category
                }
            }
            .buttonStyle(.borderless)
            .padding(10)
        }
        .help("Click to edit or delete \(category.name); drag to reorder")
    }

    private static let pillSpacing: CGFloat = 6

    /// The dragged pill follows the pointer; the ones between its old slot and the drop slot move over by its width.
    private func offset(for id: UUID) -> CGFloat {
        if id == settling { return settleOffset }
        guard let dragging, let width = dragFrames[dragging]?.width else { return 0 }
        if id == dragging { return dragTranslation }
        let ids = model.categories.map(\.id)
        guard let from = ids.firstIndex(of: dragging), let i = ids.firstIndex(of: id) else { return 0 }
        let shift = width + Self.pillSpacing
        if from < i && i <= dropIndex { return -shift }
        if dropIndex <= i && i < from { return shift }
        return 0
    }

    private func drag(_ id: UUID, by translation: CGFloat) {
        if dragging != id {
            actionsFor = nil
            settling = nil
            dragFrames = pillFrames
            dragging = id
            dropIndex = model.categories.firstIndex { $0.id == id } ?? 0
        }
        dragTranslation = translation
        guard let start = dragFrames[id] else { return }
        // The slot is decided by which pills' middles the dragged pill's middle has passed.
        let x = start.midX + translation
        let newIndex = model.categories.filter { $0.id != id && (dragFrames[$0.id]?.midX ?? 0) < x }.count
        if newIndex != dropIndex { dropIndex = newIndex }
    }

    /// Reorders the bar in one step, then lets the dropped pill glide from where it was let go into its slot.
    private func drop(_ id: UUID) {
        defer {
            dragEnded = Date()
            actionsFor = nil
        }
        guard let start = dragFrames[id] else {
            dragging = nil
            return
        }
        var order = model.categories.map(\.id)
        order.removeAll { $0 == id }
        order.insert(id, at: min(dropIndex, order.count))
        // Where the pill's slot will be: the bar's start plus the widths before it.
        let barStart = dragFrames.values.map(\.minX).min() ?? start.minX
        var slotMinX = barStart
        for other in order.prefix(while: { $0 != id }) {
            slotMinX += (dragFrames[other]?.width ?? 0) + Self.pillSpacing
        }
        let droppedAt = start.minX + dragTranslation
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) {
            model.setCategoryOrder(order)
            dragging = nil
            dragTranslation = 0
            settling = id
            settleOffset = droppedAt - slotMinX
        }
        DispatchQueue.main.async {
            withAnimation(.snappy(duration: 0.2)) { settleOffset = 0 }
        }
    }

    private func pillLabel(title: String, count: Int, symbol: String, showName: Bool, selected: Bool) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol)
            if showName {
                Text(title)
                Text("\(count)").foregroundStyle(selected ? AnyShapeStyle(.white.opacity(0.8)) : AnyShapeStyle(.secondary))
            }
        }
        .font(.callout)
        .lineLimit(1)
        .padding(.horizontal, showName ? 12 : 9)
        .padding(.vertical, 6)
        .foregroundStyle(selected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
        // A plain solid blue: the accent style can render see-through here, which shows a pill being dragged over.
        .background(selected ? AnyShapeStyle(Self.solidAccent) : AnyShapeStyle(.quaternary), in: Capsule())
        .contentShape(Capsule())
    }

    private static let solidAccent = Color(nsColor: NSColor.controlAccentColor.usingColorSpace(.sRGB) ?? .systemBlue)

    private func isAvailable(_ filter: CreatorFilter) -> Bool {
        switch filter {
        case .all: true
        case .uncategorized: !model.uncategorizedLibraries.isEmpty
        case .playlists: !model.playlistManageLibraries.isEmpty
        case .category(let id): model.category(id) != nil
        }
    }
}

/// Where each category pill sits, for working out where a dragged one lands.
private struct PillFrames: PreferenceKey {
    static let defaultValue: [UUID: CGRect] = [:]
    static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}

/// The iOS home-screen jiggle: a small rock back and forth, each pill a little out of step with its neighbors.
/// It holds still while being dragged.
private struct Wiggle: ViewModifier {
    let seed: Int
    var paused = false

    /// The tilt comes from the clock rather than a repeating animation, so pausing for a drag and picking up again
    /// can't leave a pill stuck mid-tilt.
    func body(content: Content) -> some View {
        TimelineView(.animation(paused: paused)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let cyclesPerSecond = 3.6 + Double(seed % 3) * 0.25
            let angle = paused ? 0 : sin(t * 2 * .pi * cyclesPerSecond + Double(seed) * 1.7) * 1.6
            content.rotationEffect(.degrees(angle))
        }
    }
}

struct CategoryDraft: Identifiable {
    let id = UUID()
    let categoryID: UUID?
    var name: String
    var symbol: String

    init(_ category: Category?) {
        categoryID = category?.id
        name = category?.name ?? ""
        symbol = category?.symbol ?? Category.defaultSymbol
    }
}

struct CategoryEditor: View {
    private var model: AppModel { .shared }
    @Environment(\.dismiss) private var dismiss
    @State var draft: CategoryDraft
    @State private var error: String?

    private let columns = Array(repeating: GridItem(.fixed(36), spacing: 6), count: 10)

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(draft.categoryID == nil ? "New Category" : "Edit Category").font(.headline)
            HStack(spacing: 10) {
                Image(systemName: draft.symbol)
                    .font(.title2)
                    .frame(width: 36, height: 36)
                    .background(Color.accentColor.opacity(0.2), in: RoundedRectangle(cornerRadius: Radius.control))
                TextField("Name, e.g. News", text: $draft.name)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(save)
            }
            Text("Icon").font(.subheadline).foregroundStyle(.secondary)
            ScrollView {
                LazyVGrid(columns: columns, spacing: 6) {
                    ForEach(Category.symbolChoices, id: \.self) { symbol in
                        Button {
                            draft.symbol = symbol
                        } label: {
                            Image(systemName: symbol)
                                .font(.system(size: 16))
                                .frame(width: 36, height: 36)
                                .background(symbol == draft.symbol ? Color.accentColor.opacity(0.35) : Color.secondary.opacity(0.08),
                                            in: RoundedRectangle(cornerRadius: Radius.control))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(symbol)
                    }
                }
            }
            .frame(height: 210)
            if let error {
                Text(error).font(.caption).foregroundStyle(.red)
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(draft.categoryID == nil ? "Create" : "Save", action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(draft.name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 440)
    }

    private func save() {
        error = model.saveCategory(draft.categoryID, name: draft.name, symbol: draft.symbol)
        if error == nil { dismiss() }
    }
}

/// How long ago `date` was, short: "just now", "32m ago", then rounded to the hour ("1h ago") and past a day to the
/// day ("2d ago").
func timeAgo(_ date: Date, now: Date = Date()) -> String {
    let seconds = max(0, now.timeIntervalSince(date))
    if seconds < 60 { return "just now" }
    if seconds < 3600 { return "\(Int(seconds / 60))m ago" }
    let hours = Int((seconds / 3600).rounded())
    if hours < 24 { return "\(hours)h ago" }
    let days = Int((seconds / 86400).rounded())
    if days >= 365 { return "\(days / 365)y ago" }
    return "\(max(1, days))d ago"
}

/// Every line logged by downloads this session, in its own window (Show Download Log in the File menu).
struct DownloadLogView: View {
    private var model: AppModel { .shared }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(model.log.enumerated()), id: \.offset) { i, line in
                        Text(line).font(.system(.caption, design: .monospaced)).textSelection(.enabled).id(i)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
            }
            .background(Color(nsColor: .textBackgroundColor))
            .overlay {
                if model.log.isEmpty {
                    ContentUnavailableView("Nothing logged yet", systemImage: "text.alignleft",
                                           description: Text("Downloads write what they're doing here."))
                }
            }
            .onAppear { proxy.scrollTo(model.log.count - 1, anchor: .bottom) }
            .onChange(of: model.log.count) { _, count in proxy.scrollTo(count - 1, anchor: .bottom) }
        }
        .frame(minWidth: 520, minHeight: 240)
    }
}

/// Asks before trimming creators kept by count down to their count (`AppModel.trimToKeep`), then does it.
@MainActor
func confirmTrim(_ model: AppModel, creators: [Creator], vine: Bool = false) {
    let plan = model.trimmableVideos(creators, vine: vine)
    let count = plan.values.reduce(0) { $0 + $1.count }
    let alert = NSAlert()
    guard count > 0 else {
        alert.messageText = "Nothing to trim"
        alert.informativeText = "Every creator kept by count (and Vine) has no more unwatched videos than its count."
        alert.runModal()
        return
    }
    let names = plan.keys.compactMap { $0 == Vine.feedID ? "Vine" : model.library(for: $0)?.displayName }.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    alert.messageText = "Trim \(count) unwatched video\(count == 1 ? "" : "s")?"
    alert.informativeText = "From \(names.formatted(.list(type: .and))). Each keeps its oldest unwatched videos, up to its count; "
        + "the rest go to the Trash and come out of the download history, so they download again later in their turn. "
        + "Watched and bookmarked videos stay."
    alert.addButton(withTitle: "Move to Trash")
    alert.addButton(withTitle: "Cancel")
    guard alert.runModal() == .alertFirstButtonReturn else { return }
    if model.trimToKeep(creators, vine: vine) == nil {
        let busy = NSAlert()
        busy.messageText = "A download is running"
        busy.informativeText = "Try again when it finishes."
        busy.runModal()
    }
}
