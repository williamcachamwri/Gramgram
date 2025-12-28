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

    public var int64Value: Int64? {
        switch self {
        case .int(let i):
            return i
        case .double(let d):
            return Int64(exactly: d.rounded()) ?? Int64(d)
        case .string(let s):
            let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
            if let signed = Int64(trimmed) {
                return signed
            }
            if let unsigned = UInt64(trimmed) {
                return Int64(bitPattern: unsigned)
            }
            return nil
        default:
            return nil
        }
    }

    public var int32Value: Int32? {
        guard let v = int64Value else { return nil }
        return Int32(clamping: v)
    }

    public var intValue: Int? {
        guard let v = int64Value else { return nil }
        return Int(clamping: v)
    }

    public var doubleValue: Double? {
        switch self {
        case .double(let d): d
        case .int(let i): Double(i)
        case .string(let s): Double(s)
        default: nil
        }
    }

    public var arrayValue: [TDJSON]? {
        if case .array(let items) = self { return items }
        return nil
    }


}
