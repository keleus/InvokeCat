import XCTest
@testable import InvokeCatCore

final class InvokeCatCoreTests: XCTestCase {
    // MARK: - Chinese Numeral Converter Tests

    func testChineseNumeralBasicAndFinancial() {
        XCTAssertEqual(ChineseNumeralConverter.convert("0")?.financialUppercase, "零元整")
        XCTAssertEqual(ChineseNumeralConverter.convert("0.00")?.financialUppercase, "零元整")
        XCTAssertEqual(ChineseNumeralConverter.convert("10")?.financialUppercase, "壹拾元整")
        XCTAssertEqual(ChineseNumeralConverter.convert("100")?.financialUppercase, "壹佰元整")
        XCTAssertEqual(ChineseNumeralConverter.convert("1005")?.financialUppercase, "壹仟零伍元整")
        XCTAssertEqual(ChineseNumeralConverter.convert("10005")?.financialUppercase, "壹万零伍元整")
        XCTAssertEqual(ChineseNumeralConverter.convert("101010")?.financialUppercase, "壹拾万壹仟零壹拾元整")
        XCTAssertEqual(ChineseNumeralConverter.convert("100000000")?.financialUppercase, "壹亿元整")
        XCTAssertEqual(ChineseNumeralConverter.convert("100000001")?.financialUppercase, "壹亿零壹元整")
        XCTAssertEqual(ChineseNumeralConverter.convert("100010000")?.financialUppercase, "壹亿零壹万元整")
        XCTAssertEqual(ChineseNumeralConverter.convert("12345.67")?.financialUppercase, "壹万贰仟叁佰肆拾伍元陆角柒分")
        XCTAssertEqual(ChineseNumeralConverter.convert("10.05")?.financialUppercase, "壹拾元零伍分")
        XCTAssertEqual(ChineseNumeralConverter.convert("10.50")?.financialUppercase, "壹拾元伍角整")
        XCTAssertEqual(ChineseNumeralConverter.convert("0.05")?.financialUppercase, "伍分")
        XCTAssertEqual(ChineseNumeralConverter.convert("0.5")?.financialUppercase, "伍角整")
        XCTAssertEqual(ChineseNumeralConverter.convert("-1,234.56")?.financialUppercase, "负壹仟贰佰叁拾肆元伍角陆分")
        XCTAssertEqual(ChineseNumeralConverter.convert("¥12.345")?.financialUppercase, "壹拾贰元叁角肆分伍厘")
    }

    func testChineseNumeralUpperAndLower() {
        let res = ChineseNumeralConverter.convert("12345.67")
        XCTAssertEqual(res?.numeralUppercase, "壹万贰仟叁佰肆拾伍点陆柒")
        XCTAssertEqual(res?.numeralLowercase, "一万二千三百四十五点六七")

        let ten = ChineseNumeralConverter.convert("12")
        XCTAssertEqual(ten?.numeralUppercase, "壹拾贰")
        XCTAssertEqual(ten?.numeralLowercase, "十二")
    }

    func testChineseNumeralPrefixedQuery() {
        XCTAssertEqual(ChineseNumeralConverter.convertFromQuery("dx 8800")?.financialUppercase, "捌仟捌佰元整")
        XCTAssertEqual(ChineseNumeralConverter.convertFromQuery("大写 100.5")?.financialUppercase, "壹佰元伍角整")
        XCTAssertNil(ChineseNumeralConverter.convertFromQuery("safari"))
    }

    // MARK: - Base64 Codec & Smart Detection Tests

    func testBase64DetectValidStrings() {
        XCTAssertEqual(Base64Codec.detectAndDecode("SGVsbG8gV29ybGQ=")?.decodedText, "Hello World")
        XCTAssertEqual(Base64Codec.detectAndDecode("aGVsbG8=")?.decodedText, "hello")
        XCTAssertEqual(Base64Codec.detectAndDecode("5L2g5aW9")?.decodedText, "你好")
        XCTAssertEqual(Base64Codec.detectAndDecode("aHR0cHM6Ly9leGFtcGxlLmNvbQ==")?.decodedText, "https://example.com")
        XCTAssertEqual(Base64Codec.detectAndDecode("eyJhIjoxfQ")?.decodedText, "{\"a\":1}")
        XCTAssertEqual(Base64Codec.encode("InvokeCat"), "SW52b2tlQ2F0")
        XCTAssertEqual(Base64Codec.detectAndDecode("SW52b2tlQ2F0")?.decodedText, "InvokeCat")
        XCTAssertEqual(Base64Codec.detectAndDecode("\"SGVsbG8gV29ybGQ=\"")?.decodedText, "Hello World")
        XCTAssertEqual(Base64Codec.detectAndDecode("'5L2g5aW9'")?.decodedText, "你好")
        XCTAssertEqual(Base64Codec.detectAndDecode("data:text/plain;base64,SGVsbG8=")?.decodedText, "Hello")
    }

    func testBase64RejectPlainWordsAndNoise() {
        XCTAssertNil(Base64Codec.detectAndDecode("test"))
        XCTAssertNil(Base64Codec.detectAndDecode("hello"))
        XCTAssertNil(Base64Codec.detectAndDecode("world"))
        XCTAssertNil(Base64Codec.detectAndDecode("12345678"))
        XCTAssertNil(Base64Codec.detectAndDecode("AAAA"))
        XCTAssertNil(Base64Codec.detectAndDecode("hello world"))
        XCTAssertNil(Base64Codec.detectAndDecode("abc"))
    }

    // MARK: - Language Detection Tests

    func testLanguageDetectionAgainstChineseSystem() {
        let enWord = LanguageDetector.analyze("serendipity", targetLanguageCode: "zh-Hans")
        XCTAssertNotNil(enWord)
        XCTAssertEqual(enWord?.detectedCode, "en")
        XCTAssertEqual(enWord?.isDifferentFromTarget, true)
        XCTAssertEqual(enWord?.isSingleWordOrShortPhrase, true)

        let zhSentence = LanguageDetector.analyze("今天天气真不错", targetLanguageCode: "zh-Hans")
        XCTAssertNotNil(zhSentence)
        XCTAssertEqual(zhSentence?.detectedCode, "zh-Hans")
        XCTAssertEqual(zhSentence?.isDifferentFromTarget, false)

        let jaSentence = LanguageDetector.analyze("こんにちは世界", targetLanguageCode: "zh-Hans")
        XCTAssertEqual(jaSentence?.detectedCode, "ja")
        XCTAssertEqual(jaSentence?.isDifferentFromTarget, true)

        let koSentence = LanguageDetector.analyze("안녕하세요", targetLanguageCode: "zh-Hans")
        XCTAssertEqual(koSentence?.detectedCode, "ko")
        XCTAssertEqual(koSentence?.isDifferentFromTarget, true)

        // Numbers & URLs should not trigger translation
        XCTAssertNil(LanguageDetector.analyze("12345.67", targetLanguageCode: "zh-Hans"))
        XCTAssertNil(LanguageDetector.analyze("https://github.com/apple/swift", targetLanguageCode: "zh-Hans"))
    }

    // MARK: - Fuzzy Matcher & Pinyin Tests

    func testFuzzyMatcherAndPinyin() {
        let exact = FuzzyMatcher.score(query: "Safari", candidate: "Safari")
        let subseq = FuzzyMatcher.score(query: "sfr", candidate: "Safari")
        XCTAssertNotNil(exact)
        XCTAssertNotNil(subseq)
        XCTAssertGreaterThan(exact!, subseq!)

        let pinyin = FuzzyMatcher.pinyinForms(for: "微信")
        XCTAssertEqual(pinyin.full, "weixin")
        XCTAssertEqual(pinyin.initials, "wx")

        XCTAssertEqual(FuzzyMatcher.acronym(for: "Visual Studio Code"), "vsc")
    }

    // MARK: - LLM Endpoint URL Resolution Tests

    func testLLMEndpointResolution() {
        XCTAssertEqual(
            LLMTranslateService.resolvedEndpointURL(from: "https://api.openai.com/v1")?.absoluteString,
            "https://api.openai.com/v1/chat/completions"
        )
        XCTAssertEqual(
            LLMTranslateService.resolvedEndpointURL(from: "https://api.deepseek.com/v1/")?.absoluteString,
            "https://api.deepseek.com/v1/chat/completions"
        )
        XCTAssertEqual(
            LLMTranslateService.resolvedEndpointURL(from: "http://localhost:11434/v1/chat/completions")?.absoluteString,
            "http://localhost:11434/v1/chat/completions"
        )
    }

    // MARK: - TextTransformCodec (URL / JWT / Unicode / HTML / Hex / JSON / Timestamp / Hash)

    func testURLTransformAndDetection() {
        let encoded = TextTransformCodec.urlEncodeComponent("你好 世界&a=1")
        XCTAssertEqual(encoded, "%E4%BD%A0%E5%A5%BD%20%E4%B8%96%E7%95%8C%26a%3D1")
        XCTAssertEqual(TextTransformCodec.detectAndDecodeURL(encoded), "你好 世界&a=1")
        XCTAssertEqual(
            TextTransformCodec.urlEncodeFull("https://example.com/search?q=你好"),
            "https://example.com/search?q=%E4%BD%A0%E5%A5%BD"
        )
        XCTAssertNil(TextTransformCodec.detectAndDecodeURL("plain text without percent"))
    }

    func testJWTUnicodeHTMLHexJSONTimestampAndHashes() {
        // JWT
        let jwt = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJzdWIiOiIxMjM0NTYiLCJuYW1lIjoiSW52b2tlQ2F0In0.signature"
        let decodedJWT = TextTransformCodec.decodeJWT(jwt)
        XCTAssertNotNil(decodedJWT)
        XCTAssertTrue(decodedJWT!.contains("InvokeCat"))
        XCTAssertTrue(decodedJWT!.contains("HS256"))

        // Unicode
        let uni = TextTransformCodec.encodeUnicode("你好A")
        XCTAssertEqual(uni, "\\u4f60\\u597dA")
        XCTAssertEqual(TextTransformCodec.detectAndDecodeUnicode(uni), "你好A")

        // HTML Entities
        let html = TextTransformCodec.encodeHTML("<div class=\"a\">&</div>")
        XCTAssertEqual(html, "&lt;div class=&quot;a&quot;&gt;&amp;&lt;/div&gt;")
        XCTAssertEqual(TextTransformCodec.detectAndDecodeHTML(html), "<div class=\"a\">&</div>")
        XCTAssertEqual(TextTransformCodec.detectAndDecodeHTML("&#x4E2D;&#25991;"), "中文")

        // Hex
        XCTAssertEqual(TextTransformCodec.encodeHex("Hello"), "48656c6c6f")
        XCTAssertEqual(TextTransformCodec.detectAndDecodeHex("0x48656c6c6f"), "Hello")
        XCTAssertEqual(TextTransformCodec.detectAndDecodeHex("48656c6c6f"), "Hello")
        XCTAssertNil(TextTransformCodec.detectAndDecodeHex("1733628000"))

        // JSON
        let pretty = TextTransformCodec.formatJSON("{\"b\":2,\"a\":1}", pretty: true)
        XCTAssertNotNil(pretty)
        XCTAssertTrue(pretty!.contains("\n"))
        XCTAssertEqual(TextTransformCodec.formatJSON("{ \"b\": 2, \"a\": 1 }", pretty: false), "{\"a\":1,\"b\":2}")

        // Timestamp
        XCTAssertNotNil(TextTransformCodec.detectAndConvertTimestamp("1733628000"))
        XCTAssertNotNil(TextTransformCodec.detectAndConvertTimestamp("1733628000000"))
        XCTAssertNotNil(TextTransformCodec.convertDateStringToTimestamp("2026-12-08 12:00:00"))

        // Hashes
        XCTAssertEqual(TextTransformCodec.md5Hex("hello"), "5d41402abc4b2a76b9719d911017c592")
        XCTAssertEqual(
            TextTransformCodec.sha256Hex("hello"),
            "2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824"
        )
    }

    func testSecondaryMenuChainedBase64ToURLDecode() {
        // Base64(URLEncode("你好")) = "JUU0JUJEJUEwJUU1JUE1JUJE"
        let b64OfURL = Base64Codec.encode(TextTransformCodec.urlEncodeComponent("你好"))
        let level1 = TextTransformCodec.autoDetectDecodes(b64OfURL)
        XCTAssertEqual(level1.first?.kind, .base64Decode)
        XCTAssertEqual(level1.first?.output, "%E4%BD%A0%E5%A5%BD")

        // Pressing -> on Base64 decoded result populates secondary menu with URL Decode at top!
        let level2 = TextTransformCodec.secondaryMenuCandidates(for: level1.first!.output)
        XCTAssertEqual(level2.first?.kind, .urlDecode)
        XCTAssertEqual(level2.first?.output, "你好")
        XCTAssertTrue(level2.contains(where: { $0.kind == .urlEncodeComponent }))
        XCTAssertTrue(level2.contains(where: { $0.kind == .md5Hash }))
        XCTAssertTrue(level2.contains(where: { $0.kind == .sha256Hash }))
    }

    func testDefaultHotKeys() {
        XCTAssertEqual(HotKeyCombo.defaultLauncher.displayString, "⌥Space")
        XCTAssertEqual(HotKeyCombo.defaultClipboard.displayString, "⇧⌘V")
        XCTAssertEqual(HotKeyCombo.defaultSelection.displayString, "⌥D")

        let defaults = AppSettingsData()
        XCTAssertEqual(defaults.resolvedTriggerMode, .hoverIcon)
        XCTAssertEqual(defaults.resolvedSelectionMouseButton, .middle)
        XCTAssertEqual(SelectionMouseButton.middle.rawValue, 2)
        XCTAssertEqual(SelectionMouseButton.back.rawValue, 3)
        XCTAssertEqual(SelectionMouseButton.forward.rawValue, 4)
    }

    func testMultiLLMChannelsAndEmptyAPIKey() {
        var settings = AppSettingsData()
        // Default: no LLM channels enabled
        XCTAssertTrue(settings.activeLLMChannels.isEmpty)

        // Adding channel with empty API key is allowed and ready when enabled
        let localChannel = LLMChannelConfig(
            name: "Ollama",
            isEnabled: true,
            baseURL: "http://localhost:11434/v1",
            apiKey: "",
            model: "qwen2.5:7b"
        )
        let disabledChannel = LLMChannelConfig(
            name: "DeepSeek",
            isEnabled: false,
            baseURL: "https://api.deepseek.com/v1",
            apiKey: "sk-test",
            model: "deepseek-chat"
        )
        settings.llmChannels = [localChannel, disabledChannel]
        XCTAssertEqual(settings.activeLLMChannels.count, 1)
        XCTAssertEqual(settings.activeLLMChannels.first?.name, "Ollama")
    }

    func testClipboardImagePreviewTitleAndSearchableText() {
        let item = ClipboardItem(
            kind: .image,
            imageFilename: "test.png",
            imageWidth: 800,
            imageHeight: 600,
            sourceAppName: "WeChat",
            contentHash: "abc"
        )
        XCTAssertTrue(item.searchableText.isEmpty)
        XCTAssertEqual(item.previewTitle, "图片 (800 × 600)")
    }

    func testClipboardSearchDefaultAndSyntaxCombinations() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 13, minute: 0))!
        let yesterday = calendar.date(byAdding: .day, value: -1, to: now)!
        let tenDaysAgo = calendar.date(byAdding: .day, value: -10, to: now)!

        let chromeText = ClipboardItem(
            kind: .text,
            text: "Swift async await example?page=1",
            sourceAppName: "Google Chrome",
            sourceAppBundleID: "com.google.Chrome",
            createdAt: now,
            isPinned: false,
            contentHash: "h1"
        )
        let wechatImage = ClipboardItem(
            kind: .image,
            imageFilename: "receipt.png",
            imageWidth: 1200,
            imageHeight: 800,
            sourceAppName: "微信",
            sourceAppBundleID: "com.tencent.xinWeChat",
            createdAt: now,
            isPinned: true,
            contentHash: "h2"
        )
        let vscodeText = ClipboardItem(
            kind: .text,
            text: "发票导出脚本 app=Chrome",
            sourceAppName: "Visual Studio Code",
            sourceAppBundleID: "com.microsoft.VSCode",
            createdAt: yesterday,
            isPinned: false,
            contentHash: "h3"
        )
        let finderFile = ClipboardItem(
            kind: .file,
            filePaths: ["/Users/demo/Documents/report-2026.pdf"],
            sourceAppName: "Finder",
            sourceAppBundleID: "com.apple.finder",
            createdAt: tenDaysAgo,
            isPinned: true,
            contentHash: "h4"
        )

        let all = [chromeText, wechatImage, vscodeText, finderFile]

        // 1. Default search ONLY matches content, NOT sourceAppName
        XCTAssertEqual(ClipboardSearchQuery.parse("Chrome").filter(all, now: now, calendar: calendar), [vscodeText])
        XCTAssertTrue(ClipboardSearchQuery.parse("Finder").filter(all, now: now, calendar: calendar).isEmpty)
        XCTAssertTrue(ClipboardSearchQuery.parse("微信").filter(all, now: now, calendar: calendar).isEmpty)

        // 2. Default search matches content with space-separated AND conditions
        XCTAssertEqual(ClipboardSearchQuery.parse("swift async").filter(all, now: now, calendar: calendar), [chromeText])
        XCTAssertEqual(ClipboardSearchQuery.parse("发票 导出").filter(all, now: now, calendar: calendar), [vscodeText])
        XCTAssertEqual(ClipboardSearchQuery.parse("发票").filter(all, now: now, calendar: calendar), [vscodeText])
        XCTAssertEqual(ClipboardSearchQuery.parse("report-2026").filter(all, now: now, calendar: calendar), [finderFile])

        // 3. Unknown key=value stays a literal content keyword; quoted filter stays literal
        XCTAssertEqual(ClipboardSearchQuery.parse("page=1").filter(all, now: now, calendar: calendar), [chromeText])
        XCTAssertEqual(ClipboardSearchQuery.parse("\"app=Chrome\"").filter(all, now: now, calendar: calendar), [vscodeText])

        // 4. app= filter supports substring, quotes, pinyin, bundle ID, acronym, and != negation
        XCTAssertEqual(ClipboardSearchQuery.parse("app=Chrome").filter(all, now: now, calendar: calendar), [chromeText])
        XCTAssertEqual(ClipboardSearchQuery.parse("app=\"Google Chrome\"").filter(all, now: now, calendar: calendar), [chromeText])
        XCTAssertEqual(ClipboardSearchQuery.parse("app=wx").filter(all, now: now, calendar: calendar), [wechatImage])
        XCTAssertEqual(ClipboardSearchQuery.parse("app=wechat").filter(all, now: now, calendar: calendar), [wechatImage])
        XCTAssertEqual(ClipboardSearchQuery.parse("app＝微信").filter(all, now: now, calendar: calendar), [wechatImage])
        XCTAssertEqual(ClipboardSearchQuery.parse("app=vsc").filter(all, now: now, calendar: calendar), [vscodeText])
        XCTAssertEqual(
            ClipboardSearchQuery.parse("app!=Chrome").filter(all, now: now, calendar: calendar),
            [wechatImage, vscodeText, finderFile]
        )

        // 5. type=, pin=, time= filters
        XCTAssertEqual(ClipboardSearchQuery.parse("type=image").filter(all, now: now, calendar: calendar), [wechatImage])
        XCTAssertEqual(ClipboardSearchQuery.parse("type=图片").filter(all, now: now, calendar: calendar), [wechatImage])
        XCTAssertEqual(ClipboardSearchQuery.parse("type=file").filter(all, now: now, calendar: calendar), [finderFile])
        XCTAssertEqual(ClipboardSearchQuery.parse("pin=true").filter(all, now: now, calendar: calendar), [wechatImage, finderFile])
        XCTAssertEqual(ClipboardSearchQuery.parse("time=today").filter(all, now: now, calendar: calendar), [chromeText, wechatImage])
        XCTAssertEqual(ClipboardSearchQuery.parse("time=yesterday").filter(all, now: now, calendar: calendar), [vscodeText])
        XCTAssertEqual(ClipboardSearchQuery.parse("time=7d").filter(all, now: now, calendar: calendar), [chromeText, wechatImage, vscodeText])
        XCTAssertEqual(ClipboardSearchQuery.parse("time=2026-12-08").filter(all, now: now, calendar: calendar), [vscodeText])

        // 6. Combined multi-condition search
        XCTAssertEqual(
            ClipboardSearchQuery.parse("app=微信 type=image pin=true").filter(all, now: now, calendar: calendar),
            [wechatImage]
        )
        XCTAssertTrue(
            ClipboardSearchQuery.parse("app=Chrome type=image").filter(all, now: now, calendar: calendar).isEmpty
        )

        // 7. Incomplete trailing filter (e.g. "app=") does not wipe out results while typing
        let incomplete = ClipboardSearchQuery.parse("app=")
        XCTAssertEqual(incomplete.activeIncompleteFilter?.key, .app)
        XCTAssertEqual(incomplete.activeIncompleteFilter?.partialValue, "")
        XCTAssertEqual(incomplete.filter(all, now: now, calendar: calendar), all)

        // 8. Chip bar helpers: suggestion apply, prefix insert, filter removal
        let applied = incomplete.applyingSuggestion(key: .app, value: "Google Chrome")
        XCTAssertEqual(applied, "app=\"Google Chrome\" ")

        let parsedCombined = ClipboardSearchQuery.parse("app=\"Google Chrome\" type=text swift")
        XCTAssertEqual(parsedCombined.filters.count, 2)
        XCTAssertEqual(parsedCombined.removingFilter(parsedCombined.filters[0]), "type=text swift")
        XCTAssertEqual(ClipboardSearchQuery.parse("app=").insertingFilterPrefix(.app), "app=")
        XCTAssertEqual(ClipboardSearchQuery.parse("swift").insertingFilterPrefix(.app), "swift app=")
    }

    func testBilibiliTranslatePromptAndThinkStripping() {
        XCTAssertEqual(
            BilibiliTranslateService.buildTextPrompt(text: "Hello", targetLanguage: "zh-Hans"),
            "请将以下文本翻译为中文，直接输出翻译结果，不要进行任何解释。\n\nHello"
        )
        XCTAssertEqual(
            BilibiliTranslateService.buildSummaryPrompt(text: "测试段落", targetLanguage: "zh-Hans"),
            "请用简洁清晰的中文提炼以下内容的核心要点：\n\n测试段落"
        )
        XCTAssertEqual(
            BilibiliTranslateService.stripThinkTags("<think>internal reasoning</think>\n你好世界"),
            "你好世界"
        )
        XCTAssertEqual(AppSettingsData().resolvedBilibiliEnabled, true)
        XCTAssertEqual(AppSettingsData().resolvedBilibiliModel, .flagship35B)
        XCTAssertEqual(AppSettingsData().resolvedSelectionAllowSameLanguage, false)
    }

    func testEncryptedSnippetVaultRoundTripAndZeroPlaintextOnDisk() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("invokecat-vault-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let vaultURL = tmpDir.appendingPathComponent("snippets.vault")
        let saltURL = tmpDir.appendingPathComponent("vault.salt")
        let secretCard = "6225880123458842"
        let secretKey = "sk-live-super-secret-9999"

        let store1 = SnippetStore(vaultURL: vaultURL, saltURL: saltURL, deviceSecretOverride: "device-A:user")
        let added = store1.add(title: "招商银行卡", keyword: "cmb", content: secretCard, isSensitive: true, isPinned: true)
        _ = store1.add(title: "OpenAI 密钥", keyword: "oa", content: secretKey, isSensitive: true)

        XCTAssertEqual(added.maskedPreview, "622••••••••8842")

        // Verify disk file is encrypted binary and does NOT contain plaintext secrets
        let rawOnDisk = try Data(contentsOf: vaultURL)
        let rawString = String(data: rawOnDisk, encoding: .utf8) ?? ""
        XCTAssertFalse(rawString.contains(secretCard))
        XCTAssertFalse(rawString.contains(secretKey))

        // Verify same device key decrypts cleanly
        let store2 = SnippetStore(vaultURL: vaultURL, saltURL: saltURL, deviceSecretOverride: "device-A:user")
        XCTAssertEqual(store2.items.count, 2)
        XCTAssertEqual(store2.search(query: "zhaoshang").first?.content, secretCard)
        XCTAssertEqual(store2.search(query: "cmb").first?.content, secretCard)
        XCTAssertEqual(store2.search(query: "oa").first?.content, secretKey)

        // Verify a different device UUID cannot decrypt the vault
        let storeOtherDevice = SnippetStore(vaultURL: vaultURL, saltURL: saltURL, deviceSecretOverride: "device-B:attacker")
        XCTAssertTrue(storeOtherDevice.items.isEmpty)
    }

    func testSnippetReEditAndToggleSensitivePersistence() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("invokecat-snippet-edit-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let vaultURL = tmpDir.appendingPathComponent("snippets.vault")
        let saltURL = tmpDir.appendingPathComponent("vault.salt")
        let store = SnippetStore(vaultURL: vaultURL, saltURL: saltURL, deviceSecretOverride: "device-edit:user")

        var changeCallbacks = 0
        store.onLocalSnippetsChanged = { changeCallbacks += 1 }

        let added = store.add(title: "旧标题", keyword: "old", content: "secret-value-1234", isSensitive: true, isPinned: false)
        XCTAssertEqual(added.maskedPreview, "sec••••••••1234")
        XCTAssertEqual(changeCallbacks, 1)

        // Toggle masking off -> plaintext preview & sync callback fires
        store.toggleSensitive(added)
        XCTAssertEqual(store.items.first?.isSensitive, false)
        XCTAssertEqual(store.items.first?.maskedPreview, "secret-value-1234")
        XCTAssertEqual(changeCallbacks, 2)

        // Re-edit title, keyword, content, masking & pin state
        var edited = store.items[0]
        edited.title = "新标题"
        edited.keyword = "newkw"
        edited.content = "updated-secret-9999"
        edited.isSensitive = true
        edited.isPinned = true
        store.update(edited)
        XCTAssertEqual(changeCallbacks, 3)

        // Reload from encrypted vault and verify all changes persisted
        let reloaded = SnippetStore(vaultURL: vaultURL, saltURL: saltURL, deviceSecretOverride: "device-edit:user")
        XCTAssertEqual(reloaded.items.count, 1)
        let loaded = try XCTUnwrap(reloaded.items.first)
        XCTAssertEqual(loaded.title, "新标题")
        XCTAssertEqual(loaded.keyword, "newkw")
        XCTAssertEqual(loaded.content, "updated-secret-9999")
        XCTAssertEqual(loaded.isSensitive, true)
        XCTAssertEqual(loaded.isPinned, true)
        XCTAssertEqual(loaded.maskedPreview, "upd••••••••9999")
    }

    func testTranslationChannelPriorityOrder() {
        var settings = AppSettingsData()
        // Default #1 priority is Bilibili
        XCTAssertEqual(settings.enabledTranslationChannelsInPriorityOrder.first?.id, "bilibili")

        // Move Google above Bilibili
        settings.moveTranslationChannel(id: "google", delta: -1)
        XCTAssertEqual(settings.enabledTranslationChannelsInPriorityOrder.first?.id, "google")

        // Disable Google -> falls back to next enabled channel (Bilibili)
        settings.googleEnabled = false
        XCTAssertEqual(settings.enabledTranslationChannelsInPriorityOrder.first?.id, "bilibili")
    }

    func testLauncherUsageStoreFrecencyAndLegacyMigration() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("invokecat-usage-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let usageURL = tmpDir.appendingPathComponent("launcher_usage.json")
        let legacyURL = tmpDir.appendingPathComponent("app_usage.json")

        // Write legacy app_usage.json and ensure migration into unified store
        let legacyData = try JSONEncoder().encode(["/Applications/Safari.app": 4])
        try legacyData.write(to: legacyURL)

        let store = LauncherUsageStore(fileURL: usageURL, legacyAppUsageURL: legacyURL)
        XCTAssertEqual(store.count(for: "app:/Applications/Safari.app"), 4)

        // Frequently used app outranks rarely used built-in feature
        store.recordUsage(for: "action:clipboard")
        XCTAssertGreaterThan(
            store.frecencyScore(for: "app:/Applications/Safari.app"),
            store.frecencyScore(for: "action:clipboard")
        )

        // If built-in feature is used more often, it rises above the app
        for _ in 0..<5 {
            store.recordUsage(for: "action:chineseNumeral")
        }
        XCTAssertGreaterThan(
            store.frecencyScore(for: "action:chineseNumeral"),
            store.frecencyScore(for: "app:/Applications/Safari.app")
        )

        // Verify persistence across reloads
        let reloaded = LauncherUsageStore(fileURL: usageURL, legacyAppUsageURL: nil)
        XCTAssertEqual(reloaded.count(for: "action:chineseNumeral"), 5)
        XCTAssertEqual(reloaded.count(for: "app:/Applications/Safari.app"), 4)
    }

    func testInputSourceRulesAndInputPrimaryMigration() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("invokecat-input-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let suiteName = "test.inputprimary.\(UUID().uuidString)"
        let legacyDefaults = UserDefaults(suiteName: suiteName)!
        defer { legacyDefaults.removePersistentDomain(forName: suiteName) }

        legacyDefaults.set(["com.apple.Terminal": "com.apple.keylayout.ABC"], forKey: "rules")
        legacyDefaults.set("com.tencent.inputmethod.wetype.pinyin", forKey: "defaultSource")

        let settingsURL = tmpDir.appendingPathComponent("settings.json")
        let store = AppSettingsStore(fileURL: settingsURL, legacyInputPrimaryDefaults: legacyDefaults)

        XCTAssertEqual(store.data.hasMigratedInputPrimary, true)
        XCTAssertEqual(store.data.defaultInputSourceID, "com.tencent.inputmethod.wetype.pinyin")
        XCTAssertEqual(store.data.targetInputSourceID(for: "com.apple.Terminal"), "com.apple.keylayout.ABC")
        XCTAssertEqual(store.data.targetInputSourceID(for: "com.apple.Safari"), "com.tencent.inputmethod.wetype.pinyin")

        // Override rule & remove rule
        store.data.setInputSourceRule(bundleID: "com.apple.Safari", sourceID: "com.apple.keylayout.ABC")
        XCTAssertEqual(store.data.targetInputSourceID(for: "com.apple.Safari"), "com.apple.keylayout.ABC")

        store.data.setInputSourceRule(bundleID: "com.apple.Safari", sourceID: nil)
        XCTAssertEqual(store.data.targetInputSourceID(for: "com.apple.Safari"), "com.tencent.inputmethod.wetype.pinyin")
    }

    // MARK: - Cloud Sync E2EE, Selective Settings & Merge Tests

    func testCloudSyncE2EEZeroPlaintextAndWrongPassphraseProtection() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("invokecat-sync-e2ee-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let passphrase = CloudSyncCrypto.generateRecoveryPassphrase()
        XCTAssertTrue(passphrase.hasPrefix("CAT-"))

        var settingsA = AppSettingsData()
        let secretLLMKey = "sk-deepseek-ultra-secret-4242"
        let secretGoogleKey = "AIzaSySecretGoogleKey999"
        settingsA.googleOfficialAPIKey = secretGoogleKey
        settingsA.llmChannels = [
            LLMChannelConfig(
                name: "DeepSeek",
                isEnabled: true,
                baseURL: "https://api.deepseek.com/v1",
                apiKey: secretLLMKey,
                model: "deepseek-chat"
            )
        ]

        let secretSnippetContent = "6225-8801-9988-7766"
        let snippet = SnippetItem(
            title: "银行卡号",
            keyword: "card",
            content: secretSnippetContent,
            isSensitive: true,
            isPinned: true,
            useCount: 3,
            updatedAt: Date(timeIntervalSince1970: 1_750_000_000)
        )

        let payloadA = CloudSyncPayload(
            settings: settingsA.extractSyncableSettings(),
            settingsUpdatedAt: Date(timeIntervalSince1970: 1_750_000_000),
            snippets: [snippet],
            deletedSnippetTombstones: [:]
        )

        let resA = try CloudSyncFolderEngine.synchronize(
            folderURL: tmpDir,
            passphrase: passphrase,
            deviceID: "mac-a",
            deviceName: "MacBook Pro A",
            localPayload: payloadA,
            iterations: 20_000
        )
        XCTAssertTrue(resA.wroteRemoteVault)
        XCTAssertTrue(CloudSyncFolderEngine.hasExistingRemoteVault(in: tmpDir))

        // Verify ZERO plaintext secrets on disk in invokecat-sync.vault
        let vaultURL = CloudSyncFolderEngine.canonicalVaultURL(in: tmpDir)
        let rawVault = try Data(contentsOf: vaultURL)
        let rawText = String(data: rawVault, encoding: .utf8) ?? ""
        XCTAssertFalse(rawText.contains(secretLLMKey))
        XCTAssertFalse(rawText.contains(secretGoogleKey))
        XCTAssertFalse(rawText.contains(secretSnippetContent))
        XCTAssertFalse(rawText.contains("银行卡号"))

        // Wrong passphrase must fail safely and NOT overwrite remote vault
        let emptyPayloadB = CloudSyncPayload(
            settings: AppSettingsData().extractSyncableSettings(),
            settingsUpdatedAt: .distantPast,
            snippets: [],
            deletedSnippetTombstones: [:]
        )
        XCTAssertThrowsError(
            try CloudSyncFolderEngine.synchronize(
                folderURL: tmpDir,
                passphrase: "wrong-passphrase",
                deviceID: "mac-b",
                deviceName: "Mac mini B",
                localPayload: emptyPayloadB,
                iterations: 20_000
            )
        ) { error in
            XCTAssertEqual(error as? CloudSyncError, .invalidPassphraseOrCorrupted)
        }
        XCTAssertEqual(try Data(contentsOf: vaultURL), rawVault)

        // Correct passphrase on Mac B cleanly decrypts and adopts Mac A's data
        let resB = try CloudSyncFolderEngine.synchronize(
            folderURL: tmpDir,
            passphrase: passphrase,
            deviceID: "mac-b",
            deviceName: "Mac mini B",
            localPayload: emptyPayloadB,
            iterations: 20_000
        )
        XCTAssertTrue(resB.localSettingsChanged)
        XCTAssertTrue(resB.localSnippetsChanged)
        XCTAssertFalse(resB.wroteRemoteVault)
        XCTAssertEqual(resB.mergedPayload.settings.googleOfficialAPIKey, secretGoogleKey)
        XCTAssertEqual(resB.mergedPayload.settings.llmChannels.first?.apiKey, secretLLMKey)
        XCTAssertEqual(resB.mergedPayload.snippets.first?.content, secretSnippetContent)
    }

    func testCloudSyncExcludesInputSourceRulesAndTracksSyncableChangesOnly() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("invokecat-sync-scope-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let storeB = AppSettingsStore(
            fileURL: tmpDir.appendingPathComponent("settingsB.json"),
            legacyInputPrimaryDefaults: nil
        )
        var syncTriggerCount = 0
        storeB.onSyncableSettingsChanged = { syncTriggerCount += 1 }

        // Changing input source rules MUST NOT trigger cloud sync or bump syncableSettingsUpdatedAt
        storeB.data.inputSourceSwitchingEnabled = false
        storeB.data.setInputSourceRule(bundleID: "com.apple.Terminal", sourceID: "com.apple.keylayout.ABC")
        storeB.data.defaultInputSourceID = "com.apple.inputmethod.SCIM.ITABC"
        storeB.data.cloudSyncFolderPath = "/Users/demo/iCloud/InvokeCat"
        XCTAssertEqual(syncTriggerCount, 0)
        XCTAssertEqual(storeB.data.resolvedSyncableSettingsUpdatedAt, .distantPast)

        // Changing a syncable setting DOES trigger sync callback
        storeB.data.targetLanguageOverride = "en"
        XCTAssertEqual(syncTriggerCount, 1)
        XCTAssertGreaterThan(storeB.data.resolvedSyncableSettingsUpdatedAt, .distantPast)

        // Applying remote syncable settings from Mac A must NOT touch Mac B's input source rules or local sync path
        var remoteData = AppSettingsData()
        remoteData.targetLanguageOverride = "ja"
        remoteData.surfaceStyle = .liquidGlass
        remoteData.inputSourceSwitchingEnabled = true
        remoteData.setInputSourceRule(bundleID: "com.apple.Terminal", sourceID: "com.other.ime")
        remoteData.defaultInputSourceID = "com.other.default"

        let futureDate = Date().addingTimeInterval(60)
        storeB.applyRemoteSyncableSettings(remoteData.extractSyncableSettings(), updatedAt: futureDate)

        // Syncable fields updated
        XCTAssertEqual(storeB.data.targetLanguageOverride, "ja")
        XCTAssertEqual(storeB.data.resolvedSurfaceStyle, .liquidGlass)
        // Applying remote settings must NOT fire onSyncableSettingsChanged loop
        XCTAssertEqual(syncTriggerCount, 1)
        // Local-only input source rules & sync folder path remain completely intact!
        XCTAssertEqual(storeB.data.inputSourceSwitchingEnabled, false)
        XCTAssertEqual(storeB.data.resolvedInputSourceRules["com.apple.Terminal"], "com.apple.keylayout.ABC")
        XCTAssertEqual(storeB.data.defaultInputSourceID, "com.apple.inputmethod.SCIM.ITABC")
        XCTAssertEqual(storeB.data.cloudSyncFolderPath, "/Users/demo/iCloud/InvokeCat")
    }

    func testCloudSyncSnippetPerItemMergeTombstonesAndConflictCopyConsolidation() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("invokecat-sync-merge-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let t0 = Date(timeIntervalSince1970: 1_750_000_000)
        let t1 = t0.addingTimeInterval(100)
        let t2 = t0.addingTimeInterval(200)
        let passphrase = "sync-merge-secret-pass"

        let sharedEditID = UUID()
        let deletedOnAID = UUID()
        let onlyOnAID = UUID()
        let onlyOnBID = UUID()

        // Mac A: edits sharedEditID at t1, deletes deletedOnAID at t2, adds onlyOnAID at t1
        let payloadA = CloudSyncPayload(
            settings: AppSettingsData().extractSyncableSettings(),
            settingsUpdatedAt: t1,
            snippets: [
                SnippetItem(id: sharedEditID, title: "Shared", keyword: "sh", content: "old-on-A", isSensitive: false, isPinned: false, useCount: 5, updatedAt: t1),
                SnippetItem(id: onlyOnAID, title: "From A", keyword: "fa", content: "hello-A", isSensitive: false, updatedAt: t1)
            ],
            deletedSnippetTombstones: [deletedOnAID: t2]
        )

        // Mac B: edits sharedEditID at t2 (newer!), still has deletedOnAID from t0 (older than A's deletion!), adds onlyOnBID at t1
        let payloadB = CloudSyncPayload(
            settings: AppSettingsData().extractSyncableSettings(),
            settingsUpdatedAt: t0,
            snippets: [
                SnippetItem(id: sharedEditID, title: "Shared", keyword: "sh", content: "newer-on-B", isSensitive: false, isPinned: true, useCount: 2, updatedAt: t2),
                SnippetItem(id: deletedOnAID, title: "To Delete", keyword: "del", content: "stale", isSensitive: false, updatedAt: t0),
                SnippetItem(id: onlyOnBID, title: "From B", keyword: "fb", content: "hello-B", isSensitive: false, updatedAt: t1)
            ],
            deletedSnippetTombstones: [:]
        )

        // Simulate an iCloud Drive conflict copy ("invokecat-sync 2.vault") containing payloadB alongside canonical payloadA
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        let envA = try CloudSyncCrypto.encryptPayload(payloadA, passphrase: passphrase, deviceID: "mac-a", deviceName: "Mac A", iterations: 20_000, now: t2)
        let envB = try CloudSyncCrypto.encryptPayload(payloadB, passphrase: passphrase, deviceID: "mac-b", deviceName: "Mac B", iterations: 20_000, now: t2)
        let canonicalURL = CloudSyncFolderEngine.canonicalVaultURL(in: tmpDir)
        let conflictURL = tmpDir.appendingPathComponent("invokecat-sync 2.vault")
        try enc.encode(envA).write(to: canonicalURL)
        try enc.encode(envB).write(to: conflictURL)

        // Synchronizing consolidates both vaults, merges per item, honors deletion tombstone, and cleans up conflict copy
        let result = try CloudSyncFolderEngine.synchronize(
            folderURL: tmpDir,
            passphrase: passphrase,
            deviceID: "mac-a",
            deviceName: "Mac A",
            localPayload: payloadA,
            iterations: 20_000,
            now: t2
        )

        XCTAssertEqual(result.mergedConflictFileCount, 1)
        XCTAssertTrue(result.wroteRemoteVault)
        XCTAssertFalse(FileManager.default.fileExists(atPath: conflictURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: canonicalURL.path))

        let mergedByID = Dictionary(uniqueKeysWithValues: result.mergedPayload.snippets.map { ($0.id, $0) })
        XCTAssertEqual(mergedByID.count, 3)
        XCTAssertEqual(mergedByID[sharedEditID]?.content, "newer-on-B")
        XCTAssertEqual(mergedByID[sharedEditID]?.isPinned, true)
        XCTAssertEqual(mergedByID[sharedEditID]?.useCount, 5) // Preserves max useCount across devices
        XCTAssertEqual(mergedByID[onlyOnAID]?.content, "hello-A")
        XCTAssertEqual(mergedByID[onlyOnBID]?.content, "hello-B")
        XCTAssertNil(mergedByID[deletedOnAID]) // Deleted on A at t2 > B's t0 -> stays deleted!
        XCTAssertEqual(result.mergedPayload.deletedSnippetTombstones[deletedOnAID], t2)
    }

    func testSnippetStoreTombstonePersistenceAcrossReloads() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("invokecat-tombstone-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let vaultURL = tmpDir.appendingPathComponent("snippets.vault")
        let saltURL = tmpDir.appendingPathComponent("vault.salt")

        let store1 = SnippetStore(vaultURL: vaultURL, saltURL: saltURL, deviceSecretOverride: "device-A:user")
        let keep = store1.add(title: "保留", content: "keep-value")
        let remove = store1.add(title: "删除", content: "remove-value")
        store1.delete(remove)

        XCTAssertEqual(store1.items.map(\.id), [keep.id])
        XCTAssertNotNil(store1.deletedTombstones[remove.id])

        // Reload from encrypted disk vault -> tombstone survives reload
        let store2 = SnippetStore(vaultURL: vaultURL, saltURL: saltURL, deviceSecretOverride: "device-A:user")
        XCTAssertEqual(store2.items.map(\.id), [keep.id])
        XCTAssertNotNil(store2.deletedTombstones[remove.id])
    }

    func testCloudSyncDeduplicatesSameContentAcrossDevicesAndRetiresAbsorbedID() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("invokecat-sync-dedup-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let passphrase = "dedup-test-passphrase"
        let t0 = Date(timeIntervalSince1970: 1_750_000_000)
        let t1 = t0.addingTimeInterval(60)
        let t2 = t0.addingTimeInterval(120)
        let t3 = t0.addingTimeInterval(180)
        let t4 = t0.addingTimeInterval(240)

        let cardIDA = UUID()
        let cardIDB = UUID()
        let addrIDA = UUID()
        let addrIDB = UUID()
        let onlyAID = UUID()
        let onlyBID = UUID()

        // Step 1: Device A enables cloud sync first
        let payloadA = CloudSyncPayload(
            settings: AppSettingsData().extractSyncableSettings(),
            settingsUpdatedAt: t0,
            snippets: [
                SnippetItem(id: cardIDA, title: "招行储蓄卡", keyword: "cmb", content: "6225880123458842", isSensitive: true, isPinned: true, useCount: 7, updatedAt: t0),
                SnippetItem(id: addrIDA, title: "公司地址", keyword: "", content: "上海市浦东新区\r\n张江高科 ", isSensitive: false, isPinned: false, useCount: 1, updatedAt: t0),
                SnippetItem(id: onlyAID, title: "仅在 A", keyword: "a", content: "only-on-a", isSensitive: false, updatedAt: t0)
            ],
            deletedSnippetTombstones: [:]
        )

        let syncA1 = try CloudSyncFolderEngine.synchronize(
            folderURL: tmpDir,
            passphrase: passphrase,
            deviceID: "mac-a",
            deviceName: "Mac A",
            localPayload: payloadA,
            iterations: 20_000,
            now: t0
        )
        XCTAssertTrue(syncA1.wroteRemoteVault)
        XCTAssertEqual(syncA1.mergedPayload.snippets.count, 3)

        // Step 2: Device B enables cloud sync later with overlapping snippets (different random UUIDs!)
        let payloadB = CloudSyncPayload(
            settings: AppSettingsData().extractSyncableSettings(),
            settingsUpdatedAt: t0,
            snippets: [
                // Same bank card with extra surrounding whitespace, newer timestamp, empty keyword
                SnippetItem(id: cardIDB, title: "", keyword: "", content: "  6225880123458842\n", isSensitive: true, isPinned: false, useCount: 2, updatedAt: t1),
                // Same address with LF line ending instead of CRLF
                SnippetItem(id: addrIDB, title: "公司地址", keyword: "addr", content: "上海市浦东新区\n张江高科", isSensitive: false, isPinned: false, useCount: 4, updatedAt: t1),
                SnippetItem(id: onlyBID, title: "仅在 B", keyword: "b", content: "only-on-b", isSensitive: false, updatedAt: t1)
            ],
            deletedSnippetTombstones: [:]
        )

        let syncB1 = try CloudSyncFolderEngine.synchronize(
            folderURL: tmpDir,
            passphrase: passphrase,
            deviceID: "mac-b",
            deviceName: "Mac B",
            localPayload: payloadB,
            iterations: 20_000,
            now: t2
        )
        XCTAssertEqual(syncB1.deduplicatedSnippetCount, 2)
        XCTAssertTrue(syncB1.wroteRemoteVault)
        XCTAssertEqual(syncB1.mergedPayload.snippets.count, 4)

        let mergedByID = Dictionary(uniqueKeysWithValues: syncB1.mergedPayload.snippets.map { ($0.id, $0) })
        // Card winner is cardIDB (newer t1 > t0), but inherits non-empty title, keyword, pin & max useCount from cardIDA
        let mergedCard = try XCTUnwrap(mergedByID[cardIDB])
        XCTAssertEqual(mergedCard.title, "招行储蓄卡")
        XCTAssertEqual(mergedCard.keyword, "cmb")
        XCTAssertEqual(mergedCard.isPinned, true)
        XCTAssertEqual(mergedCard.useCount, 7)
        XCTAssertNil(mergedByID[cardIDA])
        XCTAssertEqual(syncB1.mergedPayload.deletedSnippetTombstones[cardIDA], t2)

        // Address winner is addrIDB, addrIDA is tombstoned
        XCTAssertNotNil(mergedByID[addrIDB])
        XCTAssertNil(mergedByID[addrIDA])
        XCTAssertEqual(syncB1.mergedPayload.deletedSnippetTombstones[addrIDA], t2)

        // Step 3: Even if Device B edits the winning card's content before Device A syncs again,
        // Device A's old cardIDA must be retired by its tombstone and NOT resurrect as a duplicate!
        var editedPayloadB = syncB1.mergedPayload
        if let idx = editedPayloadB.snippets.firstIndex(where: { $0.id == cardIDB }) {
            editedPayloadB.snippets[idx].content = "6225880123459999"
            editedPayloadB.snippets[idx].updatedAt = t3
        }
        _ = try CloudSyncFolderEngine.synchronize(
            folderURL: tmpDir,
            passphrase: passphrase,
            deviceID: "mac-b",
            deviceName: "Mac B",
            localPayload: editedPayloadB,
            iterations: 20_000,
            now: t3
        )

        let syncA2 = try CloudSyncFolderEngine.synchronize(
            folderURL: tmpDir,
            passphrase: passphrase,
            deviceID: "mac-a",
            deviceName: "Mac A",
            localPayload: payloadA,
            iterations: 20_000,
            now: t4
        )
        XCTAssertTrue(syncA2.localSnippetsChanged)
        XCTAssertFalse(syncA2.wroteRemoteVault)
        XCTAssertEqual(syncA2.mergedPayload.snippets.count, 4)
        XCTAssertNil(syncA2.mergedPayload.snippets.first(where: { $0.id == cardIDA }))
        XCTAssertEqual(syncA2.mergedPayload.snippets.first(where: { $0.id == cardIDB })?.content, "6225880123459999")

        // Step 4: Subsequent idle sync writes nothing to disk or cloud
        let syncA3 = try CloudSyncFolderEngine.synchronize(
            folderURL: tmpDir,
            passphrase: passphrase,
            deviceID: "mac-a",
            deviceName: "Mac A",
            localPayload: syncA2.mergedPayload,
            iterations: 20_000,
            now: t4
        )
        XCTAssertFalse(syncA3.localSettingsChanged)
        XCTAssertFalse(syncA3.localSnippetsChanged)
        XCTAssertFalse(syncA3.wroteRemoteVault)
        XCTAssertEqual(syncA3.deduplicatedSnippetCount, 0)
    }

    func testCloudSyncSubsecondTimestampStabilityAndDuplicateIDsSafety() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("invokecat-sync-ts-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let passphrase = "timestamp-stability-pass"
        let subsecondDate = Date(timeIntervalSince1970: 1_750_000_123.789)
        let id = UUID()

        let snippet = SnippetItem(
            id: id,
            title: "Token",
            keyword: "tk",
            content: "tok_live_abc",
            isSensitive: true,
            useCount: 1,
            updatedAt: subsecondDate
        )
        let payloadWithSubsecond = CloudSyncPayload(
            settings: AppSettingsData().extractSyncableSettings(),
            settingsUpdatedAt: subsecondDate,
            snippets: [snippet],
            deletedSnippetTombstones: [:]
        )

        // First upload writes ISO-8601 whole-second timestamps to vault
        let first = try CloudSyncFolderEngine.synchronize(
            folderURL: tmpDir,
            passphrase: passphrase,
            deviceID: "mac-a",
            deviceName: "Mac A",
            localPayload: payloadWithSubsecond,
            iterations: 20_000,
            now: subsecondDate
        )
        XCTAssertTrue(first.wroteRemoteVault)

        // Second sync with the SAME sub-second local timestamps must NOT trigger spurious remote rewrite
        let second = try CloudSyncFolderEngine.synchronize(
            folderURL: tmpDir,
            passphrase: passphrase,
            deviceID: "mac-a",
            deviceName: "Mac A",
            localPayload: payloadWithSubsecond,
            iterations: 20_000,
            now: subsecondDate.addingTimeInterval(5)
        )
        XCTAssertFalse(second.wroteRemoteVault)
        XCTAssertFalse(second.localSettingsChanged)
        XCTAssertFalse(second.localSnippetsChanged)

        // Duplicate UUIDs within the same array must not crash and should merge cleanly
        let dupA = SnippetItem(id: id, title: "Old", content: "v1", useCount: 1, updatedAt: Date(timeIntervalSince1970: 1_750_000_000))
        let dupB = SnippetItem(id: id, title: "New", content: "v2", useCount: 4, updatedAt: Date(timeIntervalSince1970: 1_750_000_010))
        let merged = CloudSyncMerger.mergeSnippetsDetailed(
            localItems: [dupA, dupB],
            localTombstones: [:],
            remoteItems: [dupA],
            remoteTombstones: [:],
            now: Date(timeIntervalSince1970: 1_750_000_020)
        )
        XCTAssertEqual(merged.items.count, 1)
        XCTAssertEqual(merged.items.first?.title, "New")
        XCTAssertEqual(merged.items.first?.useCount, 4)
        XCTAssertEqual(merged.deduplicatedCount, 1)

        // Conflict copy detection helper
        XCTAssertFalse(CloudSyncFolderEngine.hasConflictOrPendingVaultFiles(in: tmpDir))
        let conflictURL = tmpDir.appendingPathComponent("invokecat-sync 2.vault")
        try Data("stub".utf8).write(to: conflictURL)
        XCTAssertTrue(CloudSyncFolderEngine.hasConflictOrPendingVaultFiles(in: tmpDir))
    }

    func testSnippetStoreLocalAddDeduplicationAndCaseSensitivity() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("invokecat-local-dedup-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let vaultURL = tmpDir.appendingPathComponent("snippets.vault")
        let saltURL = tmpDir.appendingPathComponent("vault.salt")
        let store = SnippetStore(vaultURL: vaultURL, saltURL: saltURL, deviceSecretOverride: "device-dedup:user")

        let first = store.add(title: "API Key", keyword: "ak", content: "sk-Secret-123", isSensitive: true, isPinned: false)
        // Re-adding same normalized content (with whitespace/newline difference) updates existing entry instead of duplicating
        let second = store.add(title: "OpenAI API Key", keyword: "", content: "  sk-Secret-123\n", isSensitive: true, isPinned: true)
        XCTAssertEqual(store.items.count, 1)
        XCTAssertEqual(second.id, first.id)
        XCTAssertEqual(store.items.first?.title, "OpenAI API Key")
        XCTAssertEqual(store.items.first?.keyword, "ak") // Preserved existing non-empty keyword
        XCTAssertEqual(store.items.first?.isPinned, true)

        // Content comparison is case-sensitive so distinct case-sensitive secrets remain separate
        _ = store.add(title: "Lowercase Key", keyword: "lk", content: "sk-secret-123", isSensitive: true)
        XCTAssertEqual(store.items.count, 2)
    }

    // MARK: - GitHub Release Updater Tests

    func testSemanticVersionParsingAndComparison() {
        XCTAssertEqual(SemanticVersion(parsing: "v1.0.0"), SemanticVersion(major: 1, minor: 0, patch: 0))
        XCTAssertEqual(SemanticVersion(parsing: "1.2"), SemanticVersion(major: 1, minor: 2, patch: 0))
        XCTAssertEqual(SemanticVersion(parsing: "V2.3.4+build.9"), SemanticVersion(major: 2, minor: 3, patch: 4))
        XCTAssertNil(SemanticVersion(parsing: "not-a-version"))

        XCTAssertLessThan(SemanticVersion(parsing: "1.0.0")!, SemanticVersion(parsing: "1.0.1")!)
        XCTAssertLessThan(SemanticVersion(parsing: "1.0.9")!, SemanticVersion(parsing: "1.1.0")!)
        XCTAssertLessThan(SemanticVersion(parsing: "1.9.9")!, SemanticVersion(parsing: "2.0.0")!)
        XCTAssertLessThan(SemanticVersion(parsing: "1.1.0-beta.1")!, SemanticVersion(parsing: "1.1.0")!)
        XCTAssertLessThan(SemanticVersion(parsing: "1.1.0-beta.2")!, SemanticVersion(parsing: "1.1.0-beta.10")!)
        XCTAssertEqual(SemanticVersion(parsing: "v1.0.0"), SemanticVersion(parsing: "1.0.0"))
    }

    func testGitHubReleaseEvaluationAndAssetSelection() {
        let baseURL = URL(string: "https://github.com/keleus/InvokeCat/releases/tag/v1.1.0")!
        let dmgUniversal = GitHubReleaseAsset(
            name: "InvokeCat-v1.1.0-universal.dmg",
            browserDownloadURL: URL(string: "https://example.com/InvokeCat-v1.1.0-universal.dmg")!,
            size: 5_000_000
        )
        let dmgIntel = GitHubReleaseAsset(
            name: "InvokeCat-v1.1.0-x86_64.dmg",
            browserDownloadURL: URL(string: "https://example.com/InvokeCat-v1.1.0-x86_64.dmg")!,
            size: 3_000_000
        )
        let zipUniversal = GitHubReleaseAsset(
            name: "InvokeCat-v1.1.0-universal.zip",
            browserDownloadURL: URL(string: "https://example.com/InvokeCat-v1.1.0-universal.zip")!,
            size: 4_800_000
        )
        let checksum = GitHubReleaseAsset(
            name: "InvokeCat-v1.1.0-universal.dmg.sha256",
            browserDownloadURL: URL(string: "https://example.com/InvokeCat-v1.1.0-universal.dmg.sha256")!,
            size: 100
        )

        let release = GitHubReleaseInfo(
            tagName: "v1.1.0",
            name: "InvokeCat v1.1.0",
            body: "Bug fixes",
            htmlURL: baseURL,
            assets: [zipUniversal, dmgIntel, checksum, dmgUniversal]
        )

        let preferredArm = release.preferredInstallAsset(architecture: "arm64")
        XCTAssertEqual(preferredArm, dmgUniversal)
        XCTAssertEqual(release.checksumAsset(for: dmgUniversal), checksum)

        let availabilityNew = GitHubReleaseUpdaterCore.evaluate(
            currentVersion: "1.0.0",
            latestRelease: release,
            architecture: "arm64"
        )
        XCTAssertEqual(availabilityNew, .updateAvailable(release: release, asset: dmgUniversal))

        let availabilitySame = GitHubReleaseUpdaterCore.evaluate(
            currentVersion: "1.1.0",
            latestRelease: release,
            architecture: "arm64"
        )
        XCTAssertEqual(availabilitySame, .upToDate)
    }

    func testSHA256ParsingAndFileDigest() throws {
        let tmpFile = FileManager.default.temporaryDirectory.appendingPathComponent("invokecat-sha-\(UUID().uuidString).bin")
        try Data("InvokeCat".utf8).write(to: tmpFile)
        defer { try? FileManager.default.removeItem(at: tmpFile) }

        let digest = try GitHubReleaseUpdaterCore.sha256Hex(of: tmpFile)
        XCTAssertEqual(digest.count, 64)

        let shasumText = """
        \(digest)  InvokeCat-v1.0.0-universal.dmg
        0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef  other.dmg
        """
        XCTAssertEqual(
            GitHubReleaseUpdaterCore.parseSHA256(from: shasumText, matchingFileName: "InvokeCat-v1.0.0-universal.dmg"),
            digest
        )
        XCTAssertEqual(
            GitHubReleaseUpdaterCore.parseSHA256(from: digest, matchingFileName: "anything.dmg"),
            digest
        )
    }

    // MARK: - Built-in Pinyin Engine & Search Optimization Tests

    func testBuiltInPinyinEnginePolyphonesInitialsHybridAndNoGapFalsePositives() {
        // 1. Full pinyin, incremental prefix, and initials
        for step in ["w", "we", "wei", "weix", "weixi", "weixin", "wx"] {
            XCTAssertNotNil(PinyinEngine.match(query: step, in: "微信"), "Expected '\(step)' to match '微信'")
        }
        let fullScore = PinyinEngine.match(query: "weixin", in: "微信")?.score ?? 0
        let initialsScore = PinyinEngine.match(query: "wx", in: "微信")?.score ?? 0
        let subScore = PinyinEngine.match(query: "wx", in: "企业微信")?.score ?? 0
        XCTAssertGreaterThan(fullScore, initialsScore)
        XCTAssertGreaterThan(initialsScore, subScore)

        // 2. Polyphones (multi-pronunciation characters)
        XCTAssertNotNil(PinyinEngine.match(query: "zsyhk", in: "招商银行卡"))
        XCTAssertNotNil(PinyinEngine.match(query: "yinhang", in: "招商银行卡"))
        XCTAssertNotNil(PinyinEngine.match(query: "yhk", in: "招商银行卡"))
        XCTAssertNotNil(PinyinEngine.match(query: "zhaosyhk", in: "招商银行卡"))
        XCTAssertNotNil(PinyinEngine.match(query: "zsyinhang", in: "招商银行卡"))
        XCTAssertNotNil(PinyinEngine.match(query: "zhsh", in: "招商银行卡"))

        XCTAssertNotNil(PinyinEngine.match(query: "wyyyy", in: "网易云音乐"))
        XCTAssertNotNil(PinyinEngine.match(query: "yinyue", in: "网易云音乐"))
        XCTAssertNotNil(PinyinEngine.match(query: "yy", in: "音乐"))
        XCTAssertNotNil(PinyinEngine.match(query: "chongqing", in: "重庆"))
        XCTAssertNotNil(PinyinEngine.match(query: "cq", in: "重庆"))
        XCTAssertNotNil(PinyinEngine.match(query: "huankuan", in: "还款"))
        XCTAssertNotNil(PinyinEngine.match(query: "hk", in: "还款"))
        XCTAssertNotNil(PinyinEngine.match(query: "kuaiji", in: "会计"))
        XCTAssertNotNil(PinyinEngine.match(query: "kj", in: "会计"))
        XCTAssertNotNil(PinyinEngine.match(query: "huiji", in: "会计"))

        // 3. ü / v dual variants
        XCTAssertNotNil(PinyinEngine.match(query: "lvse", in: "绿色"))
        XCTAssertNotNil(PinyinEngine.match(query: "luse", in: "绿色"))
        XCTAssertNotNil(PinyinEngine.match(query: "lvxing", in: "旅行"))
        XCTAssertNotNil(PinyinEngine.match(query: "luxing", in: "旅行"))
        XCTAssertNotNil(PinyinEngine.match(query: "nver", in: "女儿"))
        XCTAssertNotNil(PinyinEngine.match(query: "nuer", in: "女儿"))

        // 4. Mixed CJK + ASCII & Traditional Chinese
        XCTAssertNotNil(PinyinEngine.match(query: "uujsq", in: "UU加速器"))
        XCTAssertNotNil(PinyinEngine.match(query: "uujiasuqi", in: "UU加速器"))
        XCTAssertNotNil(PinyinEngine.match(query: "uujsq", in: "UU 加速器"))
        XCTAssertNotNil(PinyinEngine.match(query: "招商yhk", in: "招商银行卡"))
        XCTAssertNotNil(PinyinEngine.match(query: "bwl", in: "備忘錄"))
        XCTAssertNotNil(PinyinEngine.match(query: "beiwanglu", in: "備忘錄"))

        // 5. Rejects non-contiguous (gap) and cross-syllable garbage matches
        XCTAssertNil(PinyinEngine.match(query: "uu", in: "jen.hushu@gmail.com"))
        XCTAssertNil(PinyinEngine.match(query: "uu", in: "我的邮箱 jen.hushu@gmail.com"))
        XCTAssertNil(PinyinEngine.match(query: "zsk", in: "招商银行卡"))
        XCTAssertNil(PinyinEngine.match(query: "angy", in: "招商银行卡"))
    }

    func testSnippetSearchRejectsGapMatchingAndPrioritizesContiguousContentAndTitle() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("invokecat-snippet-search-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let store = SnippetStore(
            vaultURL: tmpDir.appendingPathComponent("snippets.vault"),
            saltURL: tmpDir.appendingPathComponent("vault.salt"),
            deviceSecretOverride: "device-search:user"
        )

        let emailSnippet = store.add(
            title: "个人邮箱",
            keyword: "",
            content: "jen.hushu@gmail.com",
            isSensitive: false
        )
        let uuTitleSnippet = store.add(
            title: "UU 加速器账号",
            keyword: "",
            content: "gamer_account_01",
            isSensitive: false
        )
        let uuContentSnippet = store.add(
            title: "测试备用邮箱",
            keyword: "",
            content: "uu@example.com",
            isSensitive: false
        )
        let companySnippet = store.add(
            title: "发票抬头",
            keyword: "",
            content: "杭州某某科技有限公司",
            isSensitive: false
        )
        let sensitiveBankSnippet = store.add(
            title: "招商银行卡",
            keyword: "cmb",
            content: "6225880123458842",
            isSensitive: true
        )

        // 1. Searching "uu" MUST NOT match "jen.hushu@gmail.com" (no gap/subsequence search)
        let uuResults = store.search(query: "uu")
        XCTAssertEqual(uuResults.map(\.id), [uuTitleSnippet.id, uuContentSnippet.id])
        XCTAssertFalse(uuResults.contains(where: { $0.id == emailSnippet.id }))

        // 2. Contiguous email content search works cleanly
        XCTAssertEqual(store.search(query: "hushu").first?.id, emailSnippet.id)
        XCTAssertEqual(store.search(query: "jen.hushu").first?.id, emailSnippet.id)

        // 3. Direct contiguous match outranks Pinyin match
        let wxContent = store.add(title: "开发备注", content: "wx_bot_token", isSensitive: false)
        let wxTitlePinyin = store.add(title: "微信支付备注", content: "123456", isSensitive: true)
        let wxResults = store.search(query: "wx")
        XCTAssertEqual(wxResults.prefix(2).map(\.id), [wxContent.id, wxTitlePinyin.id])

        // 4. Chinese Pinyin & initials work on both title and non-sensitive content (including polyphones)
        XCTAssertEqual(store.search(query: "gryx").first?.id, emailSnippet.id)
        XCTAssertEqual(store.search(query: "gerenyouxiang").first?.id, emailSnippet.id)
        XCTAssertEqual(store.search(query: "hzmm").first?.id, companySnippet.id)
        XCTAssertEqual(store.search(query: "hangzhou").first?.id, companySnippet.id)
        XCTAssertEqual(store.search(query: "fptt").first?.id, companySnippet.id)
        XCTAssertEqual(store.search(query: "zsyhk").first?.id, sensitiveBankSnippet.id)
        XCTAssertEqual(store.search(query: "yinhang").first?.id, sensitiveBankSnippet.id)

        // 5. Sensitive snippet content stays hidden from search; non-contiguous pinyin is rejected
        XCTAssertTrue(store.search(query: "6225").isEmpty)
        XCTAssertTrue(store.search(query: "zsk").isEmpty)

        // 6. Multi-token contiguous AND search works (e.g. "个人 邮箱")
        XCTAssertEqual(store.search(query: "个人 邮箱").first?.id, emailSnippet.id)
        XCTAssertEqual(store.search(query: "fapiao hangzhou").first?.id, companySnippet.id)
    }

    func testClipboardSearchSupportsChinesePinyinAndInitials() {
        let now = Date()
        let emailItem = ClipboardItem(
            kind: .text,
            text: "jen.hushu@gmail.com",
            sourceAppName: "Mail",
            createdAt: now,
            contentHash: "c1"
        )
        let receiptText = ClipboardItem(
            kind: .text,
            text: "增值税电子发票 金额 壹拾元整",
            sourceAppName: "网易云音乐",
            sourceAppBundleID: "com.netease.163music",
            createdAt: now,
            contentHash: "c2"
        )
        let bankNote = ClipboardItem(
            kind: .text,
            text: "招商银行绿色通道还款提醒",
            sourceAppName: "备忘录",
            sourceAppBundleID: "com.apple.Notes",
            createdAt: now,
            contentHash: "c3"
        )
        let all = [emailItem, receiptText, bankNote]

        // 1. Plain Chinese content supports full pinyin and initials
        XCTAssertEqual(ClipboardSearchQuery.parse("fapiao").filter(all, now: now), [receiptText])
        XCTAssertEqual(ClipboardSearchQuery.parse("fp ysyz").filter(all, now: now), [receiptText])
        XCTAssertEqual(ClipboardSearchQuery.parse("zzsdzfp").filter(all, now: now), [receiptText])
        XCTAssertEqual(ClipboardSearchQuery.parse("zsyh").filter(all, now: now), [bankNote])
        XCTAssertEqual(ClipboardSearchQuery.parse("lvse huankuan").filter(all, now: now), [bankNote])

        // 2. app= filter supports Pinyin & polyphones
        XCTAssertEqual(ClipboardSearchQuery.parse("app=wyyyy").filter(all, now: now), [receiptText])
        XCTAssertEqual(ClipboardSearchQuery.parse("app=yinyue").filter(all, now: now), [receiptText])
        XCTAssertEqual(ClipboardSearchQuery.parse("app=bwl").filter(all, now: now), [bankNote])

        // 3. No gap false positives
        XCTAssertTrue(ClipboardSearchQuery.parse("uu").filter(all, now: now).isEmpty)
        XCTAssertTrue(ClipboardSearchQuery.parse("zsk").filter(all, now: now).isEmpty)
    }

    func testAddClipboardItemToSnippetsDeduplicationAndKindValidation() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("invokecat-clip-to-snippet-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let vaultURL = tmpDir.appendingPathComponent("snippets.vault")
        let saltURL = tmpDir.appendingPathComponent("vault.salt")
        let store = SnippetStore(vaultURL: vaultURL, saltURL: saltURL, deviceSecretOverride: "device-clip:user")

        var changeCallbacks = 0
        store.onLocalSnippetsChanged = { changeCallbacks += 1 }

        // 1. Plain text item adds as non-sensitive searchable memo
        let textItem = ClipboardItem(
            kind: .text,
            text: "公司开票抬头\r\n杭州某某科技有限公司",
            sourceAppName: "Notes",
            contentHash: "t1"
        )
        XCTAssertNil(store.existingSnippet(matchingClipboardItem: textItem))

        let firstResult = store.addFromClipboard(textItem)
        guard case .added(let addedSnippet) = firstResult else {
            return XCTFail("Expected .added, got \(firstResult)")
        }
        XCTAssertEqual(addedSnippet.title, "")
        XCTAssertEqual(addedSnippet.keyword, "")
        XCTAssertEqual(addedSnippet.content, "公司开票抬头\r\n杭州某某科技有限公司")
        XCTAssertFalse(addedSnippet.isSensitive)
        XCTAssertFalse(addedSnippet.isPinned)
        XCTAssertEqual(addedSnippet.displayTitle, "公司开票抬头 杭州某某科技有限公司")
        XCTAssertEqual(changeCallbacks, 1)
        XCTAssertEqual(store.existingSnippet(matchingClipboardItem: textItem)?.id, addedSnippet.id)
        XCTAssertEqual(store.search(query: "kaipiao").first?.id, addedSnippet.id)

        // 2. Duplicate clipboard text (even with normalized whitespace/line endings) returns .alreadyExists without mutating or firing sync
        let duplicateTextItem = ClipboardItem(
            kind: .text,
            text: "  公司开票抬头\n杭州某某科技有限公司 \n",
            sourceAppName: "WeChat",
            contentHash: "t2"
        )
        let dupResult = store.addFromClipboard(duplicateTextItem)
        XCTAssertEqual(dupResult, .alreadyExists(addedSnippet))
        XCTAssertEqual(store.items.count, 1)
        XCTAssertEqual(changeCallbacks, 1)

        // 3. Existing sensitive snippet must NOT be unmasked or overwritten when re-added from clipboard
        let secret = store.add(
            title: "OpenAI Key",
            keyword: "oa",
            content: "sk-secret-clipboard-9876",
            isSensitive: true,
            isPinned: true
        )
        XCTAssertEqual(changeCallbacks, 2)

        let secretClipboardItem = ClipboardItem(
            kind: .text,
            text: "sk-secret-clipboard-9876",
            sourceAppName: "Terminal",
            contentHash: "t3"
        )
        let existingSecretResult = store.addFromClipboard(secretClipboardItem)
        XCTAssertEqual(existingSecretResult, .alreadyExists(secret))
        let persistedSecret = try XCTUnwrap(store.items.first(where: { $0.id == secret.id }))
        XCTAssertEqual(persistedSecret.title, "OpenAI Key")
        XCTAssertEqual(persistedSecret.keyword, "oa")
        XCTAssertTrue(persistedSecret.isSensitive)
        XCTAssertTrue(persistedSecret.isPinned)
        XCTAssertEqual(changeCallbacks, 2)

        // 4. Empty/whitespace text is rejected
        let blankItem = ClipboardItem(kind: .text, text: "   \n\t  ", contentHash: "t4")
        XCTAssertEqual(store.addFromClipboard(blankItem), .emptyContent)
        XCTAssertNil(store.existingSnippet(matchingClipboardItem: blankItem))

        // 5. Non-text items (image & file) are rejected with unsupportedKind
        let imageItem = ClipboardItem(
            kind: .image,
            imageFilename: "shot.png",
            imageWidth: 800,
            imageHeight: 600,
            contentHash: "i1"
        )
        XCTAssertEqual(store.addFromClipboard(imageItem), .unsupportedKind(.image))
        XCTAssertNil(store.existingSnippet(matchingClipboardItem: imageItem))

        let fileItem = ClipboardItem(
            kind: .file,
            filePaths: ["/tmp/demo.txt"],
            contentHash: "f1"
        )
        XCTAssertEqual(store.addFromClipboard(fileItem), .unsupportedKind(.file))
        XCTAssertNil(store.existingSnippet(matchingClipboardItem: fileItem))
        XCTAssertEqual(store.items.count, 2)
        XCTAssertEqual(changeCallbacks, 2)

        // 6. Persists cleanly across encrypted vault reload
        let reloaded = SnippetStore(vaultURL: vaultURL, saltURL: saltURL, deviceSecretOverride: "device-clip:user")
        XCTAssertEqual(reloaded.items.count, 2)
        XCTAssertEqual(reloaded.existingSnippet(matchingClipboardItem: textItem)?.id, addedSnippet.id)
    }

    func testSaveClipboardAsSecretCreationUpgradeAndIdempotency() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("invokecat-clip-secret-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let vaultURL = tmpDir.appendingPathComponent("snippets.vault")
        let saltURL = tmpDir.appendingPathComponent("vault.salt")
        let store = SnippetStore(vaultURL: vaultURL, saltURL: saltURL, deviceSecretOverride: "device-secret:user")

        var changeCallbacks = 0
        store.onLocalSnippetsChanged = { changeCallbacks += 1 }

        // 1. Add new clipboard text as masked secret with title & keyword
        let apiKeyItem = ClipboardItem(
            kind: .text,
            text: "sk-live-secret-token-7788",
            sourceAppName: "Safari",
            contentHash: "s1"
        )
        let addedResult = store.saveClipboardAsSecret(apiKeyItem, title: "DeepSeek 密钥", keyword: "ds")
        guard case .added(let secret) = addedResult else {
            return XCTFail("Expected .added, got \(addedResult)")
        }
        XCTAssertTrue(secret.isSensitive)
        XCTAssertEqual(secret.title, "DeepSeek 密钥")
        XCTAssertEqual(secret.keyword, "ds")
        XCTAssertEqual(secret.maskedPreview, "sk-••••••••7788")
        XCTAssertEqual(changeCallbacks, 1)
        // Searchable by title/keyword/Pinyin, NOT by raw secret content
        XCTAssertEqual(store.search(query: "ds").first?.id, secret.id)
        XCTAssertEqual(store.search(query: "miyao").first?.id, secret.id)
        XCTAssertTrue(store.search(query: "7788").isEmpty)

        // 2. Saving again with identical title/keyword is a no-op (.alreadyExists)
        let unchangedResult = store.saveClipboardAsSecret(apiKeyItem, title: "DeepSeek 密钥", keyword: "ds")
        XCTAssertEqual(unchangedResult, .alreadyExists(secret))
        XCTAssertEqual(changeCallbacks, 1)

        // 3. Updating title/keyword on existing secret returns .updatedExisting
        let renamedResult = store.saveClipboardAsSecret(apiKeyItem, title: "DeepSeek 生产密钥", keyword: "dsprod")
        guard case .updatedExisting(let renamed) = renamedResult else {
            return XCTFail("Expected .updatedExisting, got \(renamedResult)")
        }
        XCTAssertEqual(renamed.id, secret.id)
        XCTAssertEqual(renamed.title, "DeepSeek 生产密钥")
        XCTAssertEqual(renamed.keyword, "dsprod")
        XCTAssertTrue(renamed.isSensitive)
        XCTAssertEqual(changeCallbacks, 2)

        // 4. Add untitled secret directly -> displayTitle falls back to "加密条目"
        let untitledItem = ClipboardItem(kind: .text, text: "6225880199991111", contentHash: "s2")
        guard case .added(let untitledSecret) = store.saveClipboardAsSecret(untitledItem) else {
            return XCTFail("Expected .added for untitled secret")
        }
        XCTAssertTrue(untitledSecret.isSensitive)
        XCTAssertEqual(untitledSecret.title, "")
        XCTAssertEqual(untitledSecret.displayTitle, "加密条目")
        XCTAssertEqual(changeCallbacks, 3)

        // 5. Upgrade an existing plaintext memo to a masked secret while preserving UUID
        let cardItem = ClipboardItem(kind: .text, text: "6228480012345678", contentHash: "s3")
        guard case .added(let plainMemo) = store.addFromClipboard(cardItem) else {
            return XCTFail("Expected .added for plaintext memo")
        }
        XCTAssertFalse(plainMemo.isSensitive)
        XCTAssertEqual(changeCallbacks, 4)

        let upgradedResult = store.saveClipboardAsSecret(cardItem, title: "农行储蓄卡", keyword: "abc")
        guard case .updatedExisting(let upgraded) = upgradedResult else {
            return XCTFail("Expected .updatedExisting when upgrading plaintext memo to secret, got \(upgradedResult)")
        }
        XCTAssertEqual(upgraded.id, plainMemo.id)
        XCTAssertTrue(upgraded.isSensitive)
        XCTAssertEqual(upgraded.title, "农行储蓄卡")
        XCTAssertEqual(upgraded.keyword, "abc")
        XCTAssertEqual(changeCallbacks, 5)

        // 6. Reject empty text, image, and file items
        XCTAssertEqual(
            store.saveClipboardAsSecret(ClipboardItem(kind: .text, text: "  \n ", contentHash: "s4"), title: "Empty"),
            .emptyContent
        )
        XCTAssertEqual(
            store.saveClipboardAsSecret(ClipboardItem(kind: .image, imageFilename: "a.png", contentHash: "s5")),
            .unsupportedKind(.image)
        )
        XCTAssertEqual(
            store.saveClipboardAsSecret(ClipboardItem(kind: .file, filePaths: ["/tmp/a.txt"], contentHash: "s6")),
            .unsupportedKind(.file)
        )
        XCTAssertEqual(changeCallbacks, 5)

        // 7. Encrypted disk file contains zero plaintext secret and reloads cleanly
        let rawOnDisk = String(data: try Data(contentsOf: vaultURL), encoding: .utf8) ?? ""
        XCTAssertFalse(rawOnDisk.contains("sk-live-secret-token-7788"))
        XCTAssertFalse(rawOnDisk.contains("6228480012345678"))

        let reloaded = SnippetStore(vaultURL: vaultURL, saltURL: saltURL, deviceSecretOverride: "device-secret:user")
        XCTAssertEqual(reloaded.items.count, 3)
        let loadedUpgraded = try XCTUnwrap(reloaded.existingSnippet(matchingClipboardItem: cardItem))
        XCTAssertEqual(loadedUpgraded.id, plainMemo.id)
        XCTAssertTrue(loadedUpgraded.isSensitive)
        XCTAssertEqual(loadedUpgraded.title, "农行储蓄卡")
    }

    func testTimeConverterTimestampsArbitraryDatesAndAutoDetect() throws {
        let tz = try XCTUnwrap(TimeZone(secondsFromGMT: 8 * 3600))
        let now = Date(timeIntervalSince1970: 1_798_006_930) // 2026-12-23 14:22:10 UTC+8

        // 1. Millisecond timestamp (including JSON quotes/comma) converts to clean normal datetime
        let msRes = try XCTUnwrap(TimeConverter.convert("\"1798006930456\",", now: now, timeZone: tz))
        XCTAssertEqual(msRes.sourceDescription, "毫秒级时间戳")
        XCTAssertTrue(msRes.hasMilliseconds)
        XCTAssertEqual(msRes.options.first?.value, "2026-12-23 14:22:10")
        XCTAssertEqual(msRes.options.first(where: { $0.id == "localMs" })?.value, "2026-12-23 14:22:10.456")
        XCTAssertEqual(msRes.options.first(where: { $0.id == "tsSec" })?.value, "1798006930")
        XCTAssertEqual(msRes.options.first(where: { $0.id == "tsMs" })?.value, "1798006930456")

        // Auto-detect on millisecond timestamp produces clean datetime without unit suffix pollution
        let detected = TextTransformCodec.autoDetectDecodes("1798006930456")
        let tsCandidate = try XCTUnwrap(detected.first(where: { $0.kind == .timestampToDate }))
        XCTAssertTrue(tsCandidate.title.contains("毫秒级时间戳"))
        XCTAssertFalse(tsCandidate.output.contains("("))
        XCTAssertTrue(tsCandidate.output.hasSuffix(".456"))

        // 2. Arbitrary date formats -> timestamps & ISO 8601
        let inputs = [
            "2026-12-23 14:22:10",
            "2026/12/23 14:22:10",
            "2026.12.23 14:22:10",
            "20261223142210",
            "2026年12月23日 14时22分10秒",
            "2026年12月23日 14:22:10",
            "2026-12-23T06:22:10Z",
            "2026-12-23T14:22:10+08:00"
        ]
        for input in inputs {
            let conv = try XCTUnwrap(TimeConverter.convert(input, now: now, timeZone: tz), "Failed to parse \(input)")
            XCTAssertEqual(conv.options.first(where: { $0.id == "tsSec" })?.value, "1798006930", "Mismatch for \(input)")
            XCTAssertEqual(conv.options.first(where: { $0.id == "tsMs" })?.value, "1798006930000", "Mismatch for \(input)")
            XCTAssertEqual(conv.options.first(where: { $0.id == "isoUTC" })?.value, "2026-12-23T06:22:10Z", "Mismatch for \(input)")
        }

        // 3. Empty input & relative offsets
        let emptyConv = try XCTUnwrap(TimeConverter.convert("", now: now, timeZone: tz))
        XCTAssertEqual(emptyConv.sourceDescription, "当前时间")
        XCTAssertEqual(emptyConv.options.first(where: { $0.id == "tsSec" })?.value, "1798006930")

        let plus2h = try XCTUnwrap(TimeConverter.convert("now + 2h", now: now, timeZone: tz))
        XCTAssertEqual(plus2h.options.first(where: { $0.id == "local" })?.value, "2026-12-23 16:22:10")

        let yesterday = try XCTUnwrap(TimeConverter.convert("昨天", now: now, timeZone: tz))
        XCTAssertEqual(yesterday.options.first(where: { $0.id == "local" })?.value, "2026-12-22 14:22:10")

        // 4. Launcher query prefix & direct date detection
        let prefixed = try XCTUnwrap(TimeConverter.convertFromLauncherQuery("ts 2026-12-23 14:22:10", now: now, timeZone: tz))
        XCTAssertEqual(prefixed.options.first(where: { $0.id == "tsSec" })?.value, "1798006930")
        XCTAssertNotNil(TimeConverter.convertFromLauncherQuery("2026年12月23日 14:22:10", now: now, timeZone: tz))
        XCTAssertNil(TimeConverter.convertFromLauncherQuery("12345", now: now, timeZone: tz))
    }

    // MARK: - Clipboard Retention Policy Tests

    func testClipboardRetentionUnlimitedCountAndTimeBasedPruning() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let sevenDays: TimeInterval = 7 * 24 * 3600

        let oldPinned = ClipboardItem(
            kind: .text,
            text: "old-pinned",
            createdAt: now.addingTimeInterval(-90 * 24 * 3600),
            isPinned: true,
            contentHash: "pin-old"
        )
        let exactBoundary = ClipboardItem(
            kind: .text,
            text: "boundary",
            createdAt: now.addingTimeInterval(-sevenDays),
            isPinned: false,
            contentHash: "boundary"
        )
        let justExpired = ClipboardItem(
            kind: .text,
            text: "expired",
            createdAt: now.addingTimeInterval(-(sevenDays + 1)),
            isPinned: false,
            contentHash: "expired"
        )

        var items: [ClipboardItem] = [oldPinned, exactBoundary, justExpired]
        for idx in 0..<250 {
            items.append(ClipboardItem(
                kind: .text,
                text: "recent-\(idx)",
                createdAt: now.addingTimeInterval(-TimeInterval(idx * 60)),
                isPinned: false,
                contentHash: "recent-\(idx)"
            ))
        }

        // Unlimited count + 7 days retention: keeps all 250 recent + boundary + old pinned; evicts only justExpired
        let timedResult = ClipboardRetentionPolicy.prune(
            items: items,
            maxItems: AppSettingsData.clipboardMaxItemsUnlimited,
            retentionPeriod: .sevenDays,
            now: now
        )
        XCTAssertEqual(timedResult.evicted.map(\.contentHash), ["expired"])
        XCTAssertEqual(timedResult.kept.count, 252)
        XCTAssertEqual(timedResult.kept.first?.contentHash, "pin-old")
        XCTAssertTrue(timedResult.kept.contains(where: { $0.contentHash == "boundary" }))

        // Unlimited count + forever retention: evicts nothing
        let foreverResult = ClipboardRetentionPolicy.prune(
            items: items,
            maxItems: AppSettingsData.clipboardMaxItemsUnlimited,
            retentionPeriod: .forever,
            now: now
        )
        XCTAssertTrue(foreverResult.evicted.isEmpty)
        XCTAssertEqual(foreverResult.kept.count, items.count)
    }

    func testClipboardRetentionCombinedCountAndTimeLimit() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var items: [ClipboardItem] = [
            ClipboardItem(
                kind: .text,
                text: "pinned-1",
                createdAt: now.addingTimeInterval(-365 * 24 * 3600),
                isPinned: true,
                contentHash: "p1"
            ),
            ClipboardItem(
                kind: .text,
                text: "pinned-2",
                createdAt: now.addingTimeInterval(-10 * 24 * 3600),
                isPinned: true,
                contentHash: "p2"
            ),
            ClipboardItem(
                kind: .text,
                text: "expired-unpinned",
                createdAt: now.addingTimeInterval(-4 * 24 * 3600),
                isPinned: false,
                contentHash: "expired"
            )
        ]

        // Add 25 fresh unpinned items (within 3 days)
        for idx in 0..<25 {
            items.append(ClipboardItem(
                kind: .text,
                text: "fresh-\(idx)",
                createdAt: now.addingTimeInterval(-TimeInterval(idx * 60)),
                isPinned: false,
                contentHash: "fresh-\(idx)"
            ))
        }

        // Max 20 total items (2 pinned + 18 newest unpinned) AND max 3 days age
        let result = ClipboardRetentionPolicy.prune(
            items: items,
            maxItems: 20,
            retentionPeriod: .threeDays,
            now: now
        )
        XCTAssertEqual(result.kept.count, 20)
        XCTAssertEqual(result.kept.prefix(2).map(\.contentHash), ["p2", "p1"])
        XCTAssertEqual(result.evicted.count, 8) // 1 expired + 7 oldest fresh items
        XCTAssertTrue(result.evicted.contains(where: { $0.contentHash == "expired" }))
        XCTAssertTrue(result.kept.contains(where: { $0.contentHash == "fresh-0" }))
        XCTAssertTrue(result.kept.contains(where: { $0.contentHash == "fresh-17" }))
        XCTAssertFalse(result.kept.contains(where: { $0.contentHash == "fresh-18" }))
    }

    func testClipboardRetentionSettingsBackwardCompatibilityAndSync() throws {
        // Legacy local settings JSON without clipboardRetentionPeriod decodes cleanly
        var baseSettings = AppSettingsData()
        baseSettings.clipboardMaxItems = 100
        let baseData = try JSONEncoder().encode(baseSettings)
        var legacyDict = try XCTUnwrap(try JSONSerialization.jsonObject(with: baseData) as? [String: Any])
        legacyDict.removeValue(forKey: "clipboardRetentionPeriod")
        let legacyJSON = try JSONSerialization.data(withJSONObject: legacyDict)
        let decodedLegacy = try JSONDecoder().decode(AppSettingsData.self, from: legacyJSON)
        XCTAssertEqual(decodedLegacy.clipboardMaxItems, 100)
        XCTAssertEqual(decodedLegacy.resolvedClipboardMaxItems, 100)
        XCTAssertNil(decodedLegacy.clipboardRetentionPeriod)
        XCTAssertEqual(decodedLegacy.resolvedClipboardRetentionPeriod, .forever)

        // Unlimited count + time-based retention sync round-trip
        var settings = AppSettingsData()
        settings.clipboardMaxItems = AppSettingsData.clipboardMaxItemsUnlimited
        settings.clipboardRetentionPeriod = .thirtyDays
        XCTAssertNil(settings.resolvedClipboardMaxItems)
        XCTAssertEqual(settings.resolvedClipboardRetentionPeriod, .thirtyDays)

        let payload = settings.extractSyncableSettings()
        XCTAssertEqual(payload.clipboardMaxItems, 0)
        XCTAssertEqual(payload.clipboardRetentionPeriod, .thirtyDays)

        var target = AppSettingsData()
        payload.apply(to: &target)
        XCTAssertEqual(target.clipboardMaxItems, 0)
        XCTAssertNil(target.resolvedClipboardMaxItems)
        XCTAssertEqual(target.resolvedClipboardRetentionPeriod, .thirtyDays)

        // Legacy SyncableSettingsPayload JSON missing clipboardRetentionPeriod decodes cleanly
        let encoded = try JSONEncoder().encode(payload)
        var dict = try XCTUnwrap(try JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        dict.removeValue(forKey: "clipboardRetentionPeriod")
        let legacyPayloadData = try JSONSerialization.data(withJSONObject: dict)
        let decodedPayload = try JSONDecoder().decode(SyncableSettingsPayload.self, from: legacyPayloadData)
        XCTAssertNil(decodedPayload.clipboardRetentionPeriod)
        var legacyTarget = AppSettingsData()
        legacyTarget.clipboardRetentionPeriod = .sevenDays
        decodedPayload.apply(to: &legacyTarget)
        XCTAssertEqual(legacyTarget.resolvedClipboardRetentionPeriod, .forever)
    }

    // MARK: - Automation (Hammerspoon Integration) Settings Tests

    func testAutomationDefaultsAndLegacyDecoding() throws {
        let settings = AppSettingsData()
        XCTAssertEqual(settings.resolvedAppFocusRules.count, 1)
        XCTAssertEqual(settings.resolvedAppFocusRules.first?.bundleID, "com.superlogical.rex")
        XCTAssertEqual(settings.resolvedAppFocusRules.first?.hotKey.displayString, "⌃⌘T")
        XCTAssertFalse(settings.resolvedWifiSpeakerMuteEnabled)
        XCTAssertEqual(settings.resolvedWifiMuteSSIDs, [])
        XCTAssertEqual(settings.resolvedWifiUnmuteSSIDs, [])
        XCTAssertEqual(settings.resolvedWifiRestoreVolume, 50)

        // Legacy settings JSON missing new keys decodes cleanly and gets defaults
        let baseData = try JSONEncoder().encode(AppSettingsData())
        var legacyDict = try XCTUnwrap(try JSONSerialization.jsonObject(with: baseData) as? [String: Any])
        XCTAssertFalse(settings.resolvedAudioDeviceVolumeEnabled)
        XCTAssertEqual(settings.resolvedAudioDeviceVolumeKeyword, "Celeus AirPods")
        XCTAssertEqual(settings.resolvedAudioDeviceVolumeLevel, 30)
        XCTAssertNil(settings.wifiTargetDeviceUIDs)

        for key in ["appFocusRules", "wifiSpeakerMuteEnabled", "wifiMuteSSIDs", "wifiUnmuteSSIDs", "wifiRestoreVolume", "wifiTargetDeviceUIDs", "audioDeviceVolumeEnabled", "audioDeviceVolumeKeyword", "audioDeviceVolumeLevel"] {
            legacyDict.removeValue(forKey: key)
        }
        let raw = try JSONSerialization.data(withJSONObject: legacyDict)
        let decoded = try JSONDecoder().decode(AppSettingsData.self, from: raw)
        XCTAssertEqual(decoded.resolvedAppFocusRules, [AppFocusHotKeyRule.defaultRex])
        XCTAssertEqual(decoded.resolvedWifiMuteSSIDs, [])
        XCTAssertEqual(decoded.resolvedWifiRestoreVolume, 50)
        XCTAssertNil(decoded.wifiTargetDeviceUIDs)
        XCTAssertEqual(decoded.resolvedAudioDeviceVolumeLevel, 30)
        XCTAssertFalse(decoded.resolvedWifiSpeakerMuteEnabled)
        XCTAssertFalse(decoded.resolvedAudioDeviceVolumeEnabled)

        var multiTarget = decoded
        multiTarget.wifiTargetDeviceUIDs = ["BuiltInSpeakerDevice", "61A9A127-0000-0000-0423-0104B53C2278"]
        multiTarget.audioDeviceVolumeLevel = 135
        XCTAssertEqual(multiTarget.wifiTargetDeviceUIDs?.count, 2)
        XCTAssertEqual(multiTarget.resolvedAudioDeviceVolumeLevel, 100)

        // Local-only automation fields must NOT leak into cloud sync payload
        var mutable = decoded
        mutable.appFocusRules = []
        mutable.wifiSpeakerMuteEnabled = false
        let payload = mutable.extractSyncableSettings()
        var remote = AppSettingsData()
        remote.appFocusRules = [AppFocusHotKeyRule.defaultRex]
        remote.wifiSpeakerMuteEnabled = true
        payload.apply(to: &remote)
        XCTAssertEqual(remote.appFocusRules, [AppFocusHotKeyRule.defaultRex])
        XCTAssertEqual(remote.wifiSpeakerMuteEnabled, true)
    }

    func testSSIDListParsing() {
        XCTAssertEqual(AppSettingsData.parseSSIDList("Deepvision, Celeus，HomeWiFi\nGuest; 5G"), ["Deepvision", "Celeus", "HomeWiFi", "Guest", "5G"])
        XCTAssertEqual(AppSettingsData.parseSSIDList("  "), [])
        XCTAssertEqual(AppSettingsData.parseSSIDList(""), [])
    }

    func testScannedSSIDsSortedByStrongestSignalAndDeduplicated() {
        let entries = [
            (ssid: "Cafe-Guest", rssi: -70),
            (ssid: "HomeWiFi", rssi: -50),
            (ssid: "HomeWiFi", rssi: -40), // stronger duplicate
            (ssid: "Neighbor5G", rssi: -50),
            (ssid: "", rssi: -10) // hidden/empty SSID ignored
        ]
        XCTAssertEqual(
            AppSettingsData.sortedUniqueScannedSSIDs(entries),
            ["HomeWiFi", "Neighbor5G", "Cafe-Guest"]
        )
        XCTAssertTrue(AppSettingsData.sortedUniqueScannedSSIDs([]).isEmpty)
    }

    func testLauncherRankingPolicyDemotesBuiltInsBelowApps() {
        // Exact keyword "设置" (1000) for InvokeCat settings must lose to a System Settings app match (~714 + boost).
        let settingsScore = LauncherRankingPolicy.adjustedSettingsScore(rawScore: 1000, usageBoost: 200)
        let appSystemSettingsScore = 714 + 98
        XCTAssertLessThan(settingsScore, appSystemSettingsScore)

        // Built-in snippet/memo entry must lose to an app match on the same exact keyword
        let builtinScore = LauncherRankingPolicy.adjustedBuiltInScore(rawScore: 1000, usageBoost: 260)
        XCTAssertLessThan(builtinScore, 1000)

        // Exact trigger keyword for a snippet (1250) can still compete when it is a strong unique match
        let exactKeywordSnippet = LauncherRankingPolicy.adjustedSnippetScore(rawScore: 1250)
        XCTAssertGreaterThan(exactKeywordSnippet, 800)
    }
}
