import Foundation

public enum HelperIPC {
    public static let helperBundleID = "com.invokecat.helper"
    public static let helperVersion = "1.1.0"

    public enum NotificationName {
        public static let textSelected = Foundation.Notification.Name("com.invokecat.helper.textSelected")
        public static let mouseDownOutside = Foundation.Notification.Name("com.invokecat.helper.mouseDownOutside")
        public static let suppressClipboard = Foundation.Notification.Name("com.invokecat.helper.suppressClipboard")
        public static let statusUpdate = Foundation.Notification.Name("com.invokecat.helper.status")
        public static let mainCommand = Foundation.Notification.Name("com.invokecat.main.command")
    }

    public struct SelectionPayload: Codable, Sendable {
        public let text: String
        public let x: Double
        public let y: Double
        public let immediateExpand: Bool?

        public init(text: String, x: Double, y: Double, immediateExpand: Bool = false) {
            self.text = text
            self.x = x
            self.y = y
            self.immediateExpand = immediateExpand
        }
    }

    public struct StatusPayload: Codable, Sendable {
        public let pid: Int32
        public let version: String
        public let axTrusted: Bool
        public let timestamp: TimeInterval

        public init(pid: Int32, version: String, axTrusted: Bool, timestamp: TimeInterval = Date().timeIntervalSince1970) {
            self.pid = pid
            self.version = version
            self.axTrusted = axTrusted
            self.timestamp = timestamp
        }
    }

    public struct CommandPayload: Codable, Sendable {
        public let action: String // "ping" | "paste" | "promptAX" | "reloadConfig" | "quit"

        public init(action: String) {
            self.action = action
        }
    }

    public static func encodeJSON<T: Encodable>(_ value: T) -> String? {
        guard let data = try? JSONEncoder().encode(value) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public static func decodeJSON<T: Decodable>(_ type: T.Type, from string: String?) -> T? {
        guard let string, let data = string.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    public static var installedHelperURL: URL {
        AppSettingsStore.appSupportDirectory.appendingPathComponent("InvokeCatHelper.app", isDirectory: true)
    }

    public static var statusFileURL: URL {
        AppSettingsStore.appSupportDirectory.appendingPathComponent("helper_status.json")
    }
}
