// Type-only Combine surface for Linux type-checking. Nothing here runs.
import Foundation

public protocol Cancellable { func cancel() }
public final class AnyCancellable: Cancellable, Hashable {
    public init(_ cancel: @escaping () -> Void) {}
    public init<C: Cancellable>(_ c: C) {}
    public func cancel() {}
    public func store(in set: inout Set<AnyCancellable>) {}
    public func store<C: RangeReplaceableCollection>(in c: inout C) where C.Element == AnyCancellable {}
    public static func == (a: AnyCancellable, b: AnyCancellable) -> Bool { a === b }
    public func hash(into h: inout Hasher) { h.combine(ObjectIdentifier(self)) }
}

public protocol Publisher<Output, Failure> {
    associatedtype Output
    associatedtype Failure: Error
}
public struct AnyPublisher<Output, Failure: Error>: Publisher {
    public init<P: Publisher>(_ p: P) where P.Output == Output, P.Failure == Failure {}
}
public extension Publisher {
    func eraseToAnyPublisher() -> AnyPublisher<Output, Failure> { AnyPublisher(self) }
    func sink(receiveCompletion: @escaping (Subscribers.Completion<Failure>) -> Void,
              receiveValue: @escaping (Output) -> Void) -> AnyCancellable { AnyCancellable {} }
    func receive<S>(on s: S) -> AnyPublisher<Output, Failure> { AnyPublisher(self) }
    func debounce<S>(for t: DispatchQueue.SchedulerTimeType.Stride, scheduler: S) -> AnyPublisher<Output, Failure> { AnyPublisher(self) }
    func throttle<S>(for t: DispatchQueue.SchedulerTimeType.Stride, scheduler: S, latest: Bool) -> AnyPublisher<Output, Failure> { AnyPublisher(self) }
    func dropFirst(_ n: Int = 1) -> AnyPublisher<Output, Failure> { AnyPublisher(self) }
    func map<T>(_ f: @escaping (Output) -> T) -> AnyPublisher<T, Failure> { AnyPublisher<T, Failure>(Empty()) }
    func compactMap<T>(_ f: @escaping (Output) -> T?) -> AnyPublisher<T, Failure> { AnyPublisher<T, Failure>(Empty()) }
    func filter(_ f: @escaping (Output) -> Bool) -> AnyPublisher<Output, Failure> { AnyPublisher(self) }
    func merge<P: Publisher>(with p: P) -> AnyPublisher<Output, Failure> where P.Output == Output, P.Failure == Failure { AnyPublisher(self) }
    func combineLatest<P: Publisher>(_ p: P) -> AnyPublisher<(Output, P.Output), Failure> where P.Failure == Failure { AnyPublisher<(Output, P.Output), Failure>(Empty()) }
    func prepend(_ v: Output...) -> AnyPublisher<Output, Failure> { AnyPublisher(self) }
    func assign<Root: AnyObject>(to kp: ReferenceWritableKeyPath<Root, Output>, on o: Root) -> AnyCancellable { AnyCancellable {} }
}
public extension Publisher where Failure == Never {
    func sink(receiveValue: @escaping (Output) -> Void) -> AnyCancellable { AnyCancellable {} }
}
public extension Publisher where Output: Equatable {
    func removeDuplicates() -> AnyPublisher<Output, Failure> { AnyPublisher(self) }
}
public extension DispatchQueue {
    struct SchedulerTimeType {
        public struct Stride: ExpressibleByIntegerLiteral, ExpressibleByFloatLiteral {
            public init(integerLiteral v: Int) {}
            public init(floatLiteral v: Double) {}
            public static func seconds(_ s: Double) -> Stride { Stride(floatLiteral: s) }
            public static func seconds(_ s: Int) -> Stride { Stride(integerLiteral: s) }
            public static func milliseconds(_ s: Int) -> Stride { Stride(integerLiteral: s) }
        }
    }
}
public struct Empty<Output, Failure: Error>: Publisher { public init() {} }
public struct Just<Output>: Publisher {
    public typealias Failure = Never
    public init(_ v: Output) {}
}
public enum Subscribers { public enum Completion<Failure: Error> { case finished, failure(Failure) } }
public final class PassthroughSubject<Output, Failure: Error>: Publisher {
    public init() {}
    public func send(_ v: Output) {}
}
public extension PassthroughSubject where Output == Void { func send() {} }
public final class CurrentValueSubject<Output, Failure: Error>: Publisher {
    public var value: Output
    public init(_ v: Output) { value = v }
    public func send(_ v: Output) { value = v }
}
public final class ObservableObjectPublisher: Publisher {
    public typealias Output = Void
    public typealias Failure = Never
    public init() {}
    public func send() {}
}
public protocol ObservableObject: AnyObject {}
public extension ObservableObject {
    var objectWillChange: ObservableObjectPublisher { ObservableObjectPublisher() }
}
@propertyWrapper public struct Published<Value> {
    public var wrappedValue: Value
    public init(wrappedValue: Value) { self.wrappedValue = wrappedValue }
    public var projectedValue: AnyPublisher<Value, Never> { AnyPublisher(Empty()) }
}
public extension NotificationCenter {
    struct Publisher: CombineStub.Publisher {
        public typealias Output = Notification
        public typealias Failure = Never
    }
    func publisher(for name: Notification.Name, object: AnyObject? = nil) -> Publisher { Publisher() }
}
public extension Timer {
    static func publish(every: TimeInterval, on: RunLoop, in: RunLoop.Mode) -> AnyPublisher<Date, Never> { AnyPublisher(Empty()) }
}
