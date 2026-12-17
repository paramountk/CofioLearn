import Foundation
import UniformTypeIdentifiers

/// A numbered question/answer pair assembled from uploaded files.
struct CardImportPair: Identifiable, Hashable {
    var number: Int
    var question: URL?
    var answer: URL?
    var questionCY: URL?
    var answerCY: URL?
    /// Files whose pixel size isn't the expected 1000 × 705.
    var wrongSize: [String] = []

    var id: Int { number }
    var isComplete: Bool { question != nil && answer != nil }
    var hasWelsh: Bool { questionCY != nil || answerCY != nil }
}

/// Result of scanning a batch of files.
struct CardImportScan {
    var pairs: [CardImportPair] = []
    /// Files that don't follow the q1 / a1 naming pattern.
    var unrecognised: [String] = []
    /// Files that duplicated an earlier one for the same slot (the later file wins).
    var duplicates: [String] = []

    var complete: [CardImportPair] { pairs.filter(\.isComplete) }
    var incomplete: [CardImportPair] { pairs.filter { !$0.isComplete } }
    var sizeWarnings: Int { pairs.reduce(0) { $0 + $1.wrongSize.count } }
}

/// Parses card image files named q1.png / a1.png (optionally q1_cy.png for Welsh).
///
/// Accepted variations: any case (Q1.PNG), leading zeros (q01), and a
/// separator before the number or Welsh suffix (q_1, a-1, q1-cy, a1 welsh).
enum CardImporter {
    static let allowedTypes: [UTType] = [.png, .jpeg, .folder]
    private static let imageExtensions: Set<String> = ["png", "jpg", "jpeg"]
    private static let pattern = /^([qa])[\s_\-]*0*(\d+)(?:[\s_\-]*(cy|welsh))?$/.ignoresCase()

    struct Parsed: Equatable {
        var side: CardSide
        var number: Int
        var welsh: Bool
    }

    static func parse(_ fileName: String) -> Parsed? {
        let base = (fileName as NSString).deletingPathExtension.trimmingCharacters(in: .whitespaces)
        guard let match = base.wholeMatch(of: pattern), let number = Int(match.2) else { return nil }
        return Parsed(side: match.1.lowercased() == "q" ? .question : .answer, number: number, welsh: match.3 != nil)
    }

    /// Copies the picked files (expanding folders) into a private temporary
    /// directory — so they stay readable after security-scoped access ends —
    /// then groups them into numbered pairs.
    static func scan(_ urls: [URL]) throws -> CardImportScan {
        let workDir = FileManager.default.temporaryDirectory.appendingPathComponent("CardImport-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)

        var files: [URL] = []
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            for file in expand(url) {
                // Own subfolder per file keeps the original name intact.
                let slot = workDir.appendingPathComponent(UUID().uuidString, isDirectory: true)
                try FileManager.default.createDirectory(at: slot, withIntermediateDirectories: true)
                let copy = slot.appendingPathComponent(file.lastPathComponent)
                try FileManager.default.copyItem(at: file, to: copy)
                files.append(copy)
            }
        }

        var scan = CardImportScan()
        var byNumber: [Int: CardImportPair] = [:]
        for file in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            let displayName = file.lastPathComponent
            guard let parsed = parse(displayName) else {
                if !displayName.hasPrefix(".") { scan.unrecognised.append(displayName) }
                continue
            }
            var pair = byNumber[parsed.number] ?? CardImportPair(number: parsed.number)
            let slot: WritableKeyPath<CardImportPair, URL?> = switch (parsed.side, parsed.welsh) {
            case (.question, false): \.question
            case (.answer, false): \.answer
            case (.question, true): \.questionCY
            case (.answer, true): \.answerCY
            }
            if pair[keyPath: slot] != nil { scan.duplicates.append(displayName) }
            pair[keyPath: slot] = file
            if let size = CardImageStore.pixelSize(of: file),
               Int(size.width) != CardMetrics.pixelWidth || Int(size.height) != CardMetrics.pixelHeight {
                pair.wrongSize.append("\(displayName) (\(Int(size.width))×\(Int(size.height)))")
            }
            byNumber[parsed.number] = pair
        }
        scan.pairs = byNumber.values.sorted { $0.number < $1.number }
        return scan
    }

    /// Image files in a URL (one level deep for folders).
    private static func expand(_ url: URL) -> [URL] {
        let isDirectory = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
        guard isDirectory else { return imageExtensions.contains(url.pathExtension.lowercased()) ? [url] : [] }
        let contents = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil,
                                                                     options: [.skipsHiddenFiles])) ?? []
        return contents.filter { imageExtensions.contains($0.pathExtension.lowercased()) }
    }
}
