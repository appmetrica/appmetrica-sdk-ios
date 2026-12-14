/// The settings a channel uses to filter and label log entries.
struct LogConfiguration: Sendable, Equatable {
    var enabled = true
    var levels = LogLevelMask.production
    var metadata: [String: String] = [:]
    var prefix: String?

    /// Entry metadata takes precedence over channel metadata for matching keys.
    func metadata(merging entryMetadata: [String: String]) -> [String: String] {
        guard !entryMetadata.isEmpty else { return metadata }
        guard !metadata.isEmpty else { return entryMetadata }
        return metadata.merging(entryMetadata) { _, entryValue in entryValue }
    }
}
