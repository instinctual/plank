// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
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
        precondition(start["op"] as? String == "usb-preview" && start["action"] as? String == "start")
        precondition(start["device"] as? String == target.id && start["kind"] as? String == "keyboard")
        let read = try JSONSerialization.jsonObject(with: encoder.encode(USBPreviewCommand())) as! [String: Any]
        precondition(read["action"] as? String == "read" && read["device"] == nil && read["kind"] == nil)

        let readings = RelayUSBTestReadings()
        let chord = try packet("keyboard", ["held": [225], "taps": [4,225]])
        invalid(chord, kind: .mouse)
        invalid(try packet("keyboard", ["held": [225,225], "taps": []]), kind: .keyboard)
        invalid(try packet("keyboard", ["held": [200], "taps": []]), kind: .keyboard)
        invalid(try packet("mouse", ["buttons": 8, "pressed": 0, "motion": [0,0,0,0]]), kind: .mouse)
        invalid(try packet("mouse", ["buttons": 0, "pressed": 0, "motion": [0,0,0]]), kind: .mouse)
        invalid(try packet("mouse", ["buttons": 0, "pressed": 0, "motion": [0,32768,0,0]]), kind: .mouse)
        invalid(Data(repeating: 0, count: 2049), kind: .keyboard)
        readings.accept(try USBPreviewSample.decode(chord, for: .keyboard), now: 1)
        precondition(readings.live && readings.display.chord.map(USBKeyLabel.name) == ["Left Shift","A"])
        precondition(readings.display.keys == [225,4])
        readings.accept(.keyboard(held: [225], taps: []), now: 1.2)
        precondition(readings.display.keys == [225])
        readings.accept(.keyboard(held: [], taps: []), now: 2)
        precondition(readings.display.chord.isEmpty && readings.display.keys.isEmpty)
        precondition(USBKeyLabel.name(98) == "Keypad 0" && USBKeyLabel.name(115) == "F24")
        precondition(USBKeyLabel.name(40) == "Return" && USBKeyLabel.name(229) == "Right Shift")
        readings.clear()
        precondition(!readings.live)

        let motion = try packet("mouse", ["buttons": 4, "pressed": 5, "motion": [7,-2,120,-120]])
        readings.accept(try USBPreviewSample.decode(motion, for: .mouse), now: 3)
        precondition(readings.display.x > 0.5 && readings.display.y < 0.5 && readings.display.buttons == 5)
        precondition(readings.display.wheelLabel == "↑ 1" && readings.display.horizontalLabel == "← 1")
        readings.accept(.mouse(buttons: 4, pressed: 0, x: -32768, y: 32767, wheel: -60, horizontal: 120), now: 3.2)
        precondition(readings.display.x == 0 && readings.display.y == 1 && readings.display.buttons == 4)
        precondition(readings.display.wheel == 60 && readings.display.horizontal == 0)
        readings.center()
        precondition(readings.display.x == 0.5 && readings.display.y == 0.5 && readings.display.buttons == 4)
        readings.clear()
        precondition(readings.display == USBTestDisplay() && !readings.live)
        print("USB keyboard and mouse test controls passed")
    }
}
