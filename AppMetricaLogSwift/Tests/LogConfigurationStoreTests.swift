@_spi(AppMetricaInternal) @testable import AppMetricaLogSwift
import XCTest

final class LogConfigurationStoreTests: XCTestCase {
    private var store = LogConfigurationStore()
    private let global = ConfigurationSource.app(.global)
    private let library = ConfigurationSource.library(channel: "Network")
    private let app = ConfigurationSource.app(.channel("Network"))

    func testLevelPrecedenceAndInheritanceAcrossReconfiguration() {
        XCTAssertEqual(store["Network"], LogConfiguration())
        store.update(source: library, settings: [.levels([.debug, .warning])])
        XCTAssertEqual(store["Network"].levels, [.debug, .warning])

        store.update(source: global, settings: [.levels(.warning)])
        XCTAssertEqual(store["Network"].levels, .warning)
        store.update(source: .library(channel: "Storage"), settings: [.levels(.all)])
        XCTAssertEqual(store["Storage"].levels, .warning)

        store.update(source: app, settings: [.levels(.error)])
        store.update(source: global, settings: [.levels([])])
        store.update(source: library, settings: [.levels(.development)])
        XCTAssertEqual(store["Network"].levels, .error)
        XCTAssertEqual(store["Storage"].levels, [])

        store.update(source: app, settings: [.inheritLevels])
        XCTAssertEqual(store["Network"].levels, [])
        store.update(source: global, settings: [.reset])
        XCTAssertEqual(store["Network"].levels, .development)
        XCTAssertEqual(store["Storage"].levels, .all)
        store.update(source: library, settings: [.reset])
        XCTAssertEqual(store["Network"], LogConfiguration())
    }

    func testActivationOverridesOnlyLibraryLevels() {
        store.update(source: library, settings: [.levels(.all), .enabled(false), .prefix(.set("SDK"))])
        store.update(source: .activation, settings: [.levels(.production)])
        XCTAssertEqual(store["Network"], LogConfiguration(enabled: false, levels: .production, prefix: "SDK"))
        store.update(source: .library(channel: "Storage"), settings: [.levels(.debug)])
        XCTAssertEqual(store["Storage"].levels, .production)
    }

    func testAppLevelsTakePrecedenceOverActivation() {
        store.update(source: .library(channel: "Storage"), settings: [.levels(.debug)])
        store.update(source: global, settings: [.levels(.warning)])
        store.update(source: app, settings: [.levels(.error)])
        store.update(source: .activation, settings: [.levels(.development)])
        XCTAssertEqual(store["Network"].levels, .error)
        XCTAssertEqual(store["Storage"].levels, .warning)
        XCTAssertEqual(store["New"].levels, .warning)
    }

    func testClearingAppAndActivationLevelsRestoresInheritance() {
        store.update(source: library, settings: [.levels(.all)])
        store.update(source: .library(channel: "Storage"), settings: [.levels(.debug)])
        store.update(source: .activation, settings: [.levels(.development)])
        store.update(source: global, settings: [.levels(.warning), .metadata(["env": "test"])])
        store.update(source: app, settings: [.levels(.error)])

        store.update(source: global, settings: [.inheritLevels])
        XCTAssertEqual(store["Network"].levels, .error)
        XCTAssertEqual(store["New"].levels, .development)
        store.update(source: app, settings: [.reset])
        XCTAssertEqual(store["Network"].levels, .development)

        store.update(source: .activation, settings: [.reset])
        XCTAssertEqual(store["Network"].levels, .all)
        XCTAssertEqual(store["Storage"].levels, .debug)
        XCTAssertEqual(store["New"], LogConfiguration(metadata: ["env": "test"]))
    }

    func testExplicitAllSurvivesGlobalChangeUntilChannelReset() {
        store.update(source: global, settings: [.levels(.all)])
        store.update(source: app, settings: [.levels(.all)])
        XCTAssertEqual(store["Network"].levels, .all)
        XCTAssertEqual(store["Storage"].levels, .all)

        store.update(source: global, settings: [.levels(.production)])
        XCTAssertEqual(store["Network"].levels, .all)
        XCTAssertEqual(store["Storage"].levels, .production)

        store.update(source: app, settings: [.reset])
        XCTAssertEqual(store["Network"].levels, .production)
        store.update(source: global, settings: [.levels(.debug)])
        XCTAssertEqual(store["Network"].levels, .debug)
    }

    func testEnabledAndPrefixCanBeInheritedIndependently() {
        store.update(source: global, settings: [.enabled(true), .prefix(.set("SDK"))])
        store.update(source: app, settings: [.enabled(false), .prefix(.set("Network"))])
        XCTAssertFalse(store["Network"].enabled)
        store.update(source: app, settings: [.enabled(nil)])
        XCTAssertTrue(store["Network"].enabled)
        XCTAssertEqual(store["Network"].prefix, "Network")

        store.update(source: app, settings: [.prefix(.clear)])
        XCTAssertNil(store["Network"].prefix)
        XCTAssertEqual(store["Storage"].prefix, "SDK")
        store.update(source: app, settings: [.prefix(.inherit)])
        XCTAssertEqual(store["Network"].prefix, "SDK")
        store.update(source: global, settings: [.enabled(false)])
        XCTAssertFalse(store["Network"].enabled)
    }

    func testResetDiscardsEarlierSettingsButAppliesLaterOnesInTheSameCall() {
        store.update(source: global, settings: [.prefix(.set("SDK"))])
        store.update(source: app, settings: [.metadata(["stale": "value"])])
        store.update(source: app, settings: [.prefix(.clear), .enabled(false), .reset, .levels(.debug)])
        XCTAssertEqual(store["Network"], LogConfiguration(levels: .debug, prefix: "SDK"))
    }

    func testMetadataMergesAcrossLayersAndIsReplacedWithinOneLayer() {
        store.update(source: library, settings: [.metadata(["module": "network", "env": "library"])])
        store.update(source: global, settings: [.metadata(["env": "global", "tag": "global"])])
        store.update(source: app, settings: [.metadata(["env": "channel", "tag": "channel"])])
        XCTAssertEqual(store["Network"].metadata, ["module": "network", "env": "channel", "tag": "channel"])
        XCTAssertEqual(store["Storage"].metadata, ["env": "global", "tag": "global"])

        store.update(source: app, settings: [.metadata(["tag": "updated"])])
        XCTAssertEqual(store["Network"].metadata, ["module": "network", "env": "global", "tag": "updated"])
        store.update(source: app, settings: [.metadata([:])])
        XCTAssertEqual(store["Network"].metadata, ["module": "network", "env": "global", "tag": "global"])
    }
}
