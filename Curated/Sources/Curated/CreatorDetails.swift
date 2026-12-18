import AppKit
import SwiftUI

/// Creators & Downloads' inspector: the selected creator's settings as a standard form, or what can be done with
/// several selected at once.
struct CreatorInspector: View {
    private var model: AppModel { .shared }
    let libraries: [CreatorLibrary]
    let onRemove: ([CreatorLibrary]) -> Void

    var body: some View {
        if libraries.count == 1, let library = libraries.first {
            CreatorDetails(library: library) { onRemove([library]) }
                .id(library.id)
        } else if libraries.isEmpty {
            ContentUnavailableView("No Creator Selected", systemImage: "person.crop.circle",
                                   description: Text("Select a creator to see and change how their videos are downloaded."))
        } else {
            ContentUnavailableView {
                Label("\(libraries.count) Creators Selected", systemImage: "person.2")
            } actions: {
                Button("Download Now") { model.download(libraries.map(\.creator)) }
                    .disabled(model.isDownloading)
                Button("Remove…", role: .destructive) { onRemove(libraries) }
            }
        }
    }
}

/// One creator's settings: what to download, how many to keep, minimum views, category, See Less and Snooze, and
/// their actions.
private struct CreatorDetails: View {
    private var model: AppModel { .shared }
    let library: CreatorLibrary
    let onRemove: () -> Void
    @State private var editingKeep = false
    @State private var showingViews = false

    /// The live creator, so a change shows at once.
    private var creator: Creator { model.config.creators.first { $0.id == library.id } ?? library.creator }
    private var id: String { library.id }
    private var status: CreatorSummary { CreatorSummary(model: model, library: library) }

    var body: some View {
        Form {
            Section {
                header
            }
            Section("Download") {
                if creator.platform == .youtube && !creator.playlist {
                    Toggle("Shorts", isOn: Binding(get: { creator.shorts },
                                                   set: { model.setForms(shorts: $0, longForm: creator.longForm, for: id) }))
                        // One kind always stays on.
                        .disabled(creator.shorts && !creator.longForm)
                    Toggle("Long Videos", isOn: Binding(get: { creator.longForm },
                                                        set: { model.setForms(shorts: creator.shorts, longForm: $0, for: id) }))
                        .disabled(creator.longForm && !creator.shorts)
                    if creator.longForm {
                        Toggle(isOn: Binding(get: { creator.longAsShort }, set: { model.setLongAsShort($0, for: id) })) {
                            Text("Show Long Videos in Short")
                            Text("They play in the short mixes and lists instead of the long ones, here and on your phones")
                        }
                    }
                }
                if creator.playlist {
                    LabeledContent("Videos") {
                        PlaylistLimitPicker(selection: Binding(get: { creator.playlistLimit },
                                                               set: { model.setPlaylistLimit($0, for: id) }))
                    }
                } else {
                    LabeledContent("Keep") {
                        Button(KeepRule(creator).summary(shorts: creator.downloadsShorts)) { editingKeep = true }
                            .popover(isPresented: $editingKeep, arrowEdge: .leading) {
                                KeepOptions(rule: Binding(get: { KeepRule(creator) }, set: { model.setKeep($0, for: id) }),
                                            shorts: creator.downloadsShorts, longForm: creator.downloadsLongForm)
                            }
                    }
                }
                if creator.downloadsLongForm {
                    Picker("Long Video Resolution", selection: Binding(get: { creator.longFormHeight },
                                                                       set: { model.setLongFormHeight($0, for: id) })) {
                        Text("Best").tag(Int?.none)
                        ForEach(Creator.longFormHeights, id: \.self) { Text("Up to \($0)p").tag(Optional($0)) }
                    }
                }
                Picker("Minimum Views", selection: Binding(get: { creator.minViews }, set: { model.setMinViews($0, for: id) })) {
                    Text("All Videos").tag(Int?.none)
                    ForEach(Set(MinViews.presets + [creator.minViews].compactMap { $0 }).sorted(), id: \.self) {
                        Text("\(compactViews($0))+").tag(Optional($0))
                    }
                }
                if !creator.playlist && creator.platform != .vine {
                    LabeledContent("") {
                        Button("See Views List…") { showingViews = true }
                    }
                }
                if !creator.playlist && !model.categories.isEmpty {
                    Picker("Category", selection: Binding(get: { model.category(creator.category)?.id },
                                                          set: { model.setCategory($0, for: id) })) {
                        Text("None").tag(UUID?.none)
                        ForEach(model.categories) { category in
                            Label(category.name, systemImage: category.symbol).tag(Optional(category.id))
                        }
                    }
                }
            }
            if !creator.playlist {
                Section {
                    Toggle(isOn: Binding(get: { creator.seeLess }, set: { model.setSeeLess($0, for: id) })) {
                        Text("See Less")
                        Text("Only the most-viewed new video from each \(KeepButton.days(creator.days)) window")
                    }
                    LabeledContent {
                        if creator.isSnoozed {
                            Button("Wake Up") { model.setSnoozed(false, for: id) }
                        } else {
                            Button("Snooze for \(KeepButton.days(model.settings.snoozeDays))") { model.setSnoozed(true, for: id) }
                        }
                    } label: {
                        Text("Snooze")
                        Text(creator.snoozedUntil.map { "Not downloading until \($0.formatted(date: .abbreviated, time: .omitted))" }
                             ?? "Stop downloading them for a while")
                    }
                } header: {
                    Text("Take a Break")
                }
            }
            Section {
                Button("Download Now") {
                    if creator.downloadsShorts { model.download([creator]) } else { model.pickLongDownload([creator]) }
                }
                .disabled(model.isDownloading || creator.isSnoozed)
                if creator.canPickOlderLong {
                    Button("Older Long Videos…") { model.pickOlderLong(creator) }
                        .disabled(model.isDownloading)
                }
                Menu("More") {
                    CreatorMenuItems(library: library, onRemove: onRemove)
                }
            }
        }
        .formStyle(.grouped)
        .sheet(isPresented: $showingViews) { ViewsListView(library: library) }
    }

    private var header: some View {
        HStack(spacing: 12) {
            AvatarView(library: library, size: 52)
            VStack(alignment: .leading, spacing: 2) {
                Text(library.displayName).font(.headline).lineLimit(2)
                Text(creator.playlist ? "YouTube playlist" : "@\(creator.username) · \(creator.platform.name)")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                Group {
                    Text("Unwatched: \(status.counts)")
                    status.checked.foregroundColor(.secondary)
                    if let note = status.breakText ?? status.waiting { Text(note) }
                    if let error = status.error { error.lineLimit(3) }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}

/// Add Creator: a username or a link, then what to download and keep, and a category.
struct AddCreatorSheet: View {
    private var model: AppModel { .shared }
    @Environment(\.dismiss) private var dismiss
    @State private var input = ""
    /// Picked for a bare username. A pasted link picks its own platform instead.
    @State private var chosenPlatform = Platform.tiktok
    /// nil: the default, whatever the last creator added was given (`lastKeep`).
    @State private var keep: KeepRule?
    @AppStorage("newCreatorKeepVideos") private var lastKeepVideos = 0
    @AppStorage("newCreatorKeepHistorical") private var lastKeepHistorical = false
    @State private var category: UUID?
    @State private var shorts = true
    @State private var longForm = false
    @State private var playlistLimit: Int?
    @State private var error: String?
    @State private var editingKeep = false

    /// TikTok or YouTube from a pasted link; nil for a bare username.
    private var detectedPlatform: Platform? {
        if input.range(of: #"(youtube\.com|youtu\.be)/"#, options: [.regularExpression, .caseInsensitive]) != nil { return .youtube }
        if input.range(of: #"tiktok\.com/"#, options: [.regularExpression, .caseInsensitive]) != nil { return .tiktok }
        return nil
    }

    private var platform: Platform { detectedPlatform ?? chosenPlatform }
    private var isPlaylist: Bool { Creator.playlistID(in: input) != nil }
    private var canAdd: Bool { !input.trimmingCharacters(in: .whitespaces).isEmpty }

    /// What a new creator starts with: the keep rule the last one was added with.
    private var lastKeep: KeepRule {
        KeepRule(days: model.settings.defaultDays, videos: lastKeepVideos > 0 ? lastKeepVideos : nil,
                 historical: lastKeepHistorical)
    }

    var body: some View {
        VStack(spacing: 0) {
            Text(isPlaylist ? "Add Playlist" : "Add Creator")
                .font(.headline)
                .padding(.top, 20)
            Form {
                Section {
                    TextField("Creator", text: $input, prompt: Text("@username, or a TikTok or YouTube link"))
                        .onSubmit { if canAdd { add() } }
                    if let detectedPlatform {
                        LabeledContent("Platform", value: isPlaylist ? "YouTube playlist" : detectedPlatform.name)
                    } else {
                        Picker("Platform", selection: $chosenPlatform) {
                            ForEach(Platform.addable) { Text($0.name).tag($0) }
                        }
                        .pickerStyle(.segmented)
                    }
                } footer: {
                    if let error { Text(error).foregroundStyle(.red) }
                }
                Section {
                    if platform == .youtube && !isPlaylist {
                        Toggle("Shorts", isOn: $shorts).disabled(shorts && !longForm)
                        Toggle("Long Videos", isOn: $longForm).disabled(longForm && !shorts)
                    }
                    if isPlaylist {
                        LabeledContent("Videos") { PlaylistLimitPicker(selection: $playlistLimit) }
                    } else {
                        LabeledContent("Keep") {
                            let shortsOn = platform != .youtube || shorts
                            Button((keep ?? lastKeep).summary(shorts: shortsOn)) { editingKeep = true }
                                .popover(isPresented: $editingKeep, arrowEdge: .trailing) {
                                    KeepOptions(rule: Binding(get: { keep ?? lastKeep }, set: { keep = $0 }),
                                                shorts: shortsOn, longForm: platform == .youtube && longForm)
                                }
                        }
                    }
                    if !model.categories.isEmpty && !isPlaylist {
                        Picker("Category", selection: $category) {
                            Text("None").tag(UUID?.none)
                            ForEach(model.categories) { Label($0.name, systemImage: $0.symbol).tag(Optional($0.id)) }
                        }
                    }
                }
            }
            .formStyle(.grouped)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(isPlaylist ? "Add Playlist" : "Add Creator", action: add)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canAdd)
            }
            .padding([.horizontal, .bottom], 20)
        }
        .frame(width: 460)
        .navigationTitle("Add Creator")
        .onAppear {
            shorts = model.form == .short
            longForm = model.form == .long
        }
    }

    private func add() {
        let keep = keep ?? lastKeep
        error = model.addCreator(input, platform: platform, keep: keep, category: model.category(category)?.id,
                                 shorts: shorts, longForm: longForm, playlistLimit: playlistLimit)
        guard error == nil else { return }
        // The next creator starts the same way (playlists have no keep rule).
        if !isPlaylist {
            model.settings.defaultDays = max(1, keep.days)
            lastKeepVideos = keep.videos ?? 0
            lastKeepHistorical = keep.historical
        }
        dismiss()
    }
}
