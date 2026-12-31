import CoreAudio
import XCTest
@testable import VoiceInk

final class ActiveRecordingDeviceNameTests: XCTestCase {
    func testPrefersActiveRecordingDeviceOverFallbackWithoutEvaluatingFallback() {
        let devices: [(id: AudioDeviceID, uid: String, name: String)] = [
            (id: 10, uid: "built-in", name: "MacBook Pro Microphone"),
            (id: 20, uid: "usb-mic", name: "USB Studio Mic"),
        ]
        var evaluatedFallback = false

        let name = AudioDeviceManager.resolveActiveRecordingDeviceName(
            activeDeviceID: 20,
            fallbackDeviceID: {
                evaluatedFallback = true
                return 10
            }(),
            availableDevices: devices,
            nameLookup: { _ in nil }
        )

        XCTAssertEqual(name, "USB Studio Mic")
        XCTAssertFalse(evaluatedFallback)
    }

    func testFallsBackToResolvedDeviceWhenIdle() {
        let devices: [(id: AudioDeviceID, uid: String, name: String)] = [
            (id: 10, uid: "built-in", name: "MacBook Pro Microphone")
        ]

        let name = AudioDeviceManager.resolveActiveRecordingDeviceName(
            activeDeviceID: nil,
            fallbackDeviceID: 10,
            availableDevices: devices,
            nameLookup: { _ in nil }
        )

        XCTAssertEqual(name, "MacBook Pro Microphone")
    }

    func testFallsBackToCoreAudioNameLookupWhenNotInCachedList() {
        let name = AudioDeviceManager.resolveActiveRecordingDeviceName(
            activeDeviceID: 42,
            fallbackDeviceID: nil,
            availableDevices: [],
            nameLookup: { $0 == 42 ? "Wireless Mic Rx" : nil }
        )

        XCTAssertEqual(name, "Wireless Mic Rx")
    }

    func testReturnsNilWhenNoDeviceOrBlankName() {
        XCTAssertNil(
            AudioDeviceManager.resolveActiveRecordingDeviceName(
                activeDeviceID: nil,
                fallbackDeviceID: nil,
                availableDevices: [],
                nameLookup: { _ in "Should Not Be Called" }
            )
        )

        XCTAssertNil(
            AudioDeviceManager.resolveActiveRecordingDeviceName(
                activeDeviceID: 10,
                fallbackDeviceID: nil,
                availableDevices: [(id: 10, uid: "blank", name: "   ")],
                nameLookup: { _ in nil }
            )
        )
    }
}
