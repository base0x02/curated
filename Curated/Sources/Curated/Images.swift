import AVKit
import SwiftUI

struct AvatarView: View {
    let library: CreatorLibrary
    let size: CGFloat

    var body: some View {
        Group {
            if let url = library.avatar, let image = NSImage(contentsOf: url) {
                // A playlist's is its YouTube thumbnail, cropped to the middle.
                Image(nsImage: image).resizable().scaledToFill()
            } else if library.creator.playlist {
                ZStack {
                    Circle().fill(.quaternary)
                    FormMark(name: "all", height: size * 0.5)
                }
            } else {
                ZStack {
                    // Vine authors without a picture get Vine green.
                    Circle().fill(library.creator.platform == .vine ? Vine.green.gradient : Color.accentColor.gradient)
                    // A Vine author's username is a number, so their name's first letter.
                    Text(String((library.creator.platform == .vine ? library.displayName : library.creator.username).prefix(1)).uppercased())
                        .font(.system(size: size * 0.45, weight: .semibold))
                        .foregroundStyle(.white)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay {
            if library.creator.suggested {
                // Suggested creators: a dashed pink ring, not the platform's.
                Circle().strokeBorder(Suggested.pink,
                                      style: StrokeStyle(lineWidth: max(2, size / 18), lineCap: .round,
                                                         dash: [max(3, size / 9), max(2.5, size / 14)]))
            } else {
                Circle().strokeBorder(library.creator.platform.ring, lineWidth: max(1.5, size / 24))
            }
        }
        .overlay(alignment: .bottomTrailing) { CreatorBreak(creator: library.creator, size: size) }
    }
}

/// The badge on a creator's avatar while they're snoozed (Zzz) or seen less of (a turtle).
struct CreatorBreak: View {
    static let snoozeSymbol = "zzz"
    static let seeLessSymbol = "tortoise.fill"

    let creator: Creator
    let size: CGFloat

    var body: some View {
        if let symbol = creator.isSnoozed ? Self.snoozeSymbol : creator.seeLess ? Self.seeLessSymbol : nil {
            let badge = max(14, size * 0.42)
            Image(systemName: symbol)
                .font(.system(size: badge * 0.55, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: badge, height: badge)
                .background(creator.isSnoozed ? Color.indigo : Color.green, in: Circle())
                .overlay { Circle().strokeBorder(.background, lineWidth: max(1, badge / 10)) }
                .offset(x: badge * 0.2, y: badge * 0.15)
                .help(creator.isSnoozed ? "Snoozed until \(creator.snoozedUntil!.formatted(date: .abbreviated, time: .omitted))"
                                        : "See Less: one video per \(creator.days) day(s)")
                .accessibilityLabel(creator.isSnoozed ? "Snoozed" : "See Less")
        }
    }
}

/// A small platform mark: a music note with TikTok's cyan and magenta offsets, or YouTube's red play button.
/// Drawn from SF Symbols rather than the real logos.
struct PlatformIcon: View {
    let platform: Platform
    var size: CGFloat = 17

    var body: some View {
        Group {
            switch platform {
            case .tiktok:
                ZStack {
                    note.foregroundStyle(Platform.tikTokCyan).offset(x: -1.2, y: -1.2)
                    note.foregroundStyle(Platform.tikTokMagenta).offset(x: 1.2, y: 1.2)
                    note.foregroundStyle(.primary)
                }
            case .youtube:
                Image(systemName: "play.rectangle.fill")
                    .font(.system(size: size))
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, .red)
            case .vine:
                VineLogo(size: size)
            }
        }
        .help(label)
        .accessibilityLabel(label)
    }

    private var label: String {
        switch platform {
        case .tiktok: "TikTok"
        case .youtube: "YouTube Shorts"
        case .vine: "Vine"
        }
    }

    private var note: some View {
        Image(systemName: "music.note").font(.system(size: size, weight: .bold))
    }
}

extension Platform {
    /// TikTok's logo cyan; a deeper teal in light mode so text stays readable on white.
    static let tikTokCyan = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(srgbRed: 0x25 / 255, green: 0xF4 / 255, blue: 0xEE / 255, alpha: 1)
            : NSColor(srgbRed: 0x00 / 255, green: 0xA8 / 255, blue: 0xA2 / 255, alpha: 1)
    })
    static let tikTokMagenta = Color(red: 0xFE / 255, green: 0x2C / 255, blue: 0x55 / 255)

    /// Creator names in queues.
    var tint: Color {
        switch self {
        case .youtube: .red
        case .vine: Vine.green
        case .tiktok: Platform.tikTokCyan
        }
    }

    /// Avatar outline: YouTube red, Vine green, or TikTok's cyan-to-magenta.
    var ring: AnyShapeStyle {
        switch self {
        case .youtube: AnyShapeStyle(Color.red)
        case .vine: AnyShapeStyle(Vine.green)
        case .tiktok: AnyShapeStyle(LinearGradient(colors: [Platform.tikTokCyan, Platform.tikTokMagenta],
                                                   startPoint: .topLeading, endPoint: .bottomTrailing))
        }
    }
}

@MainActor
private let thumbnailCache = NSCache<NSURL, NSImage>()

struct ThumbnailView: View {
    let url: URL
    /// Where to take the frame from, when there's no poster image beside the video.
    var time: Double = 0.5
    @State private var image: NSImage?

    var body: some View {
        ZStack {
            Color.secondary.opacity(0.15)
            if let image {
                Image(nsImage: image).resizable().scaledToFill()
            }
        }
        .task(id: url) {
            if let cached = thumbnailCache.object(forKey: url as NSURL) {
                image = cached
                return
            }
            // Long videos come with YouTube's thumbnail, saved beside them as a .jpg.
            let poster = url.deletingPathExtension().appendingPathExtension("jpg")
            if let posterImage = NSImage(contentsOf: poster) {
                thumbnailCache.setObject(posterImage, forKey: url as NSURL)
                image = posterImage
                return
            }
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 640, height: 640)  // portrait shorts or wide long videos
            if let (cg, _) = try? await generator.image(at: CMTime(seconds: time, preferredTimescale: 600)) {
                let ns = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
                thumbnailCache.setObject(ns, forKey: url as NSURL)
                image = ns
            }
        }
    }
}

// MARK: - Logo

/// The Curated logo + wordmark, switching artwork for light and dark mode. Falls back to plain text if missing.
/// The holidays with their own wordmark, used in place of the usual one while Settings → Appearance has holiday
/// wordmarks on.
enum Holiday: String, CaseIterable {
    case halloween, thanksgiving, christmas

    static let wordmarksKey = "holidayWordmarks"

    /// October is Halloween; November is Thanksgiving, up to and including Thanksgiving Day (the fourth Thursday);
    /// Christmas runs from the day after through January 5.
    static func current(on date: Date = Date(), calendar: Calendar = .current) -> Holiday? {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        guard let year = parts.year, let month = parts.month, let day = parts.day else { return nil }
        switch month {
        case 10: return .halloween
        case 11: return day <= thanksgivingDay(year: year, calendar: calendar) ? .thanksgiving : .christmas
        case 12: return .christmas
        case 1 where day <= 5: return .christmas
        default: return nil
        }
    }

    /// The day of November that's its fourth Thursday.
    static func thanksgivingDay(year: Int, calendar: Calendar = .current) -> Int {
        let first = calendar.date(from: DateComponents(year: year, month: 11, day: 1)).map { calendar.component(.weekday, from: $0) } ?? 5
        return 1 + (5 - first + 7) % 7 + 21  // weekday 5 is Thursday
    }

    var name: String { rawValue.capitalized }
}

struct LogoView: View {
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(Holiday.wordmarksKey) private var holidayWordmarks = false
    let height: CGFloat
    /// For always-dark surfaces such as the player background.
    var forceDark = false
    /// The long-video wordmark, with landscape cards.
    var long = false

    private static func load(_ name: String) -> NSImage? {
        Bundle.main.url(forResource: name, withExtension: "svg").flatMap(NSImage.init(contentsOf:))
    }

    private static let light = load("logo")
    private static let dark = load("logo-dark")
    private static let longLight = load("wordmark-long")
    private static let longDark = load("wordmark-long-dark")
    /// Each holiday's wordmark (and long-video wordmark), light then dark, loaded on first use.
    private static var holidayImages: [String: (NSImage?, NSImage?)] = [:]

    static func holidayImage(_ holiday: Holiday, dark: Bool, long: Bool = false) -> NSImage? {
        let name = long ? "wordmark-long-\(holiday.rawValue)" : "wordmark-\(holiday.rawValue)"
        if holidayImages[name] == nil { holidayImages[name] = (load(name), load("\(name)-dark")) }
        let (light, darkImage) = holidayImages[name]!
        return (dark ? darkImage : light) ?? light
    }

    var body: some View {
        let useDark = forceDark || colorScheme == .dark
        // Each sidebar has its own holiday wordmark: the long-video one has landscape cards.
        let holiday = holidayWordmarks ? Holiday.current() : nil
        let image = holiday.flatMap { Self.holidayImage($0, dark: useDark, long: long) }
            ?? (long ? (useDark ? Self.longDark : Self.longLight) ?? Self.longLight
                     : (useDark ? Self.dark : Self.light) ?? Self.light)
        if let image {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(height: height)
                .accessibilityLabel("Curated")
        } else {
            Text("Curated").font(.system(size: height * 0.7, weight: .bold))
        }
    }
}

/// Short videos' autoplay-next glyph: an up arrow with a dashed stem while on, slashed while off (each video loops).
/// Drawn in the current foreground style, like an SF Symbol; falls back to SF Symbols if the artwork is missing.
struct AutoplayGlyph: View {
    let on: Bool
    var size: CGFloat = 20

    private static func load(_ name: String) -> NSImage? {
        let image = Bundle.main.url(forResource: name, withExtension: "svg").flatMap(NSImage.init(contentsOf:))
        image?.isTemplate = true
        return image
    }

    private static let onImage = load("autoplay-on")
    private static let offImage = load("autoplay-off")

    var body: some View {
        if let image = on ? Self.onImage : Self.offImage {
            Image(nsImage: image).resizable().renderingMode(.template).frame(width: size, height: size)
        } else {
            Image(systemName: on ? "arrow.up" : "repeat.1").font(.system(size: size * 0.85))
        }
    }
}

/// The short (portrait cards) or long (landscape cards) Curated mark, the playlist mark for everything, or the Vine
/// mark (portrait cards with a Vine one in front), in its light or dark colors. Falls back to an SF Symbol if the artwork is missing (e.g. a debug build run outside the app
/// bundle).
struct FormMark: View {
    @Environment(\.colorScheme) private var colorScheme
    /// "short", "long", "all", "vine" or "suggested".
    let name: String
    let height: CGFloat

    init(form: VideoForm, height: CGFloat) {
        self.init(name: form.rawValue, height: height)
    }

    init(name: String, height: CGFloat) {
        self.name = name
        self.height = height
    }

    private static func load(_ name: String) -> NSImage? {
        Bundle.main.url(forResource: name, withExtension: "svg").flatMap(NSImage.init(contentsOf:))
    }

    private static let images: [String: NSImage] = {
        var images: [String: NSImage] = [:]
        for kind in ["short", "long", "all", "vine", "suggested"] {
            images["mark-\(kind)"] = load("mark-\(kind)")
            images["mark-\(kind)-dark"] = load("mark-\(kind)-dark")
        }
        return images
    }()

    /// The mark as an image `height` points tall, for controls that take an NSImage (the toolbar's Short | Long switch).
    static func image(_ form: VideoForm, height: CGFloat, dark: Bool) -> NSImage? {
        guard let source = images["mark-\(form.rawValue)" + (dark ? "-dark" : "")], source.size.height > 0,
              let image = source.copy() as? NSImage else { return nil }
        image.size = NSSize(width: height * source.size.width / source.size.height, height: height)
        return image
    }

    var body: some View {
        if let image = Self.images["mark-\(name)" + (colorScheme == .dark ? "-dark" : "")], image.size.height > 0 {
            // A fixed width too, or the footer's spacers can squeeze it to nothing.
            Image(nsImage: image)
                .resizable()
                .frame(width: height * image.size.width / image.size.height, height: height)
        } else {
            Image(systemName: ["long": "rectangle.stack", "all": "list.bullet.rectangle", "suggested": "sparkles.rectangle.stack"][name]
                  ?? "rectangle.portrait.on.rectangle.portrait")
        }
    }
}
