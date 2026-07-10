import XCTest
import Foundation
import GrokStorage
import GrokDomain

/// Phase 8 package tests for `PreferencesStore` (UserDefaults-backed `AppSettings`).
///
/// Contract (`component-design.md` §3.2, `data-model.md` AppSettings, ADR-010):
/// - Suite `com.xai.GrokAgentManager` (or injectable `UserDefaults`).
/// - Round-trip all fields; apply documented defaults when keys are absent.
final class PreferencesStoreTests: XCTestCase {

    private var suiteName: String!
    private var defaults: UserDefaults!
    private var store: PreferencesStore!

    override func setUp() {
        super.setUp()
        suiteName = "com.xai.GrokAgentManager.tests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        store = PreferencesStore(userDefaults: defaults)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        store = nil
        suiteName = nil
        super.tearDown()
    }

    // MARK: - Defaults (empty domain)

    func testEmptyDefaultsMatchDocumentedShape() {
        let settings = store.settings
        let expected = PreferencesStore.makeDefaultSettings()

        XCTAssertNil(settings.grokBinaryPath)
        XCTAssertEqual(settings.defaultCwd, expected.defaultCwd)
        XCTAssertNil(settings.defaultModel)
        XCTAssertNil(settings.defaultAgentName)
        XCTAssertTrue(settings.autoApproveTools)
        XCTAssertTrue(settings.useAcpStdio)
        XCTAssertFalse(settings.debugLogging)
        XCTAssertFalse(settings.setupCompleted)
        XCTAssertNil(settings.lastFolderPickerPath)
        XCTAssertEqual(settings, expected)
    }

    func testResolvedDefaultCwdIsProjectsOrHome() {
        let cwd = PreferencesStore.resolvedDefaultCwd()
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let projects = (home as NSString).appendingPathComponent("Projects")
        XCTAssertTrue(cwd == projects || cwd == home)
        if FileManager.default.fileExists(atPath: projects) {
            XCTAssertEqual(cwd, projects)
        } else {
            XCTAssertEqual(cwd, home)
        }
    }

    // MARK: - Round-trip

    func testRoundTripAllFields() {
        let written = AppSettings(
            grokBinaryPath: "/usr/local/bin/grok",
            defaultCwd: "/tmp/work",
            defaultModel: "grok-build",
            defaultAgentName: "code-review",
            autoApproveTools: false,
            useAcpStdio: false,
            debugLogging: true,
            setupCompleted: true,
            lastFolderPickerPath: "/Users/me/Projects/app"
        )

        store.settings = written

        // Fresh store instance over the same suite (no in-memory cache).
        let reloaded = PreferencesStore(userDefaults: defaults)
        XCTAssertEqual(reloaded.settings, written)
    }

    func testRoundTripOptionalNilsClearPreviousValues() {
        store.settings = AppSettings(
            grokBinaryPath: "/bin/grok",
            defaultCwd: "/tmp",
            defaultModel: "model-a",
            defaultAgentName: "agent-a",
            autoApproveTools: false,
            useAcpStdio: false,
            debugLogging: true,
            setupCompleted: true,
            lastFolderPickerPath: "/tmp/last"
        )

        let cleared = AppSettings(
            grokBinaryPath: nil,
            defaultCwd: "/home/me",
            defaultModel: nil,
            defaultAgentName: nil,
            autoApproveTools: true,
            useAcpStdio: true,
            debugLogging: false,
            setupCompleted: false,
            lastFolderPickerPath: nil
        )
        store.settings = cleared

        let reloaded = PreferencesStore(userDefaults: defaults).settings
        XCTAssertEqual(reloaded, cleared)
        XCTAssertNil(reloaded.grokBinaryPath)
        XCTAssertNil(reloaded.defaultModel)
        XCTAssertNil(reloaded.defaultAgentName)
        XCTAssertNil(reloaded.lastFolderPickerPath)
    }

    func testPartialUpdatePreservesOtherFields() {
        store.settings = AppSettings(
            grokBinaryPath: "/opt/grok",
            defaultCwd: "/work",
            defaultModel: "m1",
            defaultAgentName: "a1",
            autoApproveTools: false,
            useAcpStdio: true,
            debugLogging: false,
            setupCompleted: true,
            lastFolderPickerPath: "/last"
        )

        var next = store.settings
        next.debugLogging = true
        next.defaultModel = "m2"
        store.settings = next

        let reloaded = PreferencesStore(userDefaults: defaults).settings
        XCTAssertEqual(reloaded.grokBinaryPath, "/opt/grok")
        XCTAssertEqual(reloaded.defaultCwd, "/work")
        XCTAssertEqual(reloaded.defaultModel, "m2")
        XCTAssertEqual(reloaded.defaultAgentName, "a1")
        XCTAssertFalse(reloaded.autoApproveTools)
        XCTAssertTrue(reloaded.useAcpStdio)
        XCTAssertTrue(reloaded.debugLogging)
        XCTAssertTrue(reloaded.setupCompleted)
        XCTAssertEqual(reloaded.lastFolderPickerPath, "/last")
    }

    func testBoolDefaultsWhenKeysAbsent() {
        // Explicitly ensure keys are missing (empty domain from setUp).
        XCTAssertNil(defaults.object(forKey: "autoApproveTools"))
        XCTAssertNil(defaults.object(forKey: "useAcpStdio"))
        XCTAssertNil(defaults.object(forKey: "debugLogging"))
        XCTAssertNil(defaults.object(forKey: "setupCompleted"))

        let settings = store.settings
        XCTAssertTrue(settings.autoApproveTools)
        XCTAssertTrue(settings.useAcpStdio)
        XCTAssertFalse(settings.debugLogging)
        XCTAssertFalse(settings.setupCompleted)
    }

    func testSuiteNameInitIsolatesFromOtherSuites() {
        let otherSuite = "com.xai.GrokAgentManager.tests.other.\(UUID().uuidString)"
        defer { UserDefaults().removePersistentDomain(forName: otherSuite) }

        let otherDefaults = UserDefaults(suiteName: otherSuite)!
        otherDefaults.removePersistentDomain(forName: otherSuite)

        let a = PreferencesStore(userDefaults: defaults)
        let b = PreferencesStore(suiteName: otherSuite)

        a.settings = AppSettings(
            grokBinaryPath: "/a",
            defaultCwd: "/a-cwd",
            defaultModel: "ma",
            defaultAgentName: "aa",
            autoApproveTools: false,
            useAcpStdio: false,
            debugLogging: true,
            setupCompleted: true,
            lastFolderPickerPath: "/a-last"
        )

        // Suite B still has defaults.
        XCTAssertEqual(b.settings, PreferencesStore.makeDefaultSettings())
        XCTAssertEqual(a.settings.grokBinaryPath, "/a")
    }

    func testProductionSuiteNameMatchesADR() {
        XCTAssertEqual(PreferencesStore.suiteName, "com.xai.GrokAgentManager")
    }
}
