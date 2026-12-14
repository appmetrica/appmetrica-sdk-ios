/// The severity of a log entry, ordered from least to most severe.
public enum LogLevel: Int, CaseIterable, Sendable, Comparable {
    case verbose, debug, info, notice, warning, error
    /// Marks a critical failure without terminating the process.
    case fatal

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// The levels a filter accepts. Combine exact levels, such as `[.warning, .fatal]`,
/// or use a preset. A single level is not a minimum severity threshold.
public struct LogLevelMask: OptionSet, Sendable {
    public let rawValue: UInt16

    public init(rawValue: UInt16) { self.rawValue = rawValue }
    public init(_ level: LogLevel) { rawValue = 1 << level.rawValue }

    public static let verbose = Self(.verbose)
    public static let debug = Self(.debug)
    public static let info = Self(.info)
    public static let notice = Self(.notice)
    public static let warning = Self(.warning)
    public static let error = Self(.error)
    public static let fatal = Self(.fatal)

    /// Rejects all levels; equivalent to `[]`.
    public static let none: Self = []

    /// The SDK default: notice, error and fatal.
    public static let production: Self = [.notice, .error, .fatal]

    /// Production levels plus info and warning.
    public static let development: Self = [.production, .info, .warning]

    /// Every log level, including debug and verbose.
    public static let all = LogLevel.allCases.reduce(Self()) { $0.union(Self($1)) }
}
