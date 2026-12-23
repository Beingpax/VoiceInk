import AppKit
import Carbon.HIToolbox
import Testing
@testable import VoiceInk

struct ShortcutInterruptionTests {
    private static let tab = UInt16(kVK_Tab)

    private static func key(_ keyCode: Int, _ modifierFlags: NSEvent.ModifierFlags = []) -> Shortcut {
        Shortcut(kind: .key, keyCode: UInt16(keyCode), modifierFlags: modifierFlags)
    }

    @Test func anotherKeyDoesNotInterruptABareFunctionKey() {
        #expect(!Self.key(kVK_F16).isInterruptedByAdditionalKeyDown(keyCode: Self.tab))
        #expect(!Self.key(kVK_F5).isInterruptedByAdditionalKeyDown(keyCode: UInt16(kVK_ANSI_A)))
    }

    // Built-in keyboards report the F-keys with the Fn flag set.
    @Test func theFnFlagOfAFunctionKeyDoesNotCountAsAModifier() {
        #expect(!Self.key(kVK_F5, [.function]).isInterruptedByAdditionalKeyDown(keyCode: Self.tab))
    }

    // A saved shortcut is decoded as stored, without going through the initializer.
    @Test func theFnFlagInASavedFunctionKeyDoesNotCountAsAModifier() throws {
        let saved = """
            {"kind": "key", "keyCode": \(kVK_F5), "modifierFlagsRawValue": \(NSEvent.ModifierFlags.function.rawValue)}
            """
        let f5 = try JSONDecoder().decode(Shortcut.self, from: Data(saved.utf8))
        #expect(!f5.isInterruptedByAdditionalKeyDown(keyCode: Self.tab))
    }

    @Test func anotherKeyInterruptsAFunctionKeyWithAModifier() {
        #expect(Self.key(kVK_F5, [.command]).isInterruptedByAdditionalKeyDown(keyCode: Self.tab))
    }

    @Test func anotherKeyInterruptsAnOrdinaryKeyWithoutModifiers() {
        #expect(Self.key(kVK_Space).isInterruptedByAdditionalKeyDown(keyCode: Self.tab))
    }

    @Test func anotherKeyInterruptsAKeyWithAModifier() {
        #expect(Self.key(kVK_Space, [.option]).isInterruptedByAdditionalKeyDown(keyCode: Self.tab))
    }

    @Test func aRepeatOfTheShortcutKeyDoesNotInterruptIt() {
        #expect(!Self.key(kVK_Space, [.option]).isInterruptedByAdditionalKeyDown(keyCode: UInt16(kVK_Space)))
        #expect(!Self.key(kVK_F16).isInterruptedByAdditionalKeyDown(keyCode: UInt16(kVK_F16)))
    }

    @Test func anyKeyInterruptsAModifierOnlyShortcut() {
        let rightOption = Shortcut(kind: .modifierOnly, keyCode: UInt16(kVK_RightOption), modifierFlags: [.option])
        #expect(rightOption.isInterruptedByAdditionalKeyDown(keyCode: Self.tab))
    }

    @Test func aKeyDoesNotInterruptAMouseButton() {
        let middleClick = Shortcut(kind: .mouseButton, keyCode: 2, modifierFlags: [])
        #expect(!middleClick.isInterruptedByAdditionalKeyDown(keyCode: Self.tab))
    }
}
