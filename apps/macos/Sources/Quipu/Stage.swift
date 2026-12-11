import AppKit

struct Stage {
    let policy: NSApplication.ActivationPolicy
    let show: (NSWindow?) -> Void

    static let front = Stage(policy: .regular) { window in
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
