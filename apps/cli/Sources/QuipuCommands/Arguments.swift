import Foundation

struct Usage: Error {
    let message: String
}

struct Failure: Error {
    let message: String
}

struct Arguments {
    private static let valued: Set<String> = [
        "list", "search", "note", "step", "to", "title", "due", "remind", "data-dir", "name", "color", "shape", "icon", "group",
    ]
    private static let switches: Set<String> = ["json", "help", "my-day", "not-my-day", "important", "not-important"]
    private static let everywhere: Set<String> = ["json", "help", "data-dir"]

    private(set) var words: [String] = []
    private var values: [String: [String]] = [:]
    private var flags: Set<String> = []

    init(_ arguments: [String]) throws {
        var rest = arguments[...]
        while let argument = rest.popFirst() {
            if argument == "--" {
                words += rest
                break
            }
            if argument == "-h" {
                flags.insert("help")
                continue
            }
            guard argument.hasPrefix("--"), argument.count > 2 else {
                words.append(argument)
                continue
            }
            let option = argument.dropFirst(2)
            let name = String(option.prefix { $0 != "=" })
            let attached = option.contains("=") ? String(option.drop { $0 != "=" }.dropFirst()) : nil
            if Self.valued.contains(name) {
                guard let value = attached ?? rest.popFirst() else { throw Usage(message: "--\(name) needs a value") }
                values[name, default: []].append(value)
            } else if Self.switches.contains(name), attached == nil {
                flags.insert(name)
            } else {
                throw Usage(message: "there is no option --\(name)")
            }
        }
    }

    func value(_ name: String) -> String? { values[name]?.last }

    func all(_ name: String) -> [String] { values[name] ?? [] }

    func has(_ name: String) -> Bool { flags.contains(name) }

    func allow(_ options: Set<String>, in command: String) throws {
        let given = Set(values.keys).union(flags).subtracting(Self.everywhere)
        if let extra = given.subtracting(options).sorted().first {
            throw Usage(message: "quipu \(command) does not take --\(extra)")
        }
    }
}
