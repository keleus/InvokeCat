import Foundation

public struct ChineseNumeralResult: Equatable, Sendable {
    public let normalizedInput: String
    public let financialUppercase: String // 壹万贰仟叁佰肆拾伍元陆角柒分
    public let numeralUppercase: String   // 壹万贰仟叁佰肆拾伍点陆柒
    public let numeralLowercase: String   // 一万二千三百四十五点六七

    public init(
        normalizedInput: String,
        financialUppercase: String,
        numeralUppercase: String,
        numeralLowercase: String
    ) {
        self.normalizedInput = normalizedInput
        self.financialUppercase = financialUppercase
        self.numeralUppercase = numeralUppercase
        self.numeralLowercase = numeralLowercase
    }
}

public enum ChineseNumeralConverter {
    private static let upperDigits = ["零", "壹", "贰", "叁", "肆", "伍", "陆", "柒", "捌", "玖"]
    private static let lowerDigits = ["零", "一", "二", "三", "四", "五", "六", "七", "八", "九"]
    private static let upperSmallUnits = ["", "拾", "佰", "仟"]
    private static let lowerSmallUnits = ["", "十", "百", "千"]
    private static let bigUnits = ["", "万", "亿", "兆"]

    private static let prefixes = ["dx ", "大写 ", "rmb ", "cn ", "金额 "]

    /// Parses either a direct numeric query (`12345.67`, `¥1,234.50`) or prefixed query (`dx 12345`).
    public static func convertFromQuery(_ query: String) -> ChineseNumeralResult? {
        var working = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !working.isEmpty else { return nil }

        let lowered = working.lowercased()
        for prefix in prefixes {
            if lowered.hasPrefix(prefix) {
                working = String(working.dropFirst(prefix.count))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                break
            }
        }

        return convert(working)
    }

    public static func convert(_ raw: String) -> ChineseNumeralResult? {
        var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }

        // Strip common currency markers and thousand separators
        for symbol in ["¥", "￥", "$", ",", "_", " "] {
            cleaned = cleaned.replacingOccurrences(of: symbol, with: "")
        }

        var isNegative = false
        if cleaned.hasPrefix("-") {
            isNegative = true
            cleaned.removeFirst()
        } else if cleaned.hasPrefix("+") {
            cleaned.removeFirst()
        }

        guard !cleaned.isEmpty else { return nil }

        // Allow formats like ".5" -> "0.5"
        if cleaned.hasPrefix(".") {
            cleaned = "0" + cleaned
        }

        let parts = cleaned.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count <= 2 else { return nil }

        let intPartRaw = String(parts[0])
        let fracPartRaw = parts.count == 2 ? String(parts[1]) : ""

        guard !intPartRaw.isEmpty,
              intPartRaw.allSatisfy({ $0.isASCII && $0.isNumber }),
              fracPartRaw.allSatisfy({ $0.isASCII && $0.isNumber }) else {
            return nil
        }

        // Normalize leading zeros in integer part
        let intTrimmed = String(intPartRaw.drop(while: { $0 == "0" }))
        let intDigits = intTrimmed.isEmpty ? "0" : intTrimmed

        // Max 16 integer digits (up to 9999兆)
        guard intDigits.count <= 16 else { return nil }

        // Trim trailing zeros for pure numeral display if needed, keep exact for financial
        let fracTrimmedForNumeral = String(fracPartRaw.reversed().drop(while: { $0 == "0" }).reversed())

        let isAllZero = (intDigits == "0") && fracPartRaw.allSatisfy({ $0 == "0" })
        let signPrefix = (isNegative && !isAllZero) ? "负" : ""

        let normalizedDisplay = (isNegative && !isAllZero ? "-" : "")
            + intDigits
            + (fracPartRaw.isEmpty ? "" : "." + fracPartRaw)

        let upperInt = convertInteger(intDigits, digits: upperDigits, smallUnits: upperSmallUnits, conciseTen: false)
        let lowerInt = convertInteger(intDigits, digits: lowerDigits, smallUnits: lowerSmallUnits, conciseTen: true)

        let numeralUpper: String
        let numeralLower: String
        if fracTrimmedForNumeral.isEmpty {
            numeralUpper = signPrefix + upperInt
            numeralLower = signPrefix + lowerInt
        } else {
            let upperFrac = fracTrimmedForNumeral.compactMap { ch -> String? in
                guard let v = ch.wholeNumberValue else { return nil }
                return upperDigits[v]
            }.joined()
            let lowerFrac = fracTrimmedForNumeral.compactMap { ch -> String? in
                guard let v = ch.wholeNumberValue else { return nil }
                return lowerDigits[v]
            }.joined()
            numeralUpper = signPrefix + upperInt + "点" + upperFrac
            numeralLower = signPrefix + lowerInt + "点" + lowerFrac
        }

        let financial = buildFinancial(
            signPrefix: signPrefix,
            intDigits: intDigits,
            upperInt: upperInt,
            fracPartRaw: fracPartRaw,
            isAllZero: isAllZero
        )

        return ChineseNumeralResult(
            normalizedInput: normalizedDisplay,
            financialUppercase: financial,
            numeralUppercase: numeralUpper,
            numeralLowercase: numeralLower
        )
    }

    private static func buildFinancial(
        signPrefix: String,
        intDigits: String,
        upperInt: String,
        fracPartRaw: String,
        isAllZero: Bool
    ) -> String {
        if isAllZero {
            return "零元整"
        }

        let fracChars = Array(fracPartRaw)
        let jiao = fracChars.count >= 1 ? (fracChars[0].wholeNumberValue ?? 0) : 0
        let fen = fracChars.count >= 2 ? (fracChars[1].wholeNumberValue ?? 0) : 0
        let li = fracChars.count >= 3 ? (fracChars[2].wholeNumberValue ?? 0) : 0

        let hasInt = intDigits != "0"
        let hasFrac = (jiao != 0 || fen != 0 || li != 0)

        var result = signPrefix
        if hasInt {
            result += upperInt + "元"
        }

        if !hasFrac {
            result += "整"
            return result
        }

        if jiao > 0 {
            result += upperDigits[jiao] + "角"
        } else if hasInt && (fen > 0 || li > 0) {
            // e.g. 10.05 -> 壹拾元零伍分
            result += "零"
        }

        if fen > 0 {
            result += upperDigits[fen] + "分"
        } else if jiao > 0 && li > 0 {
            result += "零"
        }

        if li > 0 {
            result += upperDigits[li] + "厘"
        } else if jiao > 0 && fen == 0 {
            // Standard financial writing: 角后面无分时可加“整”
            result += "整"
        }

        return result
    }

    private static func convertInteger(
        _ intDigits: String,
        digits: [String],
        smallUnits: [String],
        conciseTen: Bool
    ) -> String {
        if intDigits == "0" {
            return digits[0]
        }

        let chars = Array(intDigits)
        // Split from right to left into 4-digit sections
        var sections: [[Int]] = []
        var idx = chars.count
        while idx > 0 {
            let start = max(0, idx - 4)
            let slice = chars[start..<idx].compactMap { $0.wholeNumberValue }
            sections.append(slice)
            idx = start
        }

        var parts: [String] = []
        var needZeroBeforeNext = false

        for sectionIndex in stride(from: sections.count - 1, through: 0, by: -1) {
            let section = sections[sectionIndex]
            let sectionValue = section.reduce(0) { $0 * 10 + $1 }

            if sectionValue == 0 {
                if !parts.isEmpty {
                    needZeroBeforeNext = true
                }
                continue
            }

            let sectionStr = convertFourDigitSection(
                section,
                digits: digits,
                smallUnits: smallUnits,
                isHighestSection: parts.isEmpty,
                conciseTen: conciseTen
            )

            // If previous section was empty (all zero) OR this non-highest section starts with 0 (e.g. 10005 -> [1], [0,0,0,5])
            if !parts.isEmpty && (needZeroBeforeNext || (section.count == 4 && section[0] == 0)) {
                parts.append(digits[0])
            }

            parts.append(sectionStr + bigUnits[sectionIndex])
            needZeroBeforeNext = false
        }

        return parts.joined()
    }

    private static func convertFourDigitSection(
        _ section: [Int],
        digits: [String],
        smallUnits: [String],
        isHighestSection: Bool,
        conciseTen: Bool
    ) -> String {
        var result = ""
        var hasZeroPending = false
        let count = section.count

        for i in 0..<count {
            let d = section[i]
            let unitPos = count - 1 - i

            if d == 0 {
                if !result.isEmpty {
                    hasZeroPending = true
                }
            } else {
                if hasZeroPending {
                    result += digits[0]
                    hasZeroPending = false
                }
                if conciseTen && isHighestSection && count == 2 && i == 0 && d == 1 {
                    // e.g. 12 -> 十二 (lowercase only; uppercase financial uses 壹拾贰)
                    result += smallUnits[unitPos]
                } else {
                    result += digits[d] + smallUnits[unitPos]
                }
            }
        }

        return result
    }
}
