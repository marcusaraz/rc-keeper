// rc-keeper-agent: the LaunchAgent's program, inside RC Keeper.app.
//
// macOS privacy rules (TCC) decide file access by the "responsible" app of a process.
// Run straight from launchd, the Python service and the tmux server it starts belong to
// Xcode's Python, which may not read ~/Documents or external disks, so Claude Code
// sessions in those folders fail with EPERM. This small signed program starts the
// service as its child and stays alive, so the service, tmux and every session belong
// to RC Keeper, and the user can allow its access once in System Settings.

import Foundation

let home = FileManager.default.homeDirectoryForCurrentUser.path
let script = home + "/Library/Application Support/rc-keeper/rc-keeper"

// Touch the protected places once, so macOS can ask the user for RC Keeper's access.
for path in [home + "/Documents", home + "/Desktop", "/Volumes"] {
    _ = try? FileManager.default.contentsOfDirectory(atPath: path)
}
if let volumes = try? FileManager.default.contentsOfDirectory(atPath: "/Volumes") {
    for v in volumes {
        _ = try? FileManager.default.contentsOfDirectory(atPath: "/Volumes/" + v)
    }
}

let child = Process()
child.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
child.arguments = [script, "run"]

// launchd stops the job with SIGTERM: pass it on and exit with the service.
signal(SIGTERM, SIG_IGN)
let term = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
term.setEventHandler { child.terminate() }
term.resume()

child.terminationHandler = { p in exit(p.terminationStatus) }
do {
    try child.run()
} catch {
    FileHandle.standardError.write("rc-keeper-agent: cannot start \(script): \(error)\n".data(using: .utf8)!)
    exit(1)
}
dispatchMain()
