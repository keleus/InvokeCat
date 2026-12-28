import Combine
import CryptoKit
import Foundation
import InvokeCatCore

@MainActor
final class HostsManager: ObservableObject {
    static let shared = HostsManager()

    @Published private(set) var groups: [HostsGroup] = []
    @Published private(set) var isBusy = false
    @Published private(set) var error: String?

    private let store = HostsStore(
        catalog: AppSettingsStore.appSupportDirectory.appendingPathComponent("hosts.json"),
        hosts: URL(fileURLWithPath: "/private/etc/hosts"),
        replace: SystemHostsWriter.replace
    )

    func refresh() {
        guard !isBusy else { return }
        do {
            groups = try store.load()
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    @discardableResult
    func apply(_ change: HostsStore.Change) async -> Bool {
        guard !isBusy else { return false }
        isBusy = true
        error = nil
        defer { isBusy = false }
        do {
            groups = try await Task.detached(priority: .userInitiated) { [store, groups] in
                try store.apply(change, to: groups)
            }.value
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }
}

private enum SystemHostsWriter {
    static func replace(original: Data, updated: Data) throws {
        let source = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try updated.write(to: source, options: .withoutOverwriting)
        defer { try? FileManager.default.removeItem(at: source) }

        // Only digests and a quoted temporary path enter the command. Verify both the staged
        // bytes and the current file after the authorization dialog, before the atomic rename.
        let before = Data(SHA256.hash(data: original)).base64EncodedString()
        let after = Data(SHA256.hash(data: updated)).base64EncodedString()
        let path = source.path.replacingOccurrences(of: "'", with: "'\\''")
        let command = """
        set -eu
        target=/private/etc/hosts
        [ -f "$target" ] && [ ! -L "$target" ] || exit 1
        dir=$(/usr/bin/mktemp -d /private/etc/.invokecat.XXXXXXXX)
        trap '/bin/rm -f "$dir/hosts"; /bin/rmdir "$dir"' EXIT
        /bin/cp -p "$target" "$dir/hosts"
        /bin/cat '\(path)' > "$dir/hosts"
        digest() { /usr/bin/openssl dgst -sha256 -binary < "$1" | /usr/bin/base64; }
        [ "$(digest "$dir/hosts")" = '\(after)' ] || exit 1
        [ "$(digest "$target")" = '\(before)' ] || { echo HOSTS_CHANGED >&2; exit 1; }
        /bin/mv -f "$dir/hosts" "$target"
        /usr/bin/dscacheutil -flushcache || true
        """

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", """
        on run argv
            do shell script (item 1 of argv) with administrator privileges with prompt "InvokeCat 需要更新 /etc/hosts 以应用分组更改。"
        end run
        """, command]
        let errors = Pipe()
        process.standardError = errors
        try process.run()
        let detail = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            if detail.contains("HOSTS_CHANGED") { throw HostsError.changed }
            if detail.contains("(-128)") { throw HostsError.invalid("已取消授权，未更改 Hosts。") }
            throw HostsError.invalid("无法更新 /etc/hosts，请检查管理员授权和文件权限。")
        }
    }
}
