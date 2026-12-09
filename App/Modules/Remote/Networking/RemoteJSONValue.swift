import Foundation

enum RemoteJSONValue: Codable, Equatable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([RemoteJSONValue])
    case object([String: RemoteJSONValue])

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([RemoteJSONValue].self) {
            self = .array(value)
        } else if let value = try? container.decode([String: RemoteJSONValue].self) {
            self = .object(value)
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unsupported JSON value.")
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null:
            try container.encodeNil()
        case let .bool(value):
            try container.encode(value)
        case let .number(value):
            try container.encode(value)
        case let .string(value):
            try container.encode(value)
        case let .array(value):
            try container.encode(value)
        case let .object(value):
            try container.encode(value)
        }
    }

    var objectValue: [String: RemoteJSONValue]? {
        guard case let .object(value) = self else { return nil }
        return value
    }

    var arrayValue: [RemoteJSONValue]? {
        guard case let .array(value) = self else { return nil }
        return value
    }

    var stringValue: String? {
        switch self {
        case let .string(value): value
        case let .number(value):
            value.rounded() == value ? String(Int64(value)) : String(value)
        case let .bool(value): String(value)
        default: nil
        }
    }

    var doubleValue: Double? {
        switch self {
        case let .number(value): value
        case let .string(value): Double(value)
        default: nil
        }
    }

    var intValue: Int? {
        guard let value = doubleValue, value.isFinite else { return nil }
        return Int(value)
    }

    var boolValue: Bool? {
        switch self {
        case let .bool(value): value
        case let .string(value): Bool(value.lowercased())
        default: nil
        }
    }

    subscript(key: String) -> RemoteJSONValue? {
        objectValue?[key]
    }
}

extension RemoteJSONValue: ExpressibleByNilLiteral {
    init(nilLiteral: ()) { self = .null }
}

extension RemoteJSONValue: ExpressibleByBooleanLiteral {
    init(booleanLiteral value: Bool) { self = .bool(value) }
}

extension RemoteJSONValue: ExpressibleByIntegerLiteral {
    init(integerLiteral value: Int) { self = .number(Double(value)) }
}

extension RemoteJSONValue: ExpressibleByFloatLiteral {
    init(floatLiteral value: Double) { self = .number(value) }
}

extension RemoteJSONValue: ExpressibleByStringLiteral {
    init(stringLiteral value: String) { self = .string(value) }
}

extension RemoteJSONValue: ExpressibleByArrayLiteral {
    init(arrayLiteral elements: RemoteJSONValue...) { self = .array(elements) }
}

extension RemoteJSONValue: ExpressibleByDictionaryLiteral {
    init(dictionaryLiteral elements: (String, RemoteJSONValue)...) {
        self = .object(Dictionary(uniqueKeysWithValues: elements))
    }
}
