/**
 Stores logging overrides and caches the resolved configuration for each channel.
 Channels without their own overrides use SDK defaults combined with the host app's global overrides.
 LogSystem synchronizes access to this store.
 */
struct LogConfigurationStore {
    private struct Channel {
        var library = LogOverrides()
        var app = LogOverrides()
        var resolved = LogConfiguration()

        /// Applies settings from lowest to highest priority: SDK defaults, library channel, global app, app channel.
        /// For each field or metadata key, the highest-priority layer that sets it wins.
        mutating func resolve(_ globalAppOverrides: LogOverrides) {
            resolved = LogConfiguration()
            library.apply(to: &resolved)
            globalAppOverrides.apply(to: &resolved)
            app.apply(to: &resolved)
        }
    }

    private var globalAppOverrides = LogOverrides()
    private var defaultChannelConfiguration = LogConfiguration()
    private var channels: [String: Channel] = [:]

    subscript(channel: String) -> LogConfiguration {
        channels[channel]?.resolved ?? defaultChannelConfiguration
    }

    /**
     Applies settings in order to the selected layer.

     Priority per field or metadata key: app channel > global app > library channel > SDK defaults.
     Global changes refresh the default and all configured channels; channel changes affect only that channel.
     */
    mutating func update(source: ConfigurationSource, settings: [LogSetting]) {
        switch source {
        case .app(.global):
            var updated = globalAppOverrides
            updated.update(settings)
            guard updated != globalAppOverrides else { return }
            globalAppOverrides = updated
            defaultChannelConfiguration = LogConfiguration()
            globalAppOverrides.apply(to: &defaultChannelConfiguration)
            for key in channels.keys { channels[key]?.resolve(globalAppOverrides) }
        case .app(.channel(let name)):
            updateChannel(name) { $0.app.update(settings) }
        case .library(let name):
            updateChannel(name) { $0.library.update(settings) }
        }
    }

    private mutating func updateChannel(_ name: String, _ update: (inout Channel) -> Void) {
        var channel = channels[name] ?? Channel()
        update(&channel)
        if channel.library == LogOverrides(), channel.app == LogOverrides() {
            channels.removeValue(forKey: name)
        } else {
            channel.resolve(globalAppOverrides)
            channels[name] = channel
        }
    }
}
