// The little of Combine that AppCore uses, for the systems where it does not exist. On the Mac it is Apple's.
#if canImport(Combine) && !PORTABLE
@_exported import Combine
#else
import Foundation

/// Watching lasts as long as this is kept.
public final class AnyCancellable {
    private var end: (() -> Void)?
    init(_ f: @escaping () -> Void) { end = f }
    public func cancel() { end?(); end = nil }
    deinit { end?() }
}
/// Who listens to something that changes.
public final class Listeners<T> {
    private var all: [Int: (T) -> Void] = [:], next = 0; private let lock = NSLock()
    init() {}
    func tell(_ v: T) { lock.lock(); let f = all.sorted { $0.key < $1.key }.map(\.value); lock.unlock(); f.forEach { $0(v) } }
    func add(_ f: @escaping (T) -> Void) -> AnyCancellable {
        lock.lock(); let k = next; next += 1; all[k] = f; lock.unlock()
        return AnyCancellable { [weak self] in guard let self else { return }; lock.lock(); all[k] = nil; lock.unlock() }
    }
}
private final class Wait { var work: DispatchWorkItem? }
private final class Last<A, B> { var a: A?, b: B? }
/// Values that arrive over time.
public struct Flow<T> {
    let hook: (@escaping (T) -> Void) -> AnyCancellable
    public func sink(_ f: @escaping (T) -> Void) -> AnyCancellable { hook(f) }
    /// Only once nothing has arrived for that long.
    public func debounce(for t: DispatchTimeInterval, scheduler q: DispatchQueue) -> Flow<T> {
        Flow { f in
            let w = Wait(), c = hook { v in w.work?.cancel(); let i = DispatchWorkItem { f(v) }; w.work = i; q.asyncAfter(deadline: .now() + t, execute: i) }
            return AnyCancellable { w.work?.cancel(); c.cancel() }
        }
    }
    public func combineLatest<U>(_ o: Flow<U>) -> Flow<(T, U)> {
        Flow<(T, U)> { f in
            let l = Last<T, U>()
            let x = hook { l.a = $0; if let b = l.b { f(($0, b)) } }, y = o.hook { l.b = $0; if let a = l.a { f((a, $0)) } }
            return AnyCancellable { x.cancel(); y.cancel() }
        }
    }
}
public final class ObservableObjectPublisher {
    private let all = Listeners<Void>()
    public init() {}
    public func send() { all.tell(()) }
    public func sink(_ f: @escaping (()) -> Void) -> AnyCancellable { all.add(f) }
    public func debounce(for t: DispatchTimeInterval, scheduler q: DispatchQueue) -> Flow<Void> { Flow { self.all.add($0) }.debounce(for: t, scheduler: q) }
}
public protocol ObservableObject: AnyObject { var objectWillChange: ObservableObjectPublisher { get } }
/// The publisher of each object, kept beside it because a protocol cannot add a stored property.
private enum Beside {
    final class Row { weak var owner: AnyObject?; let p = ObservableObjectPublisher(); init(_ o: AnyObject) { owner = o } }
    static var rows: [ObjectIdentifier: Row] = [:]
    static let lock = NSLock()
    static func of(_ o: AnyObject) -> ObservableObjectPublisher {
        lock.lock(); defer { lock.unlock() }
        if let r = rows[ObjectIdentifier(o)], r.owner === o { return r.p }      // an address can come back with another object
        let r = Row(o); rows[ObjectIdentifier(o)] = r; return r.p
    }
}
extension ObservableObject { public var objectWillChange: ObservableObjectPublisher { Beside.of(self) } }

/// As in Combine, who watches is told just before the value changes, and at once of the value there is.
@propertyWrapper public struct Published<T> {
    private final class Box { var value: T; let all = Listeners<T>(); init(_ v: T) { value = v } }
    private let box: Box
    public init(wrappedValue: T) { box = Box(wrappedValue) }
    public init(initialValue: T) { box = Box(initialValue) }
    @available(*, unavailable, message: "only inside classes") public var wrappedValue: T { get { fatalError() } set { fatalError() } }
    public var projectedValue: Flow<T> { let b = box; return Flow { f in f(b.value); return b.all.add(f) } }
    public static subscript<O: ObservableObject>(_enclosingInstance o: O, wrapped w: ReferenceWritableKeyPath<O, T>, storage s: ReferenceWritableKeyPath<O, Published<T>>) -> T {
        get { o[keyPath: s].box.value }
        set { let b = o[keyPath: s].box; o.objectWillChange.send(); b.all.tell(newValue); b.value = newValue }
    }
}
#endif
