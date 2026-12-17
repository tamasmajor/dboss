import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        MainActor.assumeIsolated { MixerModel.shared.start() }
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated { MixerModel.shared.stopAll() }
    }
}

@main
struct DBossApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        MenuBarExtra("DBoss", systemImage: "slider.vertical.3") {
            MixerView(model: MixerModel.shared)
        }
        .menuBarExtraStyle(.window)
    }
}
