import XCTest
@testable import InvokeCatCore

final class ProtectionIndicatorRulesTests: XCTestCase {
    func testNormalizeIdentityKey() {
        XCTAssertEqual(ProtectionIndicatorRules.normalizeIdentityKey("bundle:top.xy.msnip"), "top.xy.msnip")
        XCTAssertEqual(
            ProtectionIndicatorRules.normalizeIdentityKey("path:/Applications/Logi Tune.app/Contents/MacOS/LogiTuneAgent"),
            "/Applications/Logi Tune.app/Contents/MacOS/LogiTuneAgent"
        )
        XCTAssertEqual(ProtectionIndicatorRules.normalizeIdentityKey("com.example.plain"), "com.example.plain")
    }

    func testUpdatedHiddenClientsDeduplicatesAndPreservesExisting() {
        let existing = ["com.a", "com.b", "com.a"]
        XCTAssertEqual(
            ProtectionIndicatorRules.updatedHiddenClients(existing, ids: ["com.c", "com.a", "com.d"], hidden: true),
            ["com.a", "com.b", "com.c", "com.d"]
        )
        XCTAssertEqual(
            ProtectionIndicatorRules.updatedHiddenClients(["com.a", "com.b", "com.c"], ids: ["com.b"], hidden: false),
            ["com.a", "com.c"]
        )
    }

    func testParseDisplayInUseClients() throws {
        let payload: [String: Any] = [
            "clients": [
                [
                    "client": ["identityKey": "bundle:top.xy.msnip", "displayName": "MSnip", "bundlePath": "/Applications/MSnip.app"],
                    "taps": [["lastAssertedTime": 100.0]]
                ],
                [
                    "client": ["identityKey": "path:/Applications/Logi Tune.app/Contents/MacOS/LogiTuneAgent", "displayName": "LogiTune", "bundlePath": "/Applications/Logi Tune.app"],
                    "lastTimedActivityTime": 120.0
                ]
            ]
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: payload, format: .binary, options: 0)
        let parsed = ProtectionIndicatorRules.parseDisplayInUseClients(data)
        XCTAssertEqual(parsed.map(\.id), ["top.xy.msnip", "/Applications/Logi Tune.app/Contents/MacOS/LogiTuneAgent"])
        XCTAssertEqual(parsed.first?.displayName, "MSnip")
        XCTAssertEqual(parsed.last?.lastUsedUptime, 120.0)
        XCTAssertTrue(ProtectionIndicatorRules.parseDisplayInUseClients(nil).isEmpty)
        XCTAssertTrue(ProtectionIndicatorRules.parseDisplayInUseClients(Data([0x00, 0x01])).isEmpty)
    }

    func testFilterTapOwnersSkipsListenOnlyDisabledAndSystem() {
        let taps: [(enabled: Bool, isDefault: Bool, pid: pid_t)] = [
            (true, true, 10),
            (true, false, 11), // listen-only tap: does not trigger Live Activity
            (false, true, 12), // disabled
            (true, true, 13), // Apple system process
            (true, true, 10)  // duplicate pid
        ]
        let map: [pid_t: String] = [10: "com.example.a", 11: "com.example.b", 12: "com.example.c", 13: "com.apple.sys"]
        let result = ProtectionIndicatorRules.filterTapOwners(taps, excludingBundleID: "com.self") { map[$0] }
        XCTAssertEqual(result, ["com.example.a"])
    }

    func testTrackedApplicationsEntryMutationAndRemoval() {
        let otherKey: [String: Any] = ["bundle": ["_0": "org.example.other"]]
        let otherVal: [String: Any] = ["isAllowed": true]
        let entries: [Any] = [otherKey, otherVal]
        let target = "com.apple.accessibility.AXVisualSupportAgent"

        let inserted = try? XCTUnwrap(ProtectionIndicatorRules.trackedEntriesSettingAllowed(entries, target: target, allowed: true))
        XCTAssertEqual(inserted?.count, 4)
        XCTAssertEqual(ProtectionIndicatorRules.trackedPermission(in: inserted ?? [], target: target), true)

        let disallowed = try? XCTUnwrap(ProtectionIndicatorRules.trackedEntriesSettingAllowed(inserted ?? [], target: target, allowed: false))
        XCTAssertEqual(ProtectionIndicatorRules.trackedPermission(in: disallowed ?? [], target: target), false)
        // Other apps' entries untouched (new entries insert at index 0, shifting otherKey to index 2)
        XCTAssertEqual((disallowed?[2] as? [String: Any])?["bundle"] as? [String: String], ["_0": "org.example.other"])
        XCTAssertEqual((disallowed?[3] as? [String: Any])?["isAllowed"] as? Bool, true)

        let removed = ProtectionIndicatorRules.trackedEntriesRemovingTarget(disallowed ?? [], target: target)
        XCTAssertEqual(removed.count, 2)
        XCTAssertEqual(ProtectionIndicatorRules.trackedPermission(in: removed, target: target), nil)
    }
}
