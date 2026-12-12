import SwiftUI
import UIKit

struct KeyboardCapture: UIViewRepresentable {
    let focusGeneration: Int
    let functionKeyMode: KeyboardFunctionKeyMode
    let onCharacters: @MainActor (String) -> Void
    let onKeyEvent: @MainActor (UInt16, Bool, UInt8) -> Void

    func makeUIView(context: Context) -> KeyboardCaptureView {
        let view = KeyboardCaptureView()
        view.onCharacters = onCharacters
        view.onKeyEvent = onKeyEvent
        view.functionKeyMode = functionKeyMode
        view.focusGeneration = focusGeneration
        return view
    }

    func updateUIView(_ view: KeyboardCaptureView, context: Context) {
        view.onCharacters = onCharacters
        view.onKeyEvent = onKeyEvent
        view.functionKeyMode = functionKeyMode
        guard view.focusGeneration != focusGeneration else { return }
        view.focusGeneration = focusGeneration
        view.requestKeyboardFocus()
    }
}

@MainActor
final class KeyboardCaptureView: UIView {
    var onCharacters: (@MainActor (String) -> Void)?
    var onKeyEvent: (@MainActor (UInt16, Bool, UInt8) -> Void)?
    var focusGeneration = 0
    var functionKeyMode: KeyboardFunctionKeyMode = .pc
    private var pressedKeys: [UInt16: UInt8] = [:]

    override var canBecomeFirstResponder: Bool { true }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            releaseAllKeys()
        } else {
            requestKeyboardFocus()
        }
    }

    func requestKeyboardFocus() {
        guard window != nil else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            // A mouse press asks the remote window for keyboard focus too.
            // Resigning an already focused capture view for every press can
            // cancel the pointer gesture before its matching release arrives.
            guard !self.isFirstResponder else { return }
            _ = self.becomeFirstResponder()
        }
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        var handled = false
        for press in presses {
            guard let key = press.key else { continue }
            if let code = windowsVirtualKey(for: key.keyCode, functionKeyMode: functionKeyMode) {
                let modifiers = plankModifiers(for: key.modifierFlags)
                pressedKeys[code] = modifiers
                onKeyEvent?(code, true, modifiers)
                handled = true
            } else if !key.characters.isEmpty {
                onCharacters?(key.characters)
                handled = true
            }
        }
        if !handled {
            super.pressesBegan(presses, with: event)
        }
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        var handled = false
        for press in presses {
            guard let key = press.key,
                  let code = windowsVirtualKey(
                    for: key.keyCode,
                    functionKeyMode: functionKeyMode
                  ) else { continue }
            let modifiers = plankModifiers(for: key.modifierFlags)
            onKeyEvent?(code, false, modifiers)
            pressedKeys.removeValue(forKey: code)
            handled = true
        }
        if !handled {
            super.pressesEnded(presses, with: event)
        }
    }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        releaseAllKeys()
        super.pressesCancelled(presses, with: event)
    }

    private func releaseAllKeys() {
        for (code, modifiers) in pressedKeys {
            onKeyEvent?(code, false, modifiers)
        }
        pressedKeys.removeAll(keepingCapacity: true)
    }
}

private func plankModifiers(for flags: UIKeyModifierFlags) -> UInt8 {
    var modifiers: UInt8 = 0
    if flags.contains(.shift) { modifiers |= 0x01 }
    if flags.contains(.control) { modifiers |= 0x02 }
    if flags.contains(.alternate) { modifiers |= 0x04 }
    if flags.contains(.command) { modifiers |= 0x08 }
    return modifiers
}

private func windowsVirtualKey(
    for usage: UIKeyboardHIDUsage,
    functionKeyMode: KeyboardFunctionKeyMode
) -> UInt16? {
    let key = Int(usage.rawValue)
    return plankVirtualKey(for: key, functionKeyMode: functionKeyMode)
}
