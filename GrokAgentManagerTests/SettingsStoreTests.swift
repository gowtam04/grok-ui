import XCTest
@testable import GrokAgentManager

/// Phase 2 contract: `SettingsStore` persists `AppSettings` via UserDefaults.
final class SettingsStoreTests: XCTestCase {

    private var suiteName: String!
    private var userDefaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "GrokAgentManagerTests.\(UUID().uuidString)"
        userDefaults = UserDefaults(suiteName: suiteName)!
        userDefaults.removePersistentDomain(forName: suiteName)
    }

    override func tearDown() {
        userDefaults.removePersistentDomain(forName: suiteName)
        userDefaults = nil
        suiteName = nil
        super.tearDown()
    }

    // MARK: - Defaults (data-model)

    func testDefaultSettingsMatchDataModel() {
        let store = SettingsStore(userDefaults: userDefaults)

        XCTAssertEqual(
            store.settings.grokPath,
            "",
            "Default grokPath should be empty until user configures or auto-detects"
        )
        XCTAssertEqual(
            store.settings.defaultCwd,
            FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Projects").path,
            "defaultCwd should default to ~/Projects per requirements"
        )
        XCTAssertFalse(
            store.settings.defaultModel.isEmpty,
            "defaultModel should have a non-empty default (e.g. grok-build)"
        )
        XCTAssertTrue(
            store.settings.autoApprove,
            "autoApprove should default to true per requirements (matches grok CLI default)"
        )
        XCTAssertTrue(
            store.settings.useACP,
            "useACP should default to true per advanced settings default"
        )
        XCTAssertFalse(
            store.settings.hasCompletedSetup,
            "hasCompletedSetup should default to false until guided setup completes"
        )
        XCTAssertFalse(
            store.settings.debugLogging,
            "debugLogging should default to false until user enables advanced logging"
        )
        XCTAssertEqual(
            store.settings.pinnedProjectPaths,
            [],
            "pinnedProjectPaths should default to empty until user adds folders"
        )
    }

    func testAppSettingsDefaultsStaticMatchesStoreInitialState() {
        let store = SettingsStore(userDefaults: userDefaults)

        XCTAssertEqual(store.settings, AppSettings.defaults)
    }

    // MARK: - Persistence

    func testSavingGrokPathRoundTripsThroughUserDefaults() {
        var store = SettingsStore(userDefaults: userDefaults)
        let expectedPath = "/Users/test/.grok/bin/grok"

        store.settings.grokPath = expectedPath
        store.save()

        let reloaded = SettingsStore(userDefaults: userDefaults)

        XCTAssertEqual(reloaded.settings.grokPath, expectedPath)
    }

    func testSavingAllFieldsRoundTripsThroughUserDefaults() {
        var store = SettingsStore(userDefaults: userDefaults)
        let expected = AppSettings(
            grokPath: "/opt/homebrew/bin/grok",
            defaultCwd: "/Users/test/Projects",
            defaultModel: "grok-build",
            autoApprove: false,
            useACP: false,
            hasCompletedSetup: true,
            debugLogging: true,
            pinnedProjectPaths: ["/Users/test/oak", "/Users/test/grok-ui"]
        )

        store.settings = expected
        store.save()

        let reloaded = SettingsStore(userDefaults: userDefaults)

        XCTAssertEqual(reloaded.settings, expected)
    }

    func testClearingGrokPathPersistsEmptyString() {
        var store = SettingsStore(userDefaults: userDefaults)
        store.settings.grokPath = "/tmp/grok"
        store.save()

        store.settings.grokPath = ""
        store.save()

        let reloaded = SettingsStore(userDefaults: userDefaults)
        XCTAssertEqual(reloaded.settings.grokPath, "")
    }

    func testSavingPinnedProjectPathsRoundTripsThroughUserDefaults() {
        var store = SettingsStore(userDefaults: userDefaults)
        let expected = ["/Users/test/oak", "/Users/test/grok-ui"]

        store.settings.pinnedProjectPaths = expected
        store.save()

        let reloaded = SettingsStore(userDefaults: userDefaults)

        XCTAssertEqual(reloaded.settings.pinnedProjectPaths, expected)
    }

    func testIsolatedUserDefaultsSuiteDoesNotLeakBetweenStores() {
        let otherSuiteName = "GrokAgentManagerTests.\(UUID().uuidString)"
        defer { UserDefaults(suiteName: otherSuiteName)?.removePersistentDomain(forName: otherSuiteName) }

        var storeA = SettingsStore(userDefaults: userDefaults)
        storeA.settings.grokPath = "/path/a/grok"
        storeA.save()

        let otherDefaults = UserDefaults(suiteName: otherSuiteName)!
        var storeB = SettingsStore(userDefaults: otherDefaults)
        storeB.settings.grokPath = "/path/b/grok"
        storeB.save()

        let reloadedA = SettingsStore(userDefaults: userDefaults)
        let reloadedB = SettingsStore(userDefaults: otherDefaults)

        XCTAssertEqual(reloadedA.settings.grokPath, "/path/a/grok")
        XCTAssertEqual(reloadedB.settings.grokPath, "/path/b/grok")
    }
}