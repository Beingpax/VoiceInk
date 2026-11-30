// voiceink-state: read-only probe and polite quit for the auto-updater.
//
//   voiceink-state state   prints key=value lines:
//                          running=0|1 pid=N input=0|1 output=0|1
//                          frontmost=0|1 idle=<seconds> cpu=<percent>
//   voiceink-state quit    asks VoiceInk to quit (NSRunningApplication.terminate,
//                          no Apple Events permission needed); exit 0 when it is gone
//
// `input=1` means CoreAudio reports that the VoiceInk process itself is
// running audio input (kAudioProcessPropertyIsRunningInput, macOS 14.2+).
// Dictation and Meeting mode both capture the microphone through CoreAudio,
// so this is the "recording now" signal.

import AppKit
import CoreAudio
import Foundation
import IOKit

let bundleID = "com.prakashjoshipax.VoiceInk"

func runningApp() -> NSRunningApplication? {
    NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
        .first { !$0.isTerminated }
}

func audioObjectIDs(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> [AudioObjectID] {
    var address = AudioObjectPropertyAddress(
        mSelector: selector,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(object, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
    var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
    guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &ids) == noErr else { return [] }
    return ids
}

func audioUInt32(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> UInt32? {
    var address = AudioObjectPropertyAddress(
        mSelector: selector,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain)
    var value: UInt32 = 0
    var size = UInt32(MemoryLayout<UInt32>.size)
    guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr else { return nil }
    return value
}

/// (input, output) for the CoreAudio process object of `pid`; nil if CoreAudio
/// cannot answer (the caller must then treat the app as busy).
func audioActivity(pid: pid_t) -> (Bool, Bool)? {
    var address = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyProcessObjectList,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr else {
        return nil
    }
    var input = false, output = false
    for process in audioObjectIDs(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyProcessObjectList) {
        var p: pid_t = 0
        var psize = UInt32(MemoryLayout<pid_t>.size)
        var paddr = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyPID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(process, &paddr, 0, nil, &psize, &p) == noErr, p == pid else { continue }
        guard let i = audioUInt32(process, kAudioProcessPropertyIsRunningInput),
              let o = audioUInt32(process, kAudioProcessPropertyIsRunningOutput) else { return nil }
        input = input || i != 0
        output = output || o != 0
    }
    return (input, output)
}

func hidIdleSeconds() -> Int {
    let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOHIDSystem"))
    guard service != 0 else { return 0 }
    defer { IOObjectRelease(service) }
    guard let value = IORegistryEntryCreateCFProperty(service, "HIDIdleTime" as CFString, kCFAllocatorDefault, 0)?
        .takeRetainedValue() as? NSNumber else { return 0 }
    return Int(value.uint64Value / 1_000_000_000)
}

func cpuPercent(pid: pid_t) -> Double {
    let ps = Process()
    ps.executableURL = URL(fileURLWithPath: "/bin/ps")
    ps.arguments = ["-o", "%cpu=", "-p", String(pid)]
    let pipe = Pipe()
    ps.standardOutput = pipe
    do { try ps.run() } catch { return 0 }
    ps.waitUntilExit()
    let text = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    return Double(text.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
}

func printState() -> Int32 {
    let idle = hidIdleSeconds()
    guard let app = runningApp() else {
        print("running=0 pid=0 input=0 output=0 frontmost=0 idle=\(idle) cpu=0")
        return 0
    }
    let pid = app.processIdentifier
    let frontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
    let cpu = cpuPercent(pid: pid)
    guard let (input, output) = audioActivity(pid: pid) else {
        print("running=1 pid=\(pid) input=unknown output=unknown frontmost=\(frontmost ? 1 : 0) idle=\(idle) cpu=\(cpu)")
        return 0
    }
    print("running=1 pid=\(pid) input=\(input ? 1 : 0) output=\(output ? 1 : 0) frontmost=\(frontmost ? 1 : 0) idle=\(idle) cpu=\(cpu)")
    return 0
}

func quit(timeout: TimeInterval) -> Int32 {
    guard let app = runningApp() else { return 0 }
    _ = app.terminate()
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
        if app.isTerminated || runningApp() == nil { return 0 }
        RunLoop.current.run(until: Date().addingTimeInterval(0.25))
    }
    FileHandle.standardError.write(Data("VoiceInk did not quit within \(Int(timeout)) s\n".utf8))
    return 1
}

switch CommandLine.arguments.dropFirst().first {
case "state": exit(printState())
case "quit": exit(quit(timeout: 20))
default:
    FileHandle.standardError.write(Data("usage: voiceink-state state|quit\n".utf8))
    exit(2)
}
