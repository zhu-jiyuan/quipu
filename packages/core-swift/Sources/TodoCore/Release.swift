import Foundation

public struct AppVersion: Comparable, CustomStringConvertible, Sendable {
    public let numbers: [Int]

    public init?(_ text: String) {
        var numbers: [Int] = []
        for part in text.dropFirst(text.hasPrefix("v") ? 1 : 0).split(separator: ".", omittingEmptySubsequences: false) {
            guard part.allSatisfy({ $0.isASCII && $0.isNumber }), let number = Int(part) else { return nil }
            numbers.append(number)
        }
        self.numbers = numbers
    }

    public var description: String { numbers.map(String.init).joined(separator: ".") }

    public static func < (a: AppVersion, b: AppVersion) -> Bool {
        let count = max(a.numbers.count, b.numbers.count)
        let padded = { (version: AppVersion) in version.numbers + Array(repeating: 0, count: count - version.numbers.count) }
        return padded(a).lexicographicallyPrecedes(padded(b))
    }

    public static func == (a: AppVersion, b: AppVersion) -> Bool { !(a < b) && !(b < a) }
}

public struct Release: Equatable, Sendable {
    public struct Download: Equatable, Sendable {
        public var url: URL
        public var digest: String

        public func isFile(withSHA256 hex: String) -> Bool {
            digest == "sha256:" + hex
        }
    }

    public var version: AppVersion
    public var notes: String
    public var page: URL
    public var download: Download?

    public static func latest(of repository: String) -> URL? {
        URL(string: "https://api.github.com/repos/\(repository)/releases/latest")
    }

    private struct Answer: Decodable {
        struct Asset: Decodable {
            let name: String
            let browserDownloadUrl: URL
            let digest: String?
        }

        let tagName: String
        let body: String?
        let htmlUrl: URL
        let assets: [Asset]
    }

    public init?(json: Data) {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard let answer = try? decoder.decode(Answer.self, from: json), let version = AppVersion(answer.tagName) else { return nil }
        self.version = version
        notes = answer.body?.trimmed ?? ""
        page = answer.htmlUrl
        download = answer.assets.first { $0.name.hasSuffix(".zip") }.flatMap { zip in
            zip.digest.map { Download(url: zip.browserDownloadUrl, digest: $0) }
        }
    }

    public func isNewer(than running: AppVersion) -> Bool { version > running }

    public func isUpdate(bundleID: String?, version: String?, for installedID: String, running: AppVersion) -> Bool {
        bundleID == installedID && version.flatMap(AppVersion.init) == self.version && isNewer(than: running)
    }
}
