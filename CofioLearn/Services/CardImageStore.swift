import SwiftUI
import ImageIO

/// Downloads card PNGs from CloudKit on demand, caches them on disk (so studied
/// sets work offline), and keeps recently decoded images in memory.
final class CardImageStore {
    static let shared = CardImageStore()

    private let directory: URL
    private var memory: [String: CGImage] = [:]
    private var memoryOrder: [String] = []
    private var inFlight: [String: Task<URL?, Never>] = [:]
    private let memoryLimit = 60

    init() {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        directory = caches.appendingPathComponent("CardImages", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    /// The face's image file for this language (Welsh falls back to English).
    func fileURL(for card: Flashcard, side: CardSide, language: AppLanguage) async -> URL? {
        switch card.face(side).image {
        case .cloud(let hasWelsh):
            let welsh = language == .welsh && hasWelsh
            return await cloudFile(cardID: card.id, version: card.version, side: side, welsh: welsh)
        case .url(let url):
            guard let remote = URL(string: url(language)) else { return nil }
            if remote.isFileURL { return remote }
            return await remoteFile(remote)
        case nil:
            return nil
        }
    }

    /// Decoded image, downsampled to `maxPixel` on its longest edge.
    func image(for card: Flashcard, side: CardSide, language: AppLanguage, maxPixel: Int = 1000) async -> CGImage? {
        let key = "\(card.id)-\(card.version)-\(side.rawValue)-\(language.rawValue)-\(maxPixel)"
        if let cached = memory[key] { return cached }
        guard let url = await fileURL(for: card, side: side, language: language),
              let image = Self.decode(url, maxPixel: maxPixel) else { return nil }
        remember(image, key: key)
        return image
    }

    func data(for card: Flashcard, side: CardSide, language: AppLanguage) async -> Data? {
        guard let url = await fileURL(for: card, side: side, language: language) else { return nil }
        return try? Data(contentsOf: url)
    }

    /// Warms the cache for upcoming cards in a study session.
    func prefetch(_ cards: [Flashcard], language: AppLanguage) {
        for card in cards where card.isImageCard {
            Task {
                _ = await fileURL(for: card, side: .question, language: language)
                _ = await fileURL(for: card, side: .answer, language: language)
            }
        }
    }

    func clearCache() {
        memory.removeAll()
        memoryOrder.removeAll()
        try? FileManager.default.removeItem(at: directory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    // MARK: Private

    private func cloudFile(cardID: String, version: Int, side: CardSide, welsh: Bool) async -> URL? {
        let local = directory.appendingPathComponent("\(cardID)-\(version)-\(side.rawValue)\(welsh ? "-cy" : "").png")
        if FileManager.default.fileExists(atPath: local.path) { return local }
        return await coalesced(local.lastPathComponent) {
            guard let temp = try? await CloudKitService.shared.downloadImage(cardID: cardID, side: side, welsh: welsh) else { return nil }
            try? FileManager.default.removeItem(at: local)
            do {
                try FileManager.default.copyItem(at: temp, to: local)
                return local
            } catch {
                return nil
            }
        }
    }

    private func remoteFile(_ remote: URL) async -> URL? {
        let name = String(remote.absoluteString.hashValue, radix: 16) + ".img"
        let local = directory.appendingPathComponent(name)
        if FileManager.default.fileExists(atPath: local.path) { return local }
        return await coalesced(name) {
            guard let (data, _) = try? await URLSession.shared.data(from: remote) else { return nil }
            return (try? data.write(to: local)) != nil ? local : nil
        }
    }

    /// Ensures concurrent requests for the same file share one download.
    private func coalesced(_ key: String, _ work: @escaping () async -> URL?) async -> URL? {
        if let task = inFlight[key] { return await task.value }
        let task = Task { await work() }
        inFlight[key] = task
        let result = await task.value
        inFlight[key] = nil
        return result
    }

    private func remember(_ image: CGImage, key: String) {
        memory[key] = image
        memoryOrder.append(key)
        if memoryOrder.count > memoryLimit {
            memory[memoryOrder.removeFirst()] = nil
        }
    }

    /// Decodes and downsamples an image file with ImageIO (works on every platform).
    static func decode(_ url: URL, maxPixel: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    /// Pixel dimensions of an image file without decoding it.
    static func pixelSize(of url: URL) -> CGSize? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int,
              let h = props[kCGImagePropertyPixelHeight] as? Int else { return nil }
        return CGSize(width: w, height: h)
    }
}

// MARK: - Views

/// Displays one side of an image card, loading it from the cache/CloudKit.
struct CardImageView: View {
    @Environment(\.contentLanguage) private var language
    var card: Flashcard
    var side: CardSide = .question
    var maxPixel: Int = 1000

    @State private var image: CGImage?
    @State private var failed = false

    var body: some View {
        ZStack {
            Rectangle().fill(.background.secondary)
            if let image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .scaledToFit()
                    .transition(.opacity)
            } else if failed {
                Image(systemName: "photo.badge.exclamationmark").foregroundStyle(.secondary)
            } else {
                ProgressView()
            }
        }
        .aspectRatio(CardMetrics.aspectRatio, contentMode: .fit)
        .task(id: "\(card.id)-\(card.version)-\(side.rawValue)-\(language.rawValue)") {
            failed = false
            let loaded = await CardImageStore.shared.image(for: card, side: side, language: language, maxPixel: maxPixel)
            withAnimation(.easeOut(duration: 0.2)) { image = loaded }
            failed = loaded == nil
        }
    }
}

/// A small preview of a card's question side. Text cards (demo content) are
/// drawn as a mini card so every set and subject still has a thumbnail.
struct CardThumbnail: View {
    @Environment(\.contentLanguage) private var language
    var card: Flashcard?
    var accent: Color = Theme.brand

    var body: some View {
        Group {
            if let card, card.isImageCard {
                CardImageView(card: card, side: .question, maxPixel: 500)
            } else {
                ZStack {
                    Rectangle().fill(.background)
                    if let text = card?.question.text?(language) {
                        Text(text)
                            .font(.system(size: 9, weight: .semibold, design: .rounded))
                            .multilineTextAlignment(.center)
                            // Concrete colour: thumbnails sit inside white-text heroes.
                            .foregroundStyle(Color.primary)
                            .padding(6)
                            .minimumScaleFactor(0.5)
                    } else {
                        Image(systemName: "rectangle.on.rectangle.angled").foregroundStyle(accent)
                    }
                }
                .overlay(alignment: .top) { Rectangle().fill(accent).frame(height: 4) }
                .aspectRatio(CardMetrics.aspectRatio, contentMode: .fit)
            }
        }
        .clipShape(.rect(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.black.opacity(0.08)) }
    }
}
