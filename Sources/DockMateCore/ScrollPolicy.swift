/// Persist the baseline before the first change. Only clear it after a verified restore.
public final class ScrollPolicy {
    public private(set) var original: Bool?
    private let read: () throws -> Bool
    private let write: (Bool) throws -> Void
    private let save: (Bool?) throws -> Void

    public init(original: Bool?, read: @escaping () throws -> Bool,
                write: @escaping (Bool) throws -> Void, save: @escaping (Bool?) throws -> Void) {
        self.original = original
        self.read = read
        self.write = write
        self.save = save
    }

    public enum Error: Swift.Error { case unchanged }

    public func update(docked: Bool) throws {
        if !docked && original == nil { return }
        let current = try read()
        let baseline = original ?? current
        if original == nil {
            try save(baseline)
            original = baseline
        }
        let target = docked ? !baseline : baseline
        if current != target {
            try write(target)
            guard try read() == target else { throw Error.unchanged }
        }
        if !docked {
            try save(nil)
            original = nil
        }
    }
}
