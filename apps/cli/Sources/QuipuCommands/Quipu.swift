import Foundation
import TodoCore

public struct Quipu {
    public struct Outcome: Equatable {
        public var output = ""
        public var error = ""
        public var status: Int32 = 0
    }

    private static let commands: Set<String> = ["lists", "groups", "tasks", "show", "add", "done", "reopen", "edit", "move", "delete"]

    private let home: URL
    private let input: () -> String
    private let open: (_ directory: URL?) throws -> TodoStore

    public init(home: URL, input: @escaping () -> String, open: @escaping (_ directory: URL?) throws -> TodoStore) {
        self.home = home
        self.input = input
        self.open = open
    }

    // The command sits in Quipu.app/Contents/Helpers and is mostly run through a link in ~/.local/bin, and
    // Bundle.main is not the app for a program outside Contents/MacOS.
    public static func app(containing program: URL) -> Bundle? {
        Bundle(url: program.resolvingSymlinksInPath().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent())
    }

    public static func openStore(in directory: URL) throws -> TodoStore {
        let store = try TodoStore(directory: directory)
        if let account = Account(file: Account.file(in: directory)) { store.link(inbox: account.space) }
        return store
    }

    public func run(_ arguments: [String]) -> Outcome {
        do {
            let parsed = try Arguments(arguments)
            guard let command = parsed.words.first, command != "help", !parsed.has("help") else {
                return Outcome(output: Self.usage)
            }
            let words = Array(parsed.words.dropFirst())
            if command == "skill" { return Outcome(output: try skill(words, parsed)) }
            guard Self.commands.contains(command) else { throw Usage(message: "there is no command \(command)") }
            let directory = parsed.value("data-dir").map { URL(fileURLWithPath: NSString(string: $0).expandingTildeInPath, isDirectory: true) }
            let session = Session(store: try open(directory), arguments: parsed, input: input)
            return Outcome(output: try session.run(command, words))
        } catch let usage as Usage {
            return Outcome(error: "quipu: \(usage.message)\nquipu help shows every command.\n", status: 2)
        } catch let failure as Failure {
            return Outcome(error: "quipu: \(failure.message)\n", status: 1)
        } catch {
            return Outcome(error: "quipu: \(error)\n", status: 1)
        }
    }

    private func skill(_ words: [String], _ arguments: Arguments) throws -> String {
        try arguments.allow([], in: "skill")
        switch words {
        case []:
            return Skill.text
        case ["install"]:
            let folder = home.appendingPathComponent(".claude/skills/quipu", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let file = folder.appendingPathComponent("SKILL.md")
            try Data(Skill.text.utf8).write(to: file, options: .atomic)
            return "Installed the Quipu skill for Claude Code in \(file.path)\n"
        default:
            throw Usage(message: "quipu skill takes nothing, or install")
        }
    }

    static let usage = """
        quipu: your Quipu to-do list from the command line

        Look
          quipu tasks [my-day|important|planned|all|completed]
                                     open tasks in a view, all of them by default; completed: the done ones
          quipu tasks --list LIST    the open tasks of one list
          quipu tasks --search TEXT  tasks whose title, steps, note or tags contain TEXT, done ones too
          quipu show TASK...         tasks with their steps and notes
          quipu lists                lists, with how many tasks are open in each
          quipu groups               groups, with their lists

        Change
          quipu add TEXT [--list LIST] [--my-day] [--important] [--due WHEN] [--remind WHEN]
                         [--note TEXT] [--step TEXT]...
          quipu add - [the same options]
                                     one task for each line of standard input
          quipu done TASK...         complete; a repeating task gets its next one
          quipu reopen TASK...
          quipu edit TASK... [--title TEXT] [--note TEXT] [--due WHEN|none] [--remind WHEN|none]
                             [--important|--not-important] [--my-day|--not-my-day]
          quipu move TASK... --to LIST
          quipu delete TASK...
          quipu lists add NAME [--group GROUP]
          quipu lists add - [--group GROUP]
                                     one list for each line of standard input
          quipu lists edit LIST... [--name TEXT] [--color COLOR] [--shape SHAPE]
          quipu lists move LIST... --to GROUP|none
                                     into a group, or out of their groups
          quipu lists group LIST... --name NAME
                                     a new group of these lists, where the first one was
          quipu lists put-away LIST...
                                     into Memories, the app's archive
          quipu lists delete LIST... with their tasks
          quipu groups edit GROUP... [--name TEXT] [--color COLOR] [--icon ICON]
          quipu groups ungroup GROUP...
                                     their lists stay where the group was

        Claude Code
          quipu skill                the skill that teaches Claude Code to use quipu
          quipu skill install        install it in ~/.claude/skills/quipu

        TASK is a task's id, or at least 4 characters from its start. In place of the ids, - reads them
        from standard input, the first word of each line, so one command's output can feed the next.
        A batch is checked first: if one id names no task, nothing changes.
        LIST is a list's name or id; inbox is the list a task goes to when none is named. GROUP is a
        group's name or id. Several LISTs or GROUPs, or - for their ids from standard input, change
        together and are checked first, as tasks are; the inbox is built in and cannot be changed.
        --name renames one at a time. COLOR is butter, pink, blue, sage or coral; SHAPE is circle,
        square, heart, star or cloud; ICON is folder, briefcase, house, book, graduationCap, heart,
        star, paperPlane, dumbbell, palette, music, cart, code, leaf, camera, gift, flag or sparkles.
        WHEN is a day, or a day and time, as the app's add field reads them: tomorrow, next friday,
        12/25, friday 3pm, 周五下午3点, 2026-12-25 or 2026-12-25 15:00. The TEXT of add is read the same
        way for its dates, times, repeats (every monday) and #tags.

        Every command takes --json, for output a program can read, and --data-dir PATH, for data other
        than the app's. A change shows in the open app within a second, and reaches your other Macs
        through the app's sync.

        """
}
