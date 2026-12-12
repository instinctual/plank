import Foundation

@main
struct PlankInputPressureTests {
    static func main() {
        let queue = PlankInputQueue()
        let reports = (0..<256).map { Data([UInt8($0)]) }
        for report in reports { precondition(queue.offerRelayFrame(report)) }
        precondition(!queue.offerRelayFrame(Data([0])))
        let suspend = Data(repeating: 13, count: 20)
        queue.append(.rawHid(suspend))
        queue.append(.key(code: 42, pressed: false, modifiers: 0))
        let batch = queue.drain()
        precondition(batch.count == 258 && !queue.isStopped)
        for (index, expected) in (reports + [suspend]).enumerated() {
            guard case let .rawHid(data) = batch[index] else { fatalError("missing report") }
            precondition(data == expected)
        }
        guard case .key(42, false, 0) = batch.last else { fatalError("lost key release") }
        let descriptor = Data(repeating: 0, count: 4096)
        for _ in 0..<64 { precondition(queue.offerRelayFrame(descriptor)) }
        precondition(!queue.offerRelayFrame(Data([1])))
        precondition(queue.diagnostics.dataBytes == PlankInputQueue.maximumDataBytes)
        precondition(queue.drain().count == 64 && queue.diagnostics.dataBytes == 0)
        precondition(queue.offerRelayFrame(descriptor))
        queue.stop()
        precondition(queue.isStopped && !queue.overloaded && queue.drain().isEmpty)
        precondition(!queue.offerRelayFrame(descriptor))
        let input = PlankInputQueue()
        for _ in 0..<300 { input.append(.key(code: 1, pressed: true, modifiers: 0)) }
        precondition(input.isStopped && input.overloaded)
        print("Vision input limits, release order, overload and cancellation passed.")
    }
}
