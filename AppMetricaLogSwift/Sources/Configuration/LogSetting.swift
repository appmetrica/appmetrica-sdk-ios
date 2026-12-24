/// `.inherit` keeps the lower-priority prefix; `.set` replaces it and `.clear` removes it.
public enum PrefixSetting: Sendable, Equatable {
    case inherit, set(String), clear
}

/// Selects all SDK channels or one named channel for an app override.
public enum LogConfigurationScope: Sendable {
    case global, channel(String)
}

/**
 Selects the layer updated by SDK code. For each field or metadata key, priority is
 app channel > global app > activation > library channel > SDK defaults.
 */
@_spi(AppMetricaInternal)
public enum ConfigurationSource: Sendable {
    /// Overrides provided by the host application.
    case app(LogConfigurationScope)
    /// Settings applied during SDK activation.
    case activation
    /// Use only when a module needs different defaults. No channel setup is required.
    case library(channel: String)
}

/// A change to the app settings selected by `configure(scope:_:)`.
public enum LogSetting: Sendable {
    /// Overrides whether logging is enabled in this layer. Pass `nil` to inherit.
    case enabled(Bool?)
    /// Replaces the inherited levels; an empty mask rejects all levels.
    case levels(LogLevelMask)
    /// Removes this layer's level override without changing its other settings.
    case inheritLevels
    case prefix(PrefixSetting)
    /// Replaces this layer's metadata. Keys not set here are inherited.
    case metadata([String: String])
    /// Discards all overrides in this layer.
    case reset
}
