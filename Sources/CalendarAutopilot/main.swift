import AppKit

// Before anything writes preferences: tells a first launch from an existing user (Tutorial.swift).
TutorialGate.noteLaunch()

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
