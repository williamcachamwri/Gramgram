import Foundation

/// Thread-safe, `Sendable` JSON value representation for TDLib's dynamic `@type`-tagged payloads. TDLib as
/// encodes `int64` fields either JSON strings or numbers; helper accessors coerce both seamlessly.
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

    public var objectValue: [String: TDJSON]? {
        if case .object(let dict) = self { return dict }
        return nil
    }

    // MARK: - Serialization

    public static func parse(utf8Data: Data) -> TDJSON? {
        autoreleasepool {
            guard !utf8Data.isEmpty,
                  let raw = try? JSONSerialization.jsonObject(with: utf8Data, options: [.fragmentsAllowed])
            else {
                return nil
            }
            return fromFoundation(raw)
        }
    }

    public static func parse(utf8String: String) -> TDJSON? {
        guard let data = utf8String.data(using: .utf8) else { return nil }
        return parse(utf8Data: data)
    }

    public func serializedString() -> String? {
        autoreleasepool {
            let raw = toFoundation()
            guard JSONSerialization.isValidJSONObject(raw),
                  let data = try? JSONSerialization.data(withJSONObject: raw, options: [])
            else {
                return nil
            }
            return String(data: data, encoding: .utf8)
        }
    }

    private static func fromFoundation(_ any: Any) -> TDJSON {
        if any is NSNull {
            return .null
        }
        if let number = any as? NSNumber {
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                return .bool(number.boolValue)
            }
            let objCType = String(cString: number.objCType)
            if objCType == "d" || objCType == "f" {
                return .double(number.doubleValue)
            }
            return .int(number.int64Value)
        }
        if let str = any as? String {
            return .string(str)
        }
        if let arr = any as? [Any] {
            return .array(arr.map(fromFoundation))
        }
        if let dict = any as? [String: Any] {
            var mapped: [String: TDJSON] = [:]
            mapped.reserveCapacity(dict.count)
            for (k, v) in dict {
                mapped[k] = fromFoundation(v)
            }
            return .object(mapped)
        }
        return .null
    }

    private func toFoundation() -> Any {
        switch self {
        case .null:
            NSNull()
        case .bool(let b):
            NSNumber(value: b)
        case .int(let i):
            NSNumber(value: i)
        case .double(let d):
            NSNumber(value: d)
        case .string(let s):
            s
        case .array(let arr):
            arr.map { $0.toFoundation() }
        case .object(let dict):
            dict.mapValues { $0.toFoundation() }
        }
    }
}

extension TDJSON: ExpressibleByStringLiteral, ExpressibleByIntegerLiteral, ExpressibleByBooleanLiteral, ExpressibleByFloatLiteral, ExpressibleByArrayLiteral, ExpressibleByDictionaryLiteral, ExpressibleByNilLiteral {
    public init(nilLiteral: ()) { self = .null }
    public init(stringLiteral value: String) { self = .string(value) }
    public init(integerLiteral value: Int64) { self = .int(value) }
    public init(booleanLiteral value: Bool) { self = .bool(value) }
    public init(floatLiteral value: Double) { self = .double(value) }
    public init(arrayLiteral elements: TDJSON...) { self = .array(elements) }
    public init(dictionaryLiteral elements: (String, TDJSON)...) {
        var dict: [String: TDJSON] = [:]
        dict.reserveCapacity(elements.count)
        for (k, v) in elements {
            dict[k] = v
        }
        self = .object(dict)
    }
}
