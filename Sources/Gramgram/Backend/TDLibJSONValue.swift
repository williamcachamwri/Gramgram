import Foundation

/// Thread-safe, `Sendable` JSON value representation for TDLib's dynamic `@type`-tagged payloads.
/// Note: TDLib encodes `int64` fields either as JSON strings or numbers; helper accessors coerce both seamlessly.
public enum TDJSON: Equatable, Sendable {
    case null
    case bool(Bool)
    case int(Int64)
    case double(Double)
    case string(String)
    case array([TDJSON])
    case object([String: TDJSON])

    // MARK: - Subscript & Typed Accessors

    public subscript(key: String) -> TDJSON {
        guard case .object(let dict) = self, let value = dict[key] else {
            return .null
        }
        return value
    }

    public var typeName: String? {
        self["@type"].stringValue
    }

    public var stringValue: String? {
        switch self {
        case .string(let s): s
        case .int(let i): String(i)
        default: nil
        }
    }

    public var boolValue: Bool? {
        switch self {
        case .bool(let b): b
        case .int(let i): i != 0
        default: nil
        }
    }


}
