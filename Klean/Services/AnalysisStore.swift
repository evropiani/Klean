import Foundation

/// Keeps analysis results on disk so a picture is only ever analysed once.
actor AnalysisStore {
    private let directory: URL
    private var recordsURL: URL { directory.appendingPathComponent("analysis-v\(AnalysisRecord.currentVersion).json") }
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
        write(records, to: recordsURL)
    }

    /// Items the person chose to keep, so they are not suggested again.
    func loadKept() -> Set<String> {
        guard let data = try? Data(contentsOf: keptURL) else { return [] }
        return (try? JSONDecoder().decode(Set<String>.self, from: data)) ?? []
    }

    func save(kept: Set<String>) {
        write(kept, to: keptURL)
    }

    func removeRecords() {
        try? FileManager.default.removeItem(at: recordsURL)
    }

    private func write<Value: Encodable>(_ value: Value, to url: URL) {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(value)
            try data.write(to: url, options: .atomic)
        } catch {
            // The cache is a convenience: losing a write only means some
            // pictures get analysed again next time.
        }
    }
}
