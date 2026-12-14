// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

@main
struct PlankRelayInputTests {
    static func main() throws {
        var saved = HostBookmark(name: "Edit", address: "edit.example")
        let json = try JSONEncoder().encode(saved)
        var fields = try JSONSerialization.jsonObject(with: json) as! [String: Any]
        fields["useRelayMouse"] = nil
        fields["useRelayKeyboard"] = nil
        let old = try JSONDecoder().decode(HostBookmark.self, from: JSONSerialization.data(withJSONObject: fields))
        precondition(old.usbInputMask == 0 && !old.useWacomRelay)
        saved.useRelayKeyboard = true
        precondition(saved.usbInputMask == 2)
        saved.useRelayMouse = true
        let copy = try JSONDecoder().decode(HostBookmark.self, from: JSONEncoder().encode(saved))
        precondition(copy.usbInputMask == 6 && !copy.useWacomRelay)

        let status = PlankUSBInputStatus.connected(present: 2)
        precondition(status.hasDevice && status.label(2, enabled: 6) == "Ready")
        precondition(status.label(4, enabled: 6) == "Not connected")
        precondition(status.label(2, enabled: 0) == "Off in bookmark")
        precondition(!PlankUSBInputStatus.paused.hasDevice)
        var route = PlankRelayRoute()
        precondition(route.select(8) == nil)
        let a = route.select(7)!
        precondition(a == Data([7,1,0,0,0]) && !route.acknowledged)
        let paused = route.select(0)!
        let b = route.select(4)!
        precondition(route.acknowledge(a) && !route.acknowledged)
        precondition(route.acknowledge(paused) && !route.acknowledged)
        precondition(!route.acknowledge(Data([7,3,0,0,0])))
        precondition(route.acknowledge(b) && route.acknowledged)
        precondition(!route.acknowledge(b))
        let again = route.select(7)!
        precondition(route.acknowledge(a) && !route.acknowledged)
        precondition(route.acknowledge(again))

        // Shared application preferences must never change the relay's gain.
        let settings = UserDefaults.standard
        let previous = settings.object(forKey: PlankMouseSensitivity.storageKey)
        defer { settings.set(previous, forKey: PlankMouseSensitivity.storageKey) }
        settings.set(0.25, forKey: PlankMouseSensitivity.storageKey)
        let first = PlankInputQueue(), second = PlankInputQueue()
        second.setDesktopInput(false)
        var input = PlankRelayInput()
        input.width = 1920
        input.height = 1080
        input.cursor = CGPoint(x: 100, y: 200)
        // Same vectors as the Linux evdev fixture.
        let shift = Data([2,1,225,0,0,0,0,0,0,0])
        let movement = Data([4,2,3,0,254,255,0,0,120,0])
        let present = Data([0,6,0,0,0,0,0,0,0,0])
        func send(_ data: Data) -> Bool {
            input.receive(data, allowed: 6, emit: first.appendUSB)
        }
        precondition(!send(shift) && !send(Data()))
        precondition(!input.receive(present, allowed: 4, emit: second.appendUSB))
        precondition(send(present) && send(shift))
        precondition(send(Data([2,1,229,0,0,0,0,0,0,0])))
        precondition(send(Data([2,0,225,0,0,0,0,0,0,0])))
        precondition(send(Data([2,1,4,0,0,0,0,0,0,0])) && send(movement))
        let batch = first.drain()
        guard batch.count == 5, case .key(0x10,true,1) = batch[0],
              case .key(0x41,true,1) = batch[1], case .pointer(103,198,1919,1079) = batch[2],
              case .button(2,true) = batch[3], case .scroll(0,120) = batch[4] else {
            fatalError("HID translation, modifier and mouse mapping")
        }
        first.setDesktopInput(false)
        input.reset(emit: first.appendUSB)
        first.appendUSB(.key(code: 0x41, pressed: true, modifiers: 0))
        var pen = Data(repeating: 0, count: 20)
        pen[6] = 3
        precondition(first.offerRelayFrame(pen))
        pen[6] = 13
        first.append(.rawHid(pen))
        let released = first.drain()
        guard released.count == 4, case .button(2,false) = released[0],
              case .key(0x10,false,0) = released[1], case .key(0x41,false,0) = released[2],
              case let .rawHid(terminal) = released[3], terminal == pen else {
            fatalError("A desktop switch must release every held control and retire pen contact")
        }
        second.setDesktopInput(true)
        precondition(second.drain().isEmpty)
        precondition(input.receive(present, allowed: 6, emit: second.appendUSB))
        precondition(input.receive(shift, allowed: 6, emit: second.appendUSB))
        second.append(.key(code: 0x10, pressed: true, modifiers: 1))
        precondition(input.receive(Data(repeating: 0, count: 10), allowed: 6, emit: second.appendUSB))
        precondition(second.drain().count == 1) // local Shift still owns the key
        second.setDesktopInput(true, controlsPresented: true)
        second.appendUSB(.button(number: 1, pressed: true))
        pen[6] = 3
        precondition(second.offerRelayFrame(pen))
        let controls = second.drain()
        guard controls.count == 2, case .key(0x10,false,0) = controls[0],
              case .rawHid = controls[1] else { fatalError("Control focus policy") }
        precondition(!input.receive(shift, allowed: 6, emit: second.appendUSB))
        precondition(first.drain().isEmpty && !second.isStopped)
        print("Relay input defaults, route barriers, focus, control ownership and unplug passed.")
    }
}
