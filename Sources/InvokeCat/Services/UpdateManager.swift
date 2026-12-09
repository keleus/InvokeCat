import AppKit
import Foundation
import InvokeCatCore

@MainActor
final class UpdateManager: ObservableObject {
    static let shared = UpdateManager()

    private static let postUpdateMarkerKey = "InvokeCatJustUpdatedToVersion"

    enum State: Equatable {
        case idle
        case checking
        case upToDate(currentVersion: String, checkedAt: Date)
        case available(release: GitHubReleaseInfo, asset: GitHubReleaseAsset?)
        case downloading(release: GitHubReleaseInfo, progress: Double)
        case installing(release: GitHubReleaseInfo, message: String)
        case failed(message: String)
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var lastCheckedAt: Date?

    private var periodicTimer: Timer?
    private var initialCheckTask: Task<Void, Never>?
    private var activeDownloadDelegate: DownloadSessionDelegate?
    private var activeDownloadSession: URLSession?
    private var isChecking = false

    let currentVersion: String

    private init() {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
        self.currentVersion = (short?.isEmpty == false) ? short! : "1.0.0"
    }

    var displayCurrentVersion: String {
        currentVersion.hasPrefix("v") ? currentVersion : "v\(currentVersion)"
    }

    var availableRelease: GitHubReleaseInfo? {
        switch state {
        case let .available(release, _),
             let .downloading(release, _),
             let .installing(release, _):
            return release
        default:
            return nil
        }
    }

    var hasAvailableUpdate: Bool {
        if case .available = state { return true }
        return false
    }

    var isBusy: Bool {
        switch state {
        case .checking, .downloading, .installing:
            return true
        default:
            return false
        }
    }

    func start() {
        schedulePeriodicCheck()
        if AppSettingsStore.shared.data.resolvedAutoCheckUpdates {
            initialCheckTask?.cancel()
            initialCheckTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 8_000_000_000)
                guard !Task.isCancelled else { return }
                await self?.checkForUpdates(userInitiated: false)
            }
        }
    }

    func stop() {
        initialCheckTask?.cancel()
        initialCheckTask = nil
        periodicTimer?.invalidate()
        periodicTimer = nil
        cancelDownload()
    }

    private func schedulePeriodicCheck() {
        periodicTimer?.invalidate()
        periodicTimer = Timer.scheduledTimer(withTimeInterval: 12 * 3600, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard AppSettingsStore.shared.data.resolvedAutoCheckUpdates else { return }
                await self?.checkForUpdates(userInitiated: false)
            }
        }
    }

    /// Call once shortly after launch; if the app just finished an in-app update and Accessibility
    /// became stale (typical for ad-hoc signed builds whose CDHash changes across versions),
    /// guide the user to reset & re-enable Accessibility in one click.
    func handlePostUpdateAccessibilityIfNeeded() {
        guard let updatedTo = UserDefaults.standard.string(forKey: Self.postUpdateMarkerKey) else {
            return
        }
        UserDefaults.standard.removeObject(forKey: Self.postUpdateMarkerKey)

        guard !AccessibilityHelper.isTrusted else {
            return
        }

        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = "已更新至 InvokeCat \(updatedTo)"
        alert.informativeText = """
        应用已完成更新且无需再次执行命令行解除隔离。

        由于公开发布版本使用免费 ad-hoc 签名，版本更新后 macOS 需要重新确认一次「辅助功能」权限（划词、自动粘贴与清洁模式依赖该权限）。点击下方按钮可一键清理旧记录并打开系统设置重新勾选。
        """
        alert.addButton(withTitle: "重置并打开辅助功能设置")
        alert.addButton(withTitle: "稍后处理")

        NSApp.activate(ignoringOtherApps: true)
        let response = alert.runModal()
        if response == .alertFirstButtonReturn {
            AccessibilityHelper.resetAccessibilityPermission()
            AccessibilityHelper.requestPermissionPrompt()
            AccessibilityHelper.openAccessibilitySettings()
        }
    }

    func checkForUpdates(userInitiated: Bool) async {
        guard !isChecking else { return }
        if case .downloading = state { return }
        if case .installing = state { return }

        isChecking = true
        defer { isChecking = false }

        if userInitiated {
            state = .checking
        }

        do {
            let release = try await fetchLatestRelease()
            let now = Date()
            lastCheckedAt = now

            if let release {
                let evaluation = GitHubReleaseUpdaterCore.evaluate(
                    currentVersion: currentVersion,
                    latestRelease: release
                )
                switch evaluation {
                case .upToDate:
                    if userInitiated || !hasAvailableUpdate {
                        state = .upToDate(currentVersion: displayCurrentVersion, checkedAt: now)
                    }
                case let .updateAvailable(remoteRelease, asset):
                    state = .available(release: remoteRelease, asset: asset)
                }
            } else {
                if userInitiated {
                    state = .upToDate(currentVersion: displayCurrentVersion, checkedAt: now)
                }
            }
        } catch {
            NSLog("[InvokeCat] Update check failed: \(error.localizedDescription)")
            if userInitiated {
                state = .failed(message: error.localizedDescription)
            }
        }
    }

    func openReleasesPage(release: GitHubReleaseInfo? = nil) {
        let url = release?.htmlURL ?? GitHubReleaseUpdaterCore.releasesWebURL()
        NSWorkspace.shared.open(url)
    }

    func cancelDownload() {
        activeDownloadSession?.invalidateAndCancel()
        activeDownloadSession = nil
        activeDownloadDelegate = nil
        if case let .downloading(release, _) = state {
            state = .available(release: release, asset: release.preferredInstallAsset())
        }
    }

    func downloadAndInstall(release: GitHubReleaseInfo, asset: GitHubReleaseAsset?) {
        guard let asset else {
            openReleasesPage(release: release)
            return
        }
        guard !isBusy else { return }

        state = .downloading(release: release, progress: 0)

        Task { [weak self] in
            guard let self else { return }
            do {
                let workDir = FileManager.default.temporaryDirectory
                    .appendingPathComponent("InvokeCatUpdate-\(UUID().uuidString)", isDirectory: true)
                try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)

                let archiveURL = workDir.appendingPathComponent(asset.name)
                try await self.downloadFile(from: asset.browserDownloadURL, to: archiveURL) { [weak self] progress in
                    Task { @MainActor in
                        guard let self else { return }
                        if case .downloading = self.state {
                            self.state = .downloading(release: release, progress: progress)
                        }
                    }
                }

                // Optional SHA-256 verification if checksum asset exists in the Release
                if let checksumAsset = release.checksumAsset(for: asset) {
                    self.state = .installing(release: release, message: "正在校验安装包完整性 (SHA-256)…")
                    try await self.verifyChecksum(
                        archiveURL: archiveURL,
                        assetName: asset.name,
                        checksumAsset: checksumAsset
                    )
                }

                self.state = .installing(release: release, message: "正在解压新版本…")
                let stagingApp = try await Task.detached(priority: .userInitiated) {
                    try Self.extractAndPrepareAppBundle(archiveURL: archiveURL, asset: asset, workDir: workDir)
                }.value

                let targetApp = try Self.resolveInstallTargetURL()

                self.state = .installing(release: release, message: "正在替换应用并重启…")
                try Self.launchReplacementScriptAndQuit(
                    stagingApp: stagingApp,
                    targetApp: targetApp,
                    workDir: workDir,
                    newDisplayVersion: release.displayVersion
                )
            } catch is CancellationError {
                self.state = .available(release: release, asset: asset)
            } catch {
                NSLog("[InvokeCat] Update install failed: \(error.localizedDescription)")
                self.state = .failed(message: error.localizedDescription)
            }
        }
    }

    // MARK: - GitHub API

    private func fetchLatestRelease() async throws -> GitHubReleaseInfo? {
        let latestURL = GitHubReleaseUpdaterCore.latestReleaseAPIURL()
        var request = URLRequest(url: latestURL)
        request.timeoutInterval = 15
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("InvokeCat/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw UpdateError.network("无法连接 GitHub Releases 服务")
        }

        if http.statusCode == 200 {
            return try JSONDecoder().decode(GitHubReleaseInfo.self, from: data)
        }

        if http.statusCode == 404 {
            // Fallback: repository may only have prereleases or no /latest release yet
            var listReq = URLRequest(url: GitHubReleaseUpdaterCore.releasesListAPIURL())
            listReq.timeoutInterval = 15
            listReq.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            listReq.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
            listReq.setValue("InvokeCat/\(currentVersion)", forHTTPHeaderField: "User-Agent")

            let (listData, listResp) = try await URLSession.shared.data(for: listReq)
            if let listHTTP = listResp as? HTTPURLResponse, listHTTP.statusCode == 200 {
                let releases = try JSONDecoder().decode([GitHubReleaseInfo].self, from: listData)
                return GitHubReleaseUpdaterCore.selectLatestStableRelease(from: releases)
            }
            return nil
        }

        if http.statusCode == 403 {
            throw UpdateError.network("GitHub API 访问频率受限，请稍后再试或前往 Releases 页面查看")
        }

        throw UpdateError.network("检查更新失败（HTTP \(http.statusCode)）")
    }

    private func downloadFile(
        from url: URL,
        to destinationURL: URL,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let delegate = DownloadSessionDelegate(
                destinationURL: destinationURL,
                onProgress: onProgress,
                onCompletion: { [weak self] result in
                    Task { @MainActor in
                        self?.activeDownloadSession?.finishTasksAndInvalidate()
                        self?.activeDownloadSession = nil
                        self?.activeDownloadDelegate = nil
                    }
                    switch result {
                    case .success:
                        continuation.resume()
                    case let .failure(error):
                        continuation.resume(throwing: error)
                    }
                }
            )
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 30
            config.timeoutIntervalForResource = 600
            let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
            self.activeDownloadDelegate = delegate
            self.activeDownloadSession = session

            var request = URLRequest(url: url)
            request.setValue("InvokeCat/\(currentVersion)", forHTTPHeaderField: "User-Agent")
            let task = session.downloadTask(with: request)
            task.resume()
        }
    }

    private func verifyChecksum(
        archiveURL: URL,
        assetName: String,
        checksumAsset: GitHubReleaseAsset
    ) async throws {
        var request = URLRequest(url: checksumAsset.browserDownloadURL)
        request.timeoutInterval = 15
        request.setValue("InvokeCat/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let text = String(data: data, encoding: .utf8),
              let expected = GitHubReleaseUpdaterCore.parseSHA256(from: text, matchingFileName: assetName) else {
            return
        }

        let actual = try await Task.detached(priority: .userInitiated) {
            try GitHubReleaseUpdaterCore.sha256Hex(of: archiveURL)
        }.value

        guard actual.caseInsensitiveCompare(expected) == .orderedSame else {
            throw UpdateError.install("安装包 SHA-256 校验不匹配，已中止更新")
        }
    }

    // MARK: - Extraction & Replacement

    private nonisolated static func extractAndPrepareAppBundle(
        archiveURL: URL,
        asset: GitHubReleaseAsset,
        workDir: URL
    ) throws -> URL {
        let fm = FileManager.default
        let stagingDir = workDir.appendingPathComponent("staging", isDirectory: true)
        try fm.createDirectory(at: stagingDir, withIntermediateDirectories: true)
        let stagingApp = stagingDir.appendingPathComponent("InvokeCat.app", isDirectory: true)

        if asset.isDMG {
            let mountDir = workDir.appendingPathComponent("mount", isDirectory: true)
            try fm.createDirectory(at: mountDir, withIntermediateDirectories: true)

            let attachResult = runProcess(
                "/usr/bin/hdiutil",
                arguments: ["attach", "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", mountDir.path, archiveURL.path]
            )
            guard attachResult.exitCode == 0 else {
                throw UpdateError.install("无法挂载 DMG 镜像：\(attachResult.stderr.trimmingCharacters(in: .whitespacesAndNewlines))")
            }

            defer {
                _ = runProcess("/usr/bin/hdiutil", arguments: ["detach", mountDir.path, "-force"])
            }

            guard let sourceApp = findAppBundle(in: mountDir) else {
                throw UpdateError.install("DMG 镜像中未找到 InvokeCat.app")
            }
            let copyRes = runProcess("/usr/bin/ditto", arguments: [sourceApp.path, stagingApp.path])
            guard copyRes.exitCode == 0 else {
                throw UpdateError.install("复制新版应用失败：\(copyRes.stderr)")
            }
        } else if asset.isZIP {
            let extractDir = workDir.appendingPathComponent("extract", isDirectory: true)
            try fm.createDirectory(at: extractDir, withIntermediateDirectories: true)
            let unzipRes = runProcess("/usr/bin/ditto", arguments: ["-x", "-k", archiveURL.path, extractDir.path])
            guard unzipRes.exitCode == 0 else {
                throw UpdateError.install("解压 ZIP 更新包失败：\(unzipRes.stderr)")
            }
            guard let sourceApp = findAppBundle(in: extractDir) else {
                throw UpdateError.install("更新包中未找到 InvokeCat.app")
            }
            let copyRes = runProcess("/usr/bin/ditto", arguments: [sourceApp.path, stagingApp.path])
            guard copyRes.exitCode == 0 else {
                throw UpdateError.install("准备新版应用失败：\(copyRes.stderr)")
            }
        } else {
            throw UpdateError.install("不支持的安装包格式：\(asset.name)")
        }

        // Validate bundle structure & identifier
        let executablePath = stagingApp.appendingPathComponent("Contents/MacOS/InvokeCat").path
        guard fm.isExecutableFile(atPath: executablePath) else {
            throw UpdateError.install("新版安装包缺少可执行文件")
        }
        if let bundleID = Bundle(url: stagingApp)?.bundleIdentifier, bundleID != "com.invokecat.app" {
            throw UpdateError.install("安装包 Bundle ID 不匹配（\(bundleID)）")
        }

        // Defensively clear quarantine attribute so Gatekeeper never blocks relaunch
        _ = runProcess("/usr/bin/xattr", arguments: ["-dr", "com.apple.quarantine", stagingApp.path])

        // If the user has set up a local persistent signing cert via setup-signing.sh,
        // re-sign the staged bundle with it so macOS Accessibility permissions persist across updates.
        let certCheck = runProcess("/usr/bin/security", arguments: ["find-identity", "-v", "-p", "codesigning"])
        if certCheck.exitCode == 0 && certCheck.stdout.contains("\"InvokeCat Local Signing\"") {
            _ = runProcess("/usr/bin/codesign", arguments: ["--force", "--deep", "--sign", "InvokeCat Local Signing", stagingApp.path])
        }

        return stagingApp
    }

    private nonisolated static func findAppBundle(in directory: URL) -> URL? {
        let direct = directory.appendingPathComponent("InvokeCat.app", isDirectory: true)
        if FileManager.default.fileExists(atPath: direct.path) {
            return direct
        }
        guard let children = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else {
            return nil
        }
        return children.first { $0.pathExtension.lowercased() == "app" }
    }

    private static func resolveInstallTargetURL() throws -> URL {
        let fm = FileManager.default
        let currentBundle = Bundle.main.bundleURL
        if currentBundle.pathExtension.lowercased() == "app" {
            let parentDir = currentBundle.deletingLastPathComponent()
            if fm.isWritableFile(atPath: parentDir.path) {
                return currentBundle
            }
        }
        let applicationsURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        if fm.isWritableFile(atPath: applicationsURL.path) {
            return applicationsURL.appendingPathComponent("InvokeCat.app", isDirectory: true)
        }
        throw UpdateError.install("当前账户对 /Applications 目录没有写权限，请从 GitHub Releases 手动下载 DMG 安装")
    }

    private static func launchReplacementScriptAndQuit(
        stagingApp: URL,
        targetApp: URL,
        workDir: URL,
        newDisplayVersion: String
    ) throws {
        let scriptURL = workDir.appendingPathComponent("apply-update.sh")
        let script = """
        #!/bin/sh
        set -eu
        OLD_PID="$1"
        STAGING_APP="$2"
        TARGET_APP="$3"
        WORK_DIR="$4"
        BACKUP_APP="$WORK_DIR/InvokeCat.backup.app"

        # Wait for the running InvokeCat process to exit (up to 20s)
        i=0
        while kill -0 "$OLD_PID" 2>/dev/null; do
          i=$((i + 1))
          if [ "$i" -ge 100 ]; then
            break
          fi
          sleep 0.2
        done

        if [ -e "$TARGET_APP" ]; then
          /bin/mv "$TARGET_APP" "$BACKUP_APP"
        fi

        if ! /bin/mv "$STAGING_APP" "$TARGET_APP" 2>/dev/null; then
          if ! /usr/bin/ditto "$STAGING_APP" "$TARGET_APP"; then
            if [ -e "$BACKUP_APP" ]; then
              /bin/mv "$BACKUP_APP" "$TARGET_APP" || true
            fi
            exit 1
          fi
        fi

        /usr/bin/xattr -dr com.apple.quarantine "$TARGET_APP" 2>/dev/null || true
        /usr/bin/open -n "$TARGET_APP"
        /bin/rm -rf "$WORK_DIR" 2>/dev/null || true
        """

        try script.write(to: scriptURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: scriptURL.path)

        UserDefaults.standard.set(newDisplayVersion, forKey: Self.postUpdateMarkerKey)
        UserDefaults.standard.synchronize()

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [
            scriptURL.path,
            String(ProcessInfo.processInfo.processIdentifier),
            stagingApp.path,
            targetApp.path,
            workDir.path
        ]
        process.standardInput = nil
        process.standardOutput = nil
        process.standardError = nil
        try process.run()

        NSApp.terminate(nil)
    }

    private nonisolated static func runProcess(_ executablePath: String, arguments: [String]) -> (exitCode: Int32, stdout: String, stderr: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executablePath)
        process.arguments = arguments

        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe

        do {
            try process.run()
            let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
            let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return (
                process.terminationStatus,
                String(data: outData, encoding: .utf8) ?? "",
                String(data: errData, encoding: .utf8) ?? ""
            )
        } catch {
            return (-1, "", error.localizedDescription)
        }
    }

    enum UpdateError: LocalizedError {
        case network(String)
        case install(String)

        var errorDescription: String? {
            switch self {
            case let .network(msg), let .install(msg):
                return msg
            }
        }
    }
}

private final class DownloadSessionDelegate: NSObject, URLSessionDownloadDelegate {
    private let destinationURL: URL
    private let onProgress: @Sendable (Double) -> Void
    private let onCompletion: @Sendable (Result<Void, Error>) -> Void
    private var completed = false
    private let lock = NSLock()

    init(
        destinationURL: URL,
        onProgress: @escaping @Sendable (Double) -> Void,
        onCompletion: @escaping @Sendable (Result<Void, Error>) -> Void
    ) {
        self.destinationURL = destinationURL
        self.onProgress = onProgress
        self.onCompletion = onCompletion
    }

    private func finish(_ result: Result<Void, Error>) {
        lock.lock()
        guard !completed else {
            lock.unlock()
            return
        }
        completed = true
        lock.unlock()
        onCompletion(result)
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard totalBytesExpectedToWrite > 0 else { return }
        let ratio = min(1.0, max(0.0, Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)))
        onProgress(ratio)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        if let http = downloadTask.response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            finish(.failure(UpdateManager.UpdateError.network("下载安装包失败（HTTP \(http.statusCode)）")))
            return
        }
        do {
            let fm = FileManager.default
            if fm.fileExists(atPath: destinationURL.path) {
                try fm.removeItem(at: destinationURL)
            }
            try fm.moveItem(at: location, to: destinationURL)
            onProgress(1.0)
            finish(.success(()))
        } catch {
            finish(.failure(error))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error else { return }
        if (error as NSError).code == NSURLErrorCancelled {
            finish(.failure(CancellationError()))
        } else {
            finish(.failure(error))
        }
    }
}
