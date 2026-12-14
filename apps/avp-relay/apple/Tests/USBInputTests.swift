// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Combine
@testable import RelaySetupKit

@main
struct USBInputTests {
    @MainActor static func main() throws {
        func packet(_ kind: String, _ sample: [String: Any]) throws -> Data {
            try JSONSerialization.data(withJSONObject: [
                "version": 1, "id": 1, "ok": true, "kind": kind, "sample": sample
            ])
        }
        func invalid(_ data: Data, kind: RelayUSBKind) {
            precondition((try? USBPreviewSample.decode(data, for: kind)) == nil)
        }

        let target = RelayUSBDevice(id: String(repeating: "c", count: 64), kind: "keyboard",
                                    name: "Test", port: "1-1", approved: true, active: false)
        let encoder = JSONEncoder()
        let start = try JSONSerialization.jsonObject(with: encoder.encode(USBPreviewCommand(starting: target))) as! [String: Any]
        precondition(start["previewVersion"] as? Int == 2)
        precondition(start["op"] as? String == "usb-preview" && start["action"] as? String == "start")
        precondition(start["device"] as? String == target.id && start["kind"] as? String == "keyboard")
        let read = try JSONSerialization.jsonObject(with: encoder.encode(USBPreviewCommand())) as! [String: Any]
        precondition(read["action"] as? String == "read" && read["device"] == nil && read["kind"] == nil)

        let readings = RelayUSBTestReadings()
        let keys = try packet("keyboard", ["strokes": [260, 5, 5, 42]])
        invalid(keys, kind: .mouse)
        invalid(try packet("keyboard", ["held": [225], "taps": [4]]), kind: .keyboard)
        invalid(try packet("keyboard", ["strokes": [200]]), kind: .keyboard)
        invalid(try packet("keyboard", ["strokes": Array(repeating: 4, count: 129)]), kind: .keyboard)
        invalid(try packet("mouse", ["buttons": 8, "pressed": 0, "motion": [0,0,0,0]]), kind: .mouse)
        invalid(try packet("mouse", ["buttons": 0, "pressed": 0, "motion": [0,0,0]]), kind: .mouse)
        invalid(try packet("mouse", ["buttons": 0, "pressed": 0, "motion": [0,32768,0,0]]), kind: .mouse)
        invalid(Data(repeating: 0, count: 2049), kind: .keyboard)
        var field = RelayTypingField()
        var caret = 0
        let connection = readings.typing.sink { keys in
            caret = field.type(keys, at: caret..<caret)
        }
        readings.accept(try USBPreviewSample.decode(keys, for: .keyboard), now: 1)
        precondition(readings.live && field.text == "Ab" && caret == 2)
        readings.accept(.keyboard([57, 6, 260, 57, 286, 44, 40, 89]), now: 1.2)
        precondition(field.text == "AbCa! \n1")
        readings.accept(.keyboard([80, 76, 74, 29, 77, 42]), now: 1.3)
        precondition(field.text == "zAbCa! ")
        precondition(field.type([53, 49, 307], at: 0..<4) == 3)
        precondition(field.text == "`\\:a! ")
        field.replaceText(String(repeating: "a", count: 300))
        precondition(field.text.count == RelayTypingField.limit)
        let end = field.type([5], at: 400..<400)
        precondition(end == RelayTypingField.limit && field.text.last == "a")
        field = RelayTypingField()
        precondition(field.type([42, 76, 80, 79], at: 0..<0) == 0 && field.text.isEmpty)
        connection.cancel()
        readings.clear()
        precondition(!readings.live)

        let motion = try packet("mouse", ["buttons": 4, "pressed": 5, "motion": [7,-2,120,-120]])
        readings.accept(try USBPreviewSample.decode(motion, for: .mouse), now: 3)
        precondition(readings.display.x > 0.5 && readings.display.y < 0.5 && readings.display.buttons == 5)
        precondition(readings.display.wheel == 1 && readings.display.horizontal == -1)
        readings.accept(.mouse(buttons: 4, pressed: 0, x: -32768, y: 32767, wheel: -60, horizontal: 120), now: 3.2)
        precondition(readings.display.x == 0 && readings.display.y == 1 && readings.display.buttons == 4)
        precondition(readings.display.wheel == -1 && readings.display.horizontal == 1)
        readings.accept(.mouse(buttons: 0, pressed: 0, x: 0, y: 0, wheel: 0, horizontal: 0), now: 3.5)
        precondition(readings.display.wheel == 0 && readings.display.horizontal == 0 && readings.display.buttons == 0)
        readings.clear()
        precondition(readings.display == USBTestDisplay() && !readings.live)
        print("USB keyboard and mouse test controls passed")
    }
}
