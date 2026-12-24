import AppKit

// Before anything reads a setting.
SettingsMigration.run()

let app = NSApplication.shared
app.setActivationPolicy(.accessory)

let buds = BudsConnection()
let statusPanel = StatusPanel(buds: buds)
let selfTest = SelfTest(buds: buds)

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        buds.start()
        let arguments = CommandLine.arguments
        if arguments.contains("--self-test") {
            setbuf(stdout, nil)
            selfTest.run(reconnect: arguments.contains("--reconnect"))
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        buds.stop()
    }
}

// Quit normally when killed: a control channel left open stays reserved and blocks the next launch.
let signalSources = [SIGTERM, SIGINT].map { number in
    signal(number, SIG_IGN)
    let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
    source.setEventHandler { NSApp.terminate(nil) }
    source.resume()
    return source
}

let delegate = AppDelegate()
app.delegate = delegate
app.run()
