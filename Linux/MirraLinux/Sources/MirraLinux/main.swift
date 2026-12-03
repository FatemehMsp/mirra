import CGtkBridge

// GTK requires its callbacks on the main thread; Swift concurrency drives the device work
// on background tasks. The C bridge owns the GTK main loop.
let delegate = AppDelegate()
let retained = Unmanaged.passRetained(delegate)

mb_app_run(CommandLine.argc, CommandLine.unsafeArgv, { userData in
    guard let userData else { return }
    Unmanaged<AppDelegate>.fromOpaque(userData).takeUnretainedValue().activate()
}, retained.toOpaque())
