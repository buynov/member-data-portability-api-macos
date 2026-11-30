import AppKit
import MemberDataApp

@main
enum MemberDataMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = MainActor.assumeIsolated { AppDelegate.shared }
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        app.run()
    }
}
