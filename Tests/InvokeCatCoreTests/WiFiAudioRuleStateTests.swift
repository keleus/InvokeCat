import XCTest
@testable import InvokeCatCore

final class WiFiAudioRuleStateTests: XCTestCase {
    private var rules = WiFiAudioRuleState()
    private var settings: AppSettingsData = {
        var settings = AppSettingsData()
        settings.wifiSpeakerMuteEnabled = true
        settings.wifiMuteSSIDs = "Office, Library"
        settings.wifiUnmuteSSIDs = "Home"
        return settings
    }()

    func testFirstConnectionAfterUnavailableSSIDAppliesOnce() {
        XCTAssertNil(rules.update(ssid: nil, settings: settings))
        XCTAssertNil(rules.update(ssid: "", settings: settings))
        XCTAssertEqual(rules.update(ssid: "Home", settings: settings), .unmute)
        // A link notification, SSID notification and poll may all see the same connection.
        XCTAssertNil(rules.update(ssid: "Home", settings: settings))
        XCTAssertNil(rules.update(ssid: "Home", settings: settings))
    }

    func testStartupSwitchAndReturnThroughUnlistedNetwork() {
        XCTAssertEqual(rules.update(ssid: "Office", settings: settings), .mute)
        XCTAssertEqual(rules.update(ssid: "Library", settings: settings), .mute)
        XCTAssertEqual(rules.update(ssid: "Home", settings: settings), .unmute)
        XCTAssertNil(rules.update(ssid: "Guest", settings: settings))
        XCTAssertEqual(rules.update(ssid: "Home", settings: settings), .unmute)
    }

    func testReconnectOrPermissionRestoredOnSameSSID() {
        XCTAssertEqual(rules.update(ssid: "Office", settings: settings), .mute)
        XCTAssertNil(rules.update(ssid: nil, settings: settings))
        XCTAssertEqual(rules.update(ssid: "Office", settings: settings), .mute)
    }

    func testDisablingAndReenablingOnSameNetwork() {
        XCTAssertEqual(rules.update(ssid: "Home", settings: settings), .unmute)
        settings.wifiSpeakerMuteEnabled = false
        XCTAssertNil(rules.update(ssid: "Home", settings: settings, manual: true))
        settings.wifiSpeakerMuteEnabled = true
        XCTAssertEqual(rules.update(ssid: "Home", settings: settings), .unmute)
    }

    func testEditingRulesOnlyReappliesWhenCurrentMatchChanges() {
        XCTAssertNil(rules.update(ssid: "Guest", settings: settings))
        settings.wifiUnmuteSSIDs = "Home, Guest"
        XCTAssertEqual(rules.update(ssid: "Guest", settings: settings), .unmute)
        settings.wifiRestoreVolume = 0
        settings.wifiMuteSSIDs = "Office"
        XCTAssertNil(rules.update(ssid: "Guest", settings: settings))
        settings.wifiMuteSSIDs = "Office, Guest"
        XCTAssertEqual(rules.update(ssid: "Guest", settings: settings), .mute)
        settings.wifiMuteSSIDs = ""
        XCTAssertEqual(rules.update(ssid: "Guest", settings: settings), .unmute)
    }

    func testManualApplyOverridesDeduplicationButConsumesPendingConnection() {
        XCTAssertEqual(rules.update(ssid: "Office", settings: settings, manual: true), .mute)
        XCTAssertNil(rules.update(ssid: "Office", settings: settings))
        XCTAssertEqual(rules.update(ssid: "Office", settings: settings, manual: true), .mute)
        XCTAssertNil(rules.update(ssid: "Office", settings: settings))
        XCTAssertNil(rules.update(ssid: "Guest", settings: settings, manual: true))
    }
}
