import Foundation

public struct Account: Codable, Equatable, Sendable {
    public var login: String
    public var space: ID
    public var token: String

    public init(login: String, space: ID, token: String) {
        self.login = login
        self.space = space
        self.token = token
    }

    public static func file(in directory: URL) -> URL {
        directory.appendingPathComponent("account.json")
    }

    public init?(file: URL) {
        guard let data = try? Data(contentsOf: file), let account = try? JSONDecoder().decode(Account.self, from: data) else {
            return nil
        }
        self = account
    }

    public func write(to file: URL) -> Bool {
        FileManager.default.createFile(atPath: file.path, contents: try? JSONEncoder().encode(self), attributes: [.posixPermissions: 0o600])
    }
}
