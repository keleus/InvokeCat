import Darwin
import Foundation

public struct HostsGroup: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public var name: String
    public var content: String

    // The system file is authoritative for activation, including after an external reset.
    public internal(set) var isEnabled = false
    public internal(set) var conflict: String?
    private enum CodingKeys: CodingKey { case id, name, content }

    public init(id: UUID = UUID(), name: String = "", content: String = "") {
        self.id = id
        self.name = name
        self.content = content
    }

    public func validated() throws -> Self {
        var result = self
        result.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !result.name.isEmpty else { throw HostsError.invalid("请输入分组名称。") }
        let lines = content.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: .newlines)
        var hasMapping = false
        for (index, line) in lines.enumerated() {
            guard !line.contains("# InvokeCat "), !line.utf8.contains(0) else {
                throw HostsError.invalid("第 \(index + 1) 行包含保留标记或无效字符。")
            }
            let fields = line.prefix { $0 != "#" }.split { $0 == " " || $0 == "\t" }
            guard let first = fields.first else { continue }
            var address = in6_addr()
            let ip = String(first)
            guard inet_pton(AF_INET, ip, &address) == 1 || inet_pton(AF_INET6, ip, &address) == 1,
                  fields.count > 1, fields.dropFirst().allSatisfy(Self.isHostname) else {
                throw HostsError.invalid("第 \(index + 1) 行格式有误，请填写 IP 地址和至少一个主机名，用空格或 Tab 分隔。")
            }
            hasMapping = true
        }
        guard hasMapping else { throw HostsError.invalid("请至少添加一条有效的映射。") }
        result.content = lines.joined(separator: "\n").trimmingCharacters(in: .newlines)
        return result
    }

    private static func isHostname(_ value: Substring) -> Bool {
        let host = value.last == "." ? value.dropLast() : value
        return (1...253).contains(host.utf8.count) &&
            host.split(separator: ".", omittingEmptySubsequences: false).allSatisfy { label in
                (1...63).contains(label.utf8.count) && label.first != "-" && label.last != "-" &&
                    label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
            }
    }

    private var begin: String { "# InvokeCat BEGIN \(id.uuidString)" }
    private var end: String { "# InvokeCat END \(id.uuidString)" }
    private var block: Data { Data("\(begin)\n\(content)\n\(end)\n".utf8) }

    // Match the entire owned block byte for byte. Never remove text between arbitrary markers.
    func range(in file: Data) throws -> Range<Int>? {
        let start = Data(begin.utf8)
        let finish = Data(end.utf8)
        let first = file.range(of: start)
        let last = file.range(of: finish)
        if first == nil && last == nil { return nil }
        guard let first, let last,
              first.lowerBound == 0 || file[first.lowerBound - 1] == 10,
              file.range(of: start, options: .backwards) == first,
              file.range(of: finish, options: .backwards) == last,
              let range = file.range(of: block) else {
            throw HostsError.invalid("「\(name)」的系统 Hosts 区块已被外部修改。请检查 /etc/hosts 中对应的 InvokeCat 标记和内容后刷新。")
        }
        return range
    }

    func updating(_ file: Data, from previous: Self?) throws -> Data {
        let range = try (previous ?? self).range(in: file)
        guard (range != nil) == (previous?.isEnabled ?? false) else { throw HostsError.changed }
        var result = file
        if let range {
            result.replaceSubrange(range, with: isEnabled ? block : Data())
        } else if isEnabled {
            // Avoid adding a stray newline to a file with an unterminated last line.
            let index = file.last == 10 ? file.endIndex : file.startIndex
            result.insert(contentsOf: block, at: index)
        }
        return result
    }
}

public enum HostsError: LocalizedError {
    case invalid(String)
    case changed

    public var errorDescription: String? {
        switch self {
        case .invalid(let message): return message
        case .changed: return "Hosts 已有其他改动，请刷新后重试。"
        }
    }
}
