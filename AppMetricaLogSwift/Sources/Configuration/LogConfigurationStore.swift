/**
 Stores logging overrides and caches the resolved configuration for each channel.
 Channels without their own overrides use SDK defaults combined with the activation preset and global app settings.
 LogSystem synchronizes access to this store.
 */
struct LogConfigurationStore {
    private struct Channel {
        var library = LogOverrides()
        var app = LogOverrides()
        var resolved = LogConfiguration()

        /// Apply overrides from lowest to highest priority, independently for each field or metadata key.
        mutating func resolve(activation: LogOverrides, globalApp: LogOverrides) {
            resolved = LogConfiguration()
            library.apply(to: &resolved)
            activation.apply(to: &resolved)
            globalApp.apply(to: &resolved)
            app.apply(to: &resolved)
        }
    }

    private var globalAppOverrides = LogOverrides()
    private var activationOverrides = LogOverrides()
    private var defaultChannelConfiguration = LogConfiguration()
    private var channels: [String: Channel] = [:]

    subscript(channel: String) -> LogConfiguration {
        channels[channel]?.resolved ?? defaultChannelConfiguration
    }

    /// Global changes refresh the default and all configured channels; channel changes affect only that channel.
    mutating func update(source: ConfigurationSource, settings: [LogSetting]) {
        switch source {
        case .app(.global):
            guard globalAppOverrides.update(settings) else { return }
            refreshChannels()
        case .activation:
            guard activationOverrides.update(settings) else { return }
            refreshChannels()
        case .app(.channel(let name)):
            updateChannel(name) { $0.app.update(settings) }
        case .library(let name):
            updateChannel(name) { $0.library.update(settings) }
        }
    }

    private mutating func refreshChannels() {
        defaultChannelConfiguration = LogConfiguration()
        activationOverrides.apply(to: &defaultChannelConfiguration)
        globalAppOverrides.apply(to: &defaultChannelConfiguration)
        for key in channels.keys {
            channels[key]?.resolve(activation: activationOverrides, globalApp: globalAppOverrides)
        }
    }

    private mutating func updateChannel(_ name: String, _ update: (inout Channel) -> Bool) {
        var channel = channels[name] ?? Channel()
        guard update(&channel) else { return }
        if channel.library == LogOverrides(), channel.app == LogOverrides() {
            channels.removeValue(forKey: name)
        } else {
            channel.resolve(activation: activationOverrides, globalApp: globalAppOverrides)
            channels[name] = channel
        }
    }
}
