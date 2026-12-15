import Foundation
import QuipuCommands
import TodoCore

let quipu = Quipu(
    home: ProcessInfo.processInfo.environment["HOME"].map { URL(fileURLWithPath: $0, isDirectory: true) }
        ?? FileManager.default.homeDirectoryForCurrentUser,
    input: { String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self) },
    open: { directory in
        try Quipu.openStore(in: directory ?? TodoStore.standardDirectory(for: Bundle.main.executableURL.flatMap(Quipu.app(containing:))))
    }
)
let outcome = quipu.run(Array(CommandLine.arguments.dropFirst()))
FileHandle.standardOutput.write(Data(outcome.output.utf8))
FileHandle.standardError.write(Data(outcome.error.utf8))
exit(outcome.status)
