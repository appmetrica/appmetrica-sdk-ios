/// Stores one layer's overrides, not the channel's resolved configuration.
struct LogOverrides: Sendable, Equatable {
    var enabled: Bool?
    var levels: LogLevelMask?
    var prefix = PrefixSetting.inherit
    var metadata: [String: String] = [:]

    /// Updates this layer in order. Settings after `.reset` still take effect.
    mutating func update(_ settings: [LogSetting]) {
        for setting in settings {
            switch setting {
            case .enabled(let value): enabled = value
            case .levels(let value): levels = value
            case .inheritLevels: levels = nil
            case .prefix(let value): prefix = value
            case .metadata(let values): metadata = values
            case .reset: self = LogOverrides()
            }
        }
    }

    /// Applies this layer's overrides to the settings inherited from lower-priority layers.
    func apply(to base: inout LogConfiguration) {
        if let enabled { base.enabled = enabled }
        if let levels { base.levels = levels }
        switch prefix {
        case .inherit: break
        case .clear: base.prefix = nil
        case .set(let value): base.prefix = value
        }
        base.metadata.merge(metadata) { _, new in new }
    }
}

