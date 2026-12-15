import AppKit
import CryptoKit
import Observation
import TodoCore

@Observable
final class Updater {
    enum Notice: Equatable {
        case checking
        case upToDate
        case available(Release)
        case downloading(Release, Double)
        case failed(String, Release?)
    }

    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    struct Transport {
        let fetch: (URLRequest) async throws -> (Data, URLResponse)
        let download: (URLRequest, URL, @escaping (Double) -> Void) async throws -> Void
    }

    let version: AppVersion
    private(set) var notice: Notice?
    @ObservationIgnored private let bundle: URL
    @ObservationIgnored private let bundleID: String
    @ObservationIgnored private let latest: URL
    @ObservationIgnored private let store: TodoStore
    @ObservationIgnored private let transport: Transport
    @ObservationIgnored private let relaunch: @MainActor (URL) -> Void
    @ObservationIgnored private var work: Task<Void, Never>?

    init?(installedAt bundle: URL, store: TodoStore, transport: Transport, relaunch: @escaping @MainActor (URL) -> Void) {
        let info = Self.info(of: bundle)
        guard let latest = (info["QuipuRepository"] as? String).flatMap(Release.latest),
              let bundleID = info["CFBundleIdentifier"] as? String,
              let version = (info["CFBundleShortVersionString"] as? String).flatMap(AppVersion.init)
        else { return nil }
        self.bundle = bundle
        self.bundleID = bundleID
        self.version = version
        self.latest = latest
        self.store = store
        self.transport = transport
        self.relaunch = relaunch
    }

    func checkIfDue() {
        guard notice == nil, store.settings.isUpdateCheckDue(today: store.today) else { return }
        store.settings.lastUpdateCheck = store.today
        work = Task { @MainActor in
            guard let release = try? await fetchLatest(), release.isNewer(than: version), !Task.isCancelled else { return }
            notice = .available(release)
        }
    }

    func checkNow() {
        start(.checking) { [self] in
            let release = try await fetchLatest()
            return release.isNewer(than: version) ? .available(release) : .upToDate
        } failed: { .failed($0, nil) }
    }

    func canInstall(_ release: Release) -> Bool {
        let files = FileManager.default
        return release.download != nil && bundle.pathExtension == "app" && !bundle.path.contains("/AppTranslocation/")
            && files.isWritableFile(atPath: bundle.path) && files.isWritableFile(atPath: bundle.deletingLastPathComponent().path)
    }

    func install(_ release: Release) {
        guard let download = release.download, canInstall(release) else { return }
        start(.downloading(release, 0)) { [self] in
            try await replaceBundle(with: release, from: download)
            await MainActor.run {
                // SwiftUI puts back a sheet that is ended while its notice still asks for it, and does so
                // while AppKit is quitting, which then refuses to quit.
                notice = nil
                relaunch(bundle)
            }
            return nil
        } failed: { .failed($0, release) }
    }

    func dismiss() {
        work?.cancel()
        work = nil
        notice = nil
    }

    private func start(_ first: Notice, _ job: @escaping () async throws -> Notice?, failed: @escaping (String) -> Notice) {
        work?.cancel()
        notice = first
        work = Task { @MainActor in
            do {
                let next = try await job()
                if !Task.isCancelled { notice = next }
            } catch {
                if !Task.isCancelled { notice = failed(error.localizedDescription) }
            }
        }
    }

    private func githubRequest(_ url: URL) -> URLRequest {
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.setValue("Quipu", forHTTPHeaderField: "User-Agent")
        return request
    }

    private func fetchLatest() async throws -> Release {
        var request = githubRequest(latest)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await transport.fetch(request)
        switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200: break
        case 404: throw Failure(message: L("GitHub has no release of Quipu yet."))
        case let status: throw Failure(message: L("GitHub answered with HTTP %d.", status))
        }
        guard let release = Release(json: data) else { throw Failure(message: L("The release on GitHub could not be read.")) }
        return release
    }

    private func replaceBundle(with release: Release, from download: Release.Download) async throws {
        let files = FileManager.default
        let folder = try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: bundle, create: true)
        defer { try? files.removeItem(at: folder) }
        let zip = folder.appendingPathComponent("update.zip")
        try await transport.download(githubRequest(download.url), zip) { [weak self] fraction in
            Task { @MainActor in
                if case .downloading(release, _)? = self?.notice { self?.notice = .downloading(release, fraction) }
            }
        }
        let app = try await Task.detached { [bundleID, version] in
            try Self.unpack(zip, of: release, from: download, replacing: bundleID, running: version)
        }.value
        try Task.checkCancellation()
        _ = try files.replaceItemAt(bundle, withItemAt: app, backupItemName: nil, options: .usingNewMetadataOnly)
    }

    private static func unpack(
        _ zip: URL, of release: Release, from download: Release.Download, replacing bundleID: String, running: AppVersion
    ) throws -> URL {
        let digest = SHA256.hash(data: try Data(contentsOf: zip, options: .mappedIfSafe))
        guard download.isFile(withSHA256: digest.map { String(format: "%02x", $0) }.joined()) else {
            throw Failure(message: L("The download was damaged. Nothing was changed."))
        }
        let folder = zip.deletingLastPathComponent().appendingPathComponent("unpacked")
        try run("/usr/bin/ditto", ["-x", "-k", zip.path, folder.path], or: L("The download could not be unpacked. Nothing was changed."))
        let items = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        let plist = items.count == 1 ? info(of: items[0]) : [:]
        guard let app = items.first, release.isUpdate(
            bundleID: plist["CFBundleIdentifier"] as? String, version: plist["CFBundleShortVersionString"] as? String,
            for: bundleID, running: running
        ) else { throw Failure(message: L("The download is not a newer Quipu. Nothing was changed.")) }
        try run("/usr/bin/codesign", ["--verify", "--deep", "--strict", app.path], or: L("The download’s signature is not valid. Nothing was changed."))
        return app
    }

    private static func run(_ tool: String, _ arguments: [String], or failure: String) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw Failure(message: failure) }
    }

    private static func info(of bundle: URL) -> [String: Any] {
        NSDictionary(contentsOf: bundle.appendingPathComponent("Contents/Info.plist")) as? [String: Any] ?? [:]
    }

    private static let replacedProcess = "QUIPU_REPLACED_PROCESS"

    @MainActor static func relaunchApp(_ bundle: URL) {
        let open = Process()
        open.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        open.arguments = ["-n", bundle.path, "--args"] + CommandLine.arguments.dropFirst()
        open.environment = ProcessInfo.processInfo.environment.merging([replacedProcess: "\(getpid())"]) { $1 }
        try? open.run()
        // AppKit does not quit while a sheet is up, and the update's own still is.
        for window in NSApp.windows {
            if let sheet = window.attachedSheet { window.endSheet(sheet) }
        }
        NSApp.terminate(nil)
    }

    // The copy that installed this one is still quitting when this one opens, and holds the quick-add
    // hot key until it has quit.
    static func waitForTheReplacedProcess() {
        guard let pid = ProcessInfo.processInfo.environment[replacedProcess].flatMap(pid_t.init) else { return }
        let deadline = Date().addingTimeInterval(10)
        while kill(pid, 0) == 0, Date() < deadline { usleep(50_000) }
    }
}

extension Updater.Transport {
    private static let session = URLSession(configuration: .ephemeral)

    static let github = Updater.Transport(
        fetch: { try await session.data(for: $0) },
        download: { request, file, progress in try await FileDownload(to: file, progress: progress).run(request) }
    )
}

// URLSession's async download does not report progress, so this one runs on a delegate.
private final class FileDownload: NSObject, URLSessionDownloadDelegate {
    private let file: URL
    private let progress: (Double) -> Void
    private var continuation: CheckedContinuation<Void, Error>?

    init(to file: URL, progress: @escaping (Double) -> Void) {
        self.file = file
        self.progress = progress
    }

    func run(_ request: URLRequest) async throws {
        let session = URLSession(configuration: .ephemeral, delegate: self, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let task = session.downloadTask(with: request)
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                self.continuation = continuation
                task.resume()
            }
        } onCancel: {
            task.cancel()
        }
    }

    func urlSession(
        _ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData _: Int64,
        totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64
    ) {
        if totalBytesExpectedToWrite > 0 { progress(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)) }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        do {
            let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
            guard status == 200 else { throw Updater.Failure(message: L("GitHub answered with HTTP %d.", status)) }
            try FileManager.default.moveItem(at: location, to: file)
            continuation?.resume()
        } catch {
            continuation?.resume(throwing: error)
        }
        continuation = nil
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error { continuation?.resume(throwing: error) }
        continuation = nil
    }
}
