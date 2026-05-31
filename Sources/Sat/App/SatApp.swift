import AppKit
import SwiftUI

@main
@MainActor
struct SatApp {
    static func main() {
        let app = NSApplication.shared

        let env = AppEnvironment()
        let container: ServiceContainer
        do {
            container = try ServiceContainer(environment: env)
        } catch {
            // Last-ditch: surface the failure visibly because we can't
            // continue without persistence or paths.
            let alert = NSAlert()
            alert.messageText = "Sat could not start"
            alert.informativeText = "\(error)"
            alert.alertStyle = .critical
            alert.runModal()
            exit(1)
        }

        let delegate = SatAppDelegate(container: container)
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}
