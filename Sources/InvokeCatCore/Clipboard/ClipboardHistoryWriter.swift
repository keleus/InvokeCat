import Foundation

/// Serializes immutable snapshots. A burst of changes shares one deadline, so continuous
/// copying cannot postpone a save indefinitely. All mutable state is confined to queue.
public final class ClipboardHistoryWriter: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.invokecat.clipboard.history", qos: .utility)
    private let url: URL
    private var pending: [ClipboardItem]?
    private var scheduled: DispatchWorkItem?

    public init(url: URL) {
        self.url = url
    }

    public func save(_ items: [ClipboardItem]) {
        queue.async { [self] in
            pending = items
            guard scheduled == nil else { return }
            let work = DispatchWorkItem { [self] in writePending() }
            scheduled = work
            queue.asyncAfter(deadline: .now() + .milliseconds(120), execute: work)
        }
    }

    /// Waits for any in-flight write and persists the latest snapshot before termination.
    public func flush() {
        queue.sync {
            scheduled?.cancel()
            writePending()
        }
    }

    private func writePending() {
        scheduled = nil
        guard let items = pending else { return }
        do {
            try JSONEncoder().encode(items).write(to: url, options: .atomic)
            pending = nil
        } catch {
            NSLog("[InvokeCat] Could not save clipboard history: %@", error.localizedDescription)
        }
    }
}
