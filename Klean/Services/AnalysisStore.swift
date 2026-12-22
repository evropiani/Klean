import Foundation

/// Keeps analysis results on disk so a picture is only ever analysed once.
actor AnalysisStore {
    private let directory: URL
    private var recordsURL: URL { directory.appendingPathComponent("analysis-v\(AnalysisRecord.currentVersion).json") }
    private var detailsURL: URL { directory.appendingPathComponent("details-v1.plist") }
    private var keptURL: URL { directory.appendingPathComponent("kept.json") }

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        directory = base.appendingPathComponent("Klean", isDirectory: true)
    }

    func loadRecords() -> [String: AnalysisRecord] {
        guard let data = try? Data(contentsOf: recordsURL) else { return [:] }
        return (try? JSONDecoder().decode([String: AnalysisRecord].self, from: data)) ?? [:]
    }

    func save(records: [String: AnalysisRecord]) {
        write(try? JSONEncoder().encode(records), to: recordsURL)
    }

    /// The closer look taken at the few pictures that may be copies.
    func loadDetails() -> [String: PictureDetail] {
        guard let data = try? Data(contentsOf: detailsURL) else { return [:] }
        return (try? PropertyListDecoder().decode([String: PictureDetail].self, from: data)) ?? [:]
    }

    func save(details: [String: PictureDetail]) {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        write(try? encoder.encode(details), to: detailsURL)
    }

    /// Items the person chose to keep, so they are not suggested again.
    func loadKept() -> Set<String> {
        guard let data = try? Data(contentsOf: keptURL) else { return [] }
        return (try? JSONDecoder().decode(Set<String>.self, from: data)) ?? []
    }

    func save(kept: Set<String>) {
        write(try? JSONEncoder().encode(kept), to: keptURL)
    }

    func removeRecords() {
        try? FileManager.default.removeItem(at: recordsURL)
        try? FileManager.default.removeItem(at: detailsURL)
    }

    /// Keeps everything Klean knows about the photos out of the iPhone's
    /// backups. It describes what they show, and is of no use on another
    /// iPhone, where every item goes by a new identifier.
    func leaveOutOfBackups() {
        var folder = directory
        guard FileManager.default.fileExists(atPath: folder.path) else { return }
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? folder.setResourceValues(values)
    }

    private func write(_ data: Data?, to url: URL) {
        guard let data else { return }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            leaveOutOfBackups()
            // Unreadable while the iPhone is locked, though a scan that is
            // still running then can save what it has.
            try data.write(to: url, options: [.atomic, .completeFileProtectionUnlessOpen])
        } catch {
            // The cache is a convenience: losing a write only means some
            // pictures get analysed again next time.
        }
    }
}
