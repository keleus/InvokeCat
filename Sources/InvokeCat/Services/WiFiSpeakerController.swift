import AppKit
import Combine
import CoreAudio
import CoreLocation
import CoreWLAN
import Foundation
import InvokeCatCore
import os.log

struct OutputDeviceOption: Identifiable, Equatable {
    let uid: String
    let name: String
    let isBuiltIn: Bool
    let isHeadphoneLike: Bool

    var id: String { uid }
}

/// Local audio automation (disabled by default until enabled in Settings):
/// 1. Wi-Fi SSID transitions mute/unmute user-selected output devices (default: built-in speaker only).
/// 2. Default output device change to a keyword match (e.g. "Celeus AirPods") sets its volume (default 30%).
@MainActor
final class WiFiSpeakerController: NSObject, ObservableObject {
    static let shared = WiFiSpeakerController()

    private static let logger = Logger(subsystem: "com.invokecat.app", category: "AudioAutomation")

    @Published private(set) var currentSSID: String?
    @Published private(set) var locationAuthorized: Bool = false
    @Published private(set) var locationDenied: Bool = false
    @Published private(set) var locationServicesEnabled: Bool = true
    @Published private(set) var nearbySSIDs: [String] = []
    @Published private(set) var isScanningWiFi = false
    @Published private(set) var nearbyScanHint: String = ""
    @Published private(set) var availableDevices: [OutputDeviceOption] = []
    @Published private(set) var lastActionDescription: String = ""

    private let locationManager = CLLocationManager()
    private var pollTimer: Timer?
    private let wifiClient = CWWiFiClient.shared()
    private var isMonitoringWiFi = false
    private var wifiRule = WiFiAudioRuleState()
    private var lastDefaultOutputName: String?
    private var hasBaselineDefaultOutput = false
    private var cancellables = Set<AnyCancellable>()

    private override init() {
        super.init()
        locationManager.delegate = self
        refreshLocationStatus()
        refreshAvailableDevices()
    }

    func start() {
        guard pollTimer == nil else { return }
        pollTimer = Timer.scheduledTimer(withTimeInterval: 2.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.poll()
            }
        }

        AppSettingsStore.shared.$data
            .removeDuplicates {
                $0.resolvedWifiSpeakerMuteEnabled == $1.resolvedWifiSpeakerMuteEnabled &&
                $0.wifiMuteSSIDs == $1.wifiMuteSSIDs &&
                $0.wifiUnmuteSSIDs == $1.wifiUnmuteSSIDs
            }
            .dropFirst()
            // @Published emits before the store commits the new value.
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refreshWiFi() }
            .store(in: &cancellables)

        poll()
        logCurrentState()
    }

    func stop() {
        pollTimer?.invalidate()
        pollTimer = nil
        cancellables.removeAll()
        setWiFiMonitoring(false)
        wifiRule = WiFiAudioRuleState()
        currentSSID = nil
    }

    func logCurrentState() {
        let settings = AppSettingsStore.shared.data
        let selectedUIDs = selectedDeviceUIDs(in: settings)
        let names = availableDevices.filter { selectedUIDs.contains($0.uid) }.map(\.name).joined(separator: ", ")
        Self.logger.notice("AudioAutomation state: locationAuthorized=\(self.locationAuthorized) locationDenied=\(self.locationDenied) ssid=\(self.currentSSID ?? "nil") targetDevices=\(names, privacy: .public) wifiEnabled=\(settings.resolvedWifiSpeakerMuteEnabled)")
    }

    private func setWiFiMonitoring(_ enabled: Bool) {
        guard enabled != isMonitoringWiFi else { return }
        isMonitoringWiFi = enabled
        if enabled {
            locationManager.desiredAccuracy = kCLLocationAccuracyKilometer
            locationManager.startUpdatingLocation()
            wifiClient.delegate = self
            for event in [CWEventType.ssidDidChange, .linkDidChange] {
                do {
                    try wifiClient.startMonitoringEvent(with: event)
                } catch {
                    Self.logger.error("Wi-Fi event registration failed (\(event.rawValue)); polling remains active: \(error.localizedDescription)")
                }
            }
        } else {
            try? wifiClient.stopMonitoringAllEvents()
            wifiClient.delegate = nil
            locationManager.stopUpdatingLocation()
        }
    }

    // MARK: - Selection

    var defaultSelectedDeviceUIDs: [String] {
        availableDevices.filter { $0.isBuiltIn && !$0.isHeadphoneLike }.map(\.uid)
    }

    func selectedDeviceUIDs(in settings: AppSettingsData = AppSettingsStore.shared.data) -> [String] {
        settings.wifiTargetDeviceUIDs ?? defaultSelectedDeviceUIDs
    }

    // MARK: - Location & Wi-Fi

    func ensureLocationPermission() {
        refreshLocationStatus()
        if !CLLocationManager.locationServicesEnabled() || locationDenied {
            openLocationSettings()
            return
        }
        if locationManager.authorizationStatus == .notDetermined {
            locationManager.requestWhenInUseAuthorization()
        }
        refreshLocationStatus()
    }

    func refreshLocationStatus() {
        locationServicesEnabled = CLLocationManager.locationServicesEnabled()
        let status = locationManager.authorizationStatus
        locationAuthorized = (status == .authorizedAlways)
        locationDenied = (status == .denied || status == .restricted)
    }

    func openLocationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Scans nearby Wi-Fi networks for the Settings SSID picker. Never triggers a location permission prompt;
    /// callers surface `nearbyScanHint` when location access is missing or nothing was found.
    func scanNearbySSIDs() {
        guard !isScanningWiFi else { return }
        refreshLocationStatus()
        guard locationAuthorized else {
            nearbyScanHint = "扫描附近 Wi-Fi 需要先授权定位权限；也可以直接手动输入 SSID"
            return
        }
        isScanningWiFi = true
        nearbyScanHint = ""
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var entries: [(ssid: String, rssi: Int)] = []
            var failed = false
            do {
                let networks = try CWWiFiClient.shared().interface()?.scanForNetworks(withSSID: nil) ?? []
                for network in networks {
                    if let ssid = network.ssid, !ssid.isEmpty {
                        entries.append((ssid: ssid, rssi: network.rssiValue))
                    }
                }
            } catch {
                failed = true
            }
            let sorted = AppSettingsData.sortedUniqueScannedSSIDs(entries)
            DispatchQueue.main.async {
                guard let self else { return }
                self.isScanningWiFi = false
                self.nearbySSIDs = sorted
                if failed || sorted.isEmpty {
                    self.nearbyScanHint = "未扫描到附近 Wi-Fi，可点击刷新重试，或直接手动输入"
                }
            }
        }
    }

    private func poll() {
        guard pollTimer != nil else { return }
        refreshAvailableDevices()
        refreshLocationStatus()
        refreshWiFi()
        pollDefaultOutputDeviceVolumeRule()
    }

    private func refreshWiFi(manual: Bool = false) {
        guard pollTimer != nil else { return }
        let settings = AppSettingsStore.shared.data
        let enabled = settings.resolvedWifiSpeakerMuteEnabled && locationServicesEnabled && locationAuthorized
        setWiFiMonitoring(enabled)
        let ssid = enabled ? wifiClient.interface()?.ssid() : nil
        if currentSSID != ssid { currentSSID = ssid }

        let action = wifiRule.update(ssid: ssid, settings: settings, manual: manual)
        guard let ssid, !ssid.isEmpty else {
            if manual {
                lastActionDescription = "未获取到 Wi-Fi 名称，请确认已启用自动静音、连接 Wi-Fi 并授予定位权限"
            }
            return
        }

        let prefix = manual ? "手动应用" : "自动应用"
        switch action {
        case .mute:
            let count = muteSelectedDevices()
            lastActionDescription = count > 0
                ? "\(prefix) \(ssid)：已静音 \(count) 个勾选的输出设备"
                : "\(prefix) \(ssid)，但勾选的输出设备当前未连接"
            Self.logger.notice("Wi-Fi mute on \(ssid), manual=\(manual), devices=\(count)")
        case .unmute:
            let count = unmuteSelectedDevices(restoreVolume: settings.resolvedWifiRestoreVolume)
            lastActionDescription = count > 0
                ? "\(prefix) \(ssid)：已取消静音 \(count) 个设备"
                : "\(prefix) \(ssid)，但勾选的输出设备当前未连接"
            Self.logger.notice("Wi-Fi unmute on \(ssid), manual=\(manual), devices=\(count)")
        case nil:
            if manual {
                lastActionDescription = "当前网络 \(ssid) 不在静音或恢复列表中，未做改动"
            }
        }
    }

    func applyCurrentNetworkRuleNow() {
        refreshAvailableDevices()
        refreshLocationStatus()
        refreshWiFi(manual: true)
    }

    // MARK: - AirPods / Headset Auto Volume

    private func pollDefaultOutputDeviceVolumeRule() {
        let settings = AppSettingsStore.shared.data
        let defaultDevice = Self.defaultOutputDeviceInfo()
        let name = defaultDevice?.name

        guard settings.resolvedAudioDeviceVolumeEnabled else {
            lastDefaultOutputName = name
            hasBaselineDefaultOutput = true
            return
        }

        guard let currentName = name else { return }
        if !hasBaselineDefaultOutput {
            hasBaselineDefaultOutput = true
            lastDefaultOutputName = currentName
            return
        }
        guard currentName != lastDefaultOutputName else { return }
        lastDefaultOutputName = currentName

        let keyword = settings.resolvedAudioDeviceVolumeKeyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty, currentName.range(of: keyword, options: .caseInsensitive) != nil,
              let device = defaultDevice else { return }

        if Self.setVolumeScalar(Float32(settings.resolvedAudioDeviceVolumeLevel) / 100.0, on: device.id) {
            lastActionDescription = "检测到默认输出切换为 \(currentName)，音量已设为 \(settings.resolvedAudioDeviceVolumeLevel)%"
            Self.logger.notice("Headset volume rule applied on \(currentName)")
        }
    }

    // MARK: - CoreAudio Output Devices

    private struct RawAudioDevice {
        let id: AudioDeviceID
        let uid: String
        let name: String
        let isBuiltIn: Bool
        let isHeadphoneLike: Bool
    }

    private static func propertyAddress(
        _ selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
        element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain
    ) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: element)
    }

    private static func allRawOutputDevices() -> [RawAudioDevice] {
        var devicesAddr = propertyAddress(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &devicesAddr, 0, nil, &size) == noErr, size > 0 else {
            return []
        }
        let count = Int(size) / MemoryLayout<AudioDeviceID>.size
        var ids = [AudioDeviceID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &devicesAddr, 0, nil, &size, &ids) == noErr else {
            return []
        }

        var result: [RawAudioDevice] = []
        for id in ids {
            guard outputChannelCount(for: id) > 0 else { continue }

            var nameAddr = propertyAddress(kAudioDevicePropertyDeviceNameCFString)
            var nameRef: Unmanaged<CFString>? = nil
            var nameSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            guard AudioObjectGetPropertyData(id, &nameAddr, 0, nil, &nameSize, &nameRef) == noErr,
                  let name = nameRef?.takeRetainedValue() as String? else { continue }

            var uidAddr = propertyAddress(kAudioDevicePropertyDeviceUID)
            var uidRef: Unmanaged<CFString>? = nil
            var uidSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            _ = AudioObjectGetPropertyData(id, &uidAddr, 0, nil, &uidSize, &uidRef)
            let uid = (uidRef?.takeRetainedValue() as String?) ?? "\(id)"

            var transportAddr = propertyAddress(kAudioDevicePropertyTransportType)
            var transport: UInt32 = 0
            var transportSize = UInt32(MemoryLayout<UInt32>.size)
            _ = AudioObjectGetPropertyData(id, &transportAddr, 0, nil, &transportSize, &transport)

            let lowerName = name.lowercased()
            let isHeadphoneLike = lowerName.contains("耳机") || lowerName.contains("headphone") || lowerName.contains("headset") || lowerName.contains("airpods")
            result.append(RawAudioDevice(
                id: id,
                uid: uid,
                name: name,
                isBuiltIn: transport == kAudioDeviceTransportTypeBuiltIn,
                isHeadphoneLike: isHeadphoneLike
            ))
        }
        return result
    }

    private static func defaultOutputDeviceInfo() -> (id: AudioDeviceID, name: String)? {
        var addr = propertyAddress(kAudioHardwarePropertyDefaultOutputDevice)
        var id: AudioDeviceID = kAudioObjectUnknown
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &id) == noErr,
              id != kAudioObjectUnknown else { return nil }

        var nameAddr = propertyAddress(kAudioDevicePropertyDeviceNameCFString)
        var nameRef: Unmanaged<CFString>? = nil
        var nameSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &nameAddr, 0, nil, &nameSize, &nameRef) == noErr,
              let name = nameRef?.takeRetainedValue() as String? else { return nil }
        return (id, name)
    }

    private static func outputChannelCount(for deviceID: AudioDeviceID) -> Int {
        var addr = propertyAddress(kAudioDevicePropertyStreamConfiguration, scope: kAudioObjectPropertyScopeOutput)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(deviceID, &addr, 0, nil, &size) == noErr, size >= UInt32(MemoryLayout<AudioBufferList>.size) else {
            return 0
        }
        let raw = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: 16)
        defer { raw.deallocate() }
        guard AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, raw) == noErr else { return 0 }
        let list = UnsafeMutableAudioBufferListPointer(raw.assumingMemoryBound(to: AudioBufferList.self))
        return list.reduce(0) { $0 + Int($1.mNumberChannels) }
    }

    func refreshAvailableDevices() {
        let list = Self.allRawOutputDevices().map {
            OutputDeviceOption(uid: $0.uid, name: $0.name, isBuiltIn: $0.isBuiltIn, isHeadphoneLike: $0.isHeadphoneLike)
        }
        if list != availableDevices {
            availableDevices = list
        }
    }

    @discardableResult
    func muteSelectedDevices() -> Int {
        let uids = Set(selectedDeviceUIDs())
        let targets = Self.allRawOutputDevices().filter { uids.contains($0.uid) }
        for device in targets {
            if !Self.setMute(true, on: device.id) {
                _ = Self.setVolumeScalar(0.0, on: device.id)
            }
        }
        return targets.count
    }

    @discardableResult
    func unmuteSelectedDevices(restoreVolume: Int) -> Int {
        let uids = Set(selectedDeviceUIDs())
        let targets = Self.allRawOutputDevices().filter { uids.contains($0.uid) }
        for device in targets {
            _ = Self.setMute(false, on: device.id)
            if restoreVolume > 0 {
                _ = Self.setVolumeScalar(Float32(restoreVolume) / 100.0, on: device.id)
            }
        }
        return targets.count
    }

    private static func setMute(_ muted: Bool, on deviceID: AudioDeviceID) -> Bool {
        var addr = propertyAddress(kAudioDevicePropertyMute, scope: kAudioObjectPropertyScopeOutput)
        var settable: DarwinBoolean = false
        var value: UInt32 = muted ? 1 : 0
        if AudioObjectIsPropertySettable(deviceID, &addr, &settable) == noErr, settable.boolValue,
           AudioObjectSetPropertyData(deviceID, &addr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value) == noErr {
            return true
        }
        var chAddr = propertyAddress(kAudioDevicePropertyMute, scope: kAudioObjectPropertyScopeOutput, element: 1)
        if AudioObjectIsPropertySettable(deviceID, &chAddr, &settable) == noErr, settable.boolValue {
            return AudioObjectSetPropertyData(deviceID, &chAddr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value) == noErr
        }
        return false
    }

    @discardableResult
    private static func setVolumeScalar(_ scalar: Float32, on deviceID: AudioDeviceID) -> Bool {
        var addr = propertyAddress(kAudioDevicePropertyVolumeScalar, scope: kAudioObjectPropertyScopeOutput)
        var settable: DarwinBoolean = false
        var value = scalar
        if AudioObjectIsPropertySettable(deviceID, &addr, &settable) == noErr, settable.boolValue,
           AudioObjectSetPropertyData(deviceID, &addr, 0, nil, UInt32(MemoryLayout<Float32>.size), &value) == noErr {
            return true
        }
        var chAddr = propertyAddress(kAudioDevicePropertyVolumeScalar, scope: kAudioObjectPropertyScopeOutput, element: 1)
        if AudioObjectIsPropertySettable(deviceID, &chAddr, &settable) == noErr, settable.boolValue {
            return AudioObjectSetPropertyData(deviceID, &chAddr, 0, nil, UInt32(MemoryLayout<Float32>.size), &value) == noErr
        }
        return false
    }
}

extension WiFiSpeakerController: CWEventDelegate {
    nonisolated func ssidDidChangeForWiFiInterface(withName interfaceName: String) {
        Task { @MainActor in self.refreshWiFi() }
    }

    nonisolated func linkDidChangeForWiFiInterface(withName interfaceName: String) {
        Task { @MainActor in self.refreshWiFi() }
    }
}

extension WiFiSpeakerController: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            self.refreshLocationStatus()
            self.refreshWiFi()
            self.logCurrentState()
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // SSID reading only relies on location permission, not location fixes.
    }
}
