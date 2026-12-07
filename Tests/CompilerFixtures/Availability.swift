import AppVersionKit
import UIKit

@AppAvailableClass(min: "2.0.0")
@MainActor
private final class GatedControl: UIControl {
    override init(frame: CGRect) { super.init(frame: frame) }
    required init?(coder: NSCoder) { super.init(coder: coder) }
}

@available(iOS 17.0, *)
@AppAvailable(min: "2.0.0", onUnavailable: .skip)
public func osFirst(_ events: inout [String]) { events.append("first") }

@AppAvailable(min: "2.0.0", onUnavailable: .skip)
@available(iOS 17.0, *)
public func osSecond(_ events: inout [String]) { events.append("second") }

open class PublicConsumer {
    @AppAvailable(min: "2.0.0")
    open func value<T>(_ input: T) -> T { input }
}

func caller(_ events: inout [String]) {
    #if UNGUARDED_CALL
    osFirst(&events)
    osSecond(&events)
    #else
    if #available(iOS 17.0, *) {
        osFirst(&events)
        osSecond(&events)
    }
    #endif
}

#if INVALID_TYPE
@AppAvailable(min: "1.0.0") struct Unsupported {}
#endif
#if INVALID_CLASS_GATE
@AppAvailableClass(min: "1.0.0") struct UnsupportedClassGate {}
#endif
#if INVALID_INIT
struct Example { @AppAvailable(min: "1.0.0") init() {} }
#endif
#if INVALID_ACCESSOR
var example: Int { @AppAvailable(min: "1.0.0") get { 1 } }
#endif
#if INVALID_SUBSCRIPT
struct Subs {
    @AppAvailable(min: "1.0.0") subscript(index: Int) -> Int { index }
}
#endif
#if EMPTY_IMPLEMENTATION
protocol ProtocolFixture { @AppAvailable(min: "1.0.0") func example() }
#endif
#if CONFLICT
@AppAvailable(min: "1.0.0") @AppAvailable(max: "4.0.0") func duplicate() {}
#endif
