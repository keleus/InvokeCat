/// Coalesces CoreWLAN notifications, settings changes and fallback polls for one connection.
public struct WiFiAudioRuleState {
    public enum Action: Equatable {
        case mute
        case unmute
    }

    private var lastSSID: String?
    private var lastAction: Action?

    public init() {}

    /// Pass nil when disconnected or when location permission is unavailable.
    public mutating func update(ssid: String?, settings: AppSettingsData, manual: Bool = false) -> Action? {
        guard settings.resolvedWifiSpeakerMuteEnabled, let ssid, !ssid.isEmpty else {
            self = Self()
            return nil
        }

        let action: Action?
        if settings.resolvedWifiMuteSSIDs.contains(ssid) {
            action = .mute
        } else if settings.resolvedWifiUnmuteSSIDs.contains(ssid) {
            action = .unmute
        } else {
            action = nil
        }

        // Remember unmatched networks too, so returning to a matching SSID fires again.
        guard manual || lastSSID != ssid || lastAction != action else { return nil }
        lastSSID = ssid
        lastAction = action
        return action
    }
}
