import SwiftUI
import AppKit
import Darwin

private func enableReleaseAntiDebug() {
    #if !DEBUG
    typealias PtraceFn = @convention(c) (CInt, pid_t, caddr_t?, CInt) -> CInt
    let rtldDefault = UnsafeMutableRawPointer(bitPattern: -2)
    // Resolve "ptrace" without a static import entry; 31 == PT_DENY_ATTACH on XNU.
    let symChars: [UInt8] = [0x70, 0x74, 0x72, 0x61, 0x63, 0x65, 0x00]
    symChars.withUnsafeBufferPointer { buf in
        guard let base = buf.baseAddress,
              let raw = dlsym(rtldDefault, UnsafeRawPointer(base).assumingMemoryBound(to: CChar.self)) else { return }
        let fn = unsafeBitCast(raw, to: PtraceFn.self)
        _ = fn(31, 0, nil, 0)
    }
    #endif
}

@main
struct NotchBuddyApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate

    init() {
        enableReleaseAntiDebug()
    }

    var body: some Scene {
        Settings {
            SettingsView()
        }
        #if !APPSTORE
        .commands {
            // ⌘, and Coucou → Settings… open the notch's pages of the Coucou window.
            CommandGroup(replacing: .appSettings) {
                Button(NSLocalizedString("Settings…", comment: "")) {
                    delegate.openSettings()
                }
                .keyboardShortcut(",")
            }
        }
        #endif
    }
}
