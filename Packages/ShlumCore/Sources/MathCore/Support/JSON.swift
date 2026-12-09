import Foundation

/// A JSON value that keeps object key order and the exact number text, so integers round-trip exactly
/// and output matches the property order of the Windows app's System.Text.Json files.
enum JSONValue: Equatable, Sendable {
    case null
    case bool(Bool)
    case number(String)
    case string(String)
    case array([JSONValue])
    case object([(String, JSONValue)])

    static func == (lhs: JSONValue, rhs: JSONValue) -> Bool {
        switch (lhs, rhs) {
        case (.null, .null): return true
        case let (.bool(a), .bool(b)): return a == b
        case let (.number(a), .number(b)): return a == b
        case let (.string(a), .string(b)): return a == b
        case let (.array(a), .array(b)): return a == b
        case let (.object(a), .object(b)): return a.count == b.count && zip(a, b).allSatisfy { $0.0 == $1.0 && $0.1 == $1.1 }
        default: return false
        }
    }

    static func int(_ value: Int) -> JSONValue { .number(String(value)) }

    static func optional(_ value: String?) -> JSONValue { value.map(JSONValue.string) ?? .null }

    static func optional(_ value: Int?) -> JSONValue { value.map(JSONValue.int) ?? .null }
}

struct JSONError: Error, CustomStringConvertible {
    let description: String

    init(_ description: String) {
        self.description = description
    }
}

// MARK: - Reading typed members (System.Text.Json web defaults)

extension JSONValue {
    var isNull: Bool {
        if case .null = self { return true }
        return false
    }

    /// Object member lookup. Names match case-insensitively and a later duplicate wins, like System.Text.Json web defaults.
    func member(_ name: String) throws -> JSONValue? {
        guard case let .object(members) = self else {
            throw JSONError("Expected an object.")
        }

        var found: JSONValue?
        for (key, value) in members where key == name || key.lowercased() == name.lowercased() {
            found = value
        }

        return found
    }

    func objectMembers() throws -> [(String, JSONValue)] {
        guard case let .object(members) = self else {
            throw JSONError("Expected an object.")
        }

        return members
    }

    /// A string member: missing or null gives nil; any other type is an error.
    func string(_ name: String) throws -> String? {
        switch try member(name) {
        case nil, .null?:
            return nil
        case let .string(text)?:
            return text
        default:
            throw JSONError("\(name) must be a string.")
        }
    }

    /// An integer member within `range`. Numbers in strings are accepted (web defaults). Missing gives `missing`.
    func integer(_ name: String, range: ClosedRange<Int>, missing: Int = 0) throws -> Int {
        guard let value = try member(name) else {
            return missing
        }

        guard let number = value.integerValue(range: range) else {
            throw JSONError("\(name) must be an integer.")
        }

        return number
    }

    /// A nullable integer member.
    func optionalInteger(_ name: String, range: ClosedRange<Int>) throws -> Int? {
        switch try member(name) {
        case nil, .null?:
            return nil
        case let value?:
            guard let number = value.integerValue(range: range) else {
                throw JSONError("\(name) must be an integer.")
            }

            return number
        }
    }

    func bool(_ name: String, missing: Bool = false) throws -> Bool {
        switch try member(name) {
        case nil:
            return missing
        case let .bool(flag)?:
            return flag
        default:
            throw JSONError("\(name) must be true or false.")
        }
    }

    /// An array member whose elements may be null. Missing or null gives nil.
    func array(_ name: String) throws -> [JSONValue]? {
        switch try member(name) {
        case nil, .null?:
            return nil
        case let .array(items)?:
            return items
        default:
            throw JSONError("\(name) must be an array.")
        }
    }

    /// The integer in a number token or in a string holding only an integer.
    func integerValue(range: ClosedRange<Int>) -> Int? {
        let text: String
        switch self {
        case let .number(raw): text = raw
        case let .string(raw): text = raw
        default: return nil
        }

        let scalars = Array(text.unicodeScalars)
        var index = 0
        if index < scalars.count, scalars[index] == "-" {
            index += 1
        }

        guard index < scalars.count, scalars[index...].allSatisfy({ $0.isASCII && ("0"..."9").contains($0) }),
              let value = Int(text), range.contains(value)
        else {
            return nil
        }

        return value
    }
}

let int32Range = Int(Int32.min)...Int(Int32.max)
let int64Range = Int.min...Int.max

// MARK: - Parsing

enum JSONParser {
    static func parse(_ text: String) throws -> JSONValue {
        var parser = Parser(scalars: Array(text.unicodeScalars))
        parser.skipWhitespace()
        let value = try parser.value(depth: 0)
        parser.skipWhitespace()
        guard parser.index == parser.scalars.count else {
            throw JSONError("Trailing characters.")
        }

        return value
    }

    static func parse(_ data: Data) throws -> JSONValue {
        var bytes = data
        if bytes.starts(with: [0xEF, 0xBB, 0xBF]) {
            bytes = bytes.dropFirst(3)
        }

        guard let text = String(data: bytes, encoding: .utf8) else {
            throw JSONError("Not UTF-8.")
        }

        return try parse(text)
    }

    private struct Parser {
        let scalars: [Unicode.Scalar]
        var index = 0

        mutating func skipWhitespace() {
            while index < scalars.count, [" ", "\t", "\n", "\r"].contains(scalars[index]) {
                index += 1
            }
        }

        mutating func value(depth: Int) throws -> JSONValue {
            guard depth < 64 else {
                throw JSONError("Too deep.")
            }

            guard index < scalars.count else {
                throw JSONError("Unexpected end.")
            }

            switch scalars[index] {
            case "{":
                index += 1
                var members: [(String, JSONValue)] = []
                skipWhitespace()
                if peek("}") {
                    index += 1
                    return .object(members)
                }

                while true {
                    skipWhitespace()
                    guard peek("\"") else {
                        throw JSONError("Expected a property name.")
                    }

                    let key = try string()
                    skipWhitespace()
                    try expect(":")
                    skipWhitespace()
                    let item = try value(depth: depth + 1)
                    members.append((key, item))
                    skipWhitespace()
                    if peek(",") {
                        index += 1
                        continue
                    }

                    try expect("}")
                    return .object(members)
                }
            case "[":
                index += 1
                var items: [JSONValue] = []
                skipWhitespace()
                if peek("]") {
                    index += 1
                    return .array(items)
                }

                while true {
                    skipWhitespace()
                    items.append(try value(depth: depth + 1))
                    skipWhitespace()
                    if peek(",") {
                        index += 1
                        continue
                    }

                    try expect("]")
                    return .array(items)
                }
            case "\"":
                return .string(try string())
            case "t":
                try literal("true")
                return .bool(true)
            case "f":
                try literal("false")
                return .bool(false)
            case "n":
                try literal("null")
                return .null
            default:
                return .number(try number())
            }
        }

        func peek(_ scalar: Unicode.Scalar) -> Bool {
            index < scalars.count && scalars[index] == scalar
        }

        mutating func expect(_ scalar: Unicode.Scalar) throws {
            guard peek(scalar) else {
                throw JSONError("Expected \(scalar).")
            }

            index += 1
        }

        mutating func literal(_ word: String) throws {
            for scalar in word.unicodeScalars {
                try expect(scalar)
            }
        }

        mutating func number() throws -> String {
            let start = index
            if peek("-") {
                index += 1
            }

            guard digits() > 0 else {
                throw JSONError("Bad number.")
            }

            if scalars[start..<index].drop(while: { $0 == "-" }).count > 1, scalars[start..<index].drop(while: { $0 == "-" }).first == "0" {
                throw JSONError("Leading zero.")
            }

            if peek(".") {
                index += 1
                guard digits() > 0 else {
                    throw JSONError("Bad fraction.")
                }
            }

            if peek("e") || peek("E") {
                index += 1
                if peek("+") || peek("-") {
                    index += 1
                }

                guard digits() > 0 else {
                    throw JSONError("Bad exponent.")
                }
            }

            var text = ""
            text.unicodeScalars.append(contentsOf: scalars[start..<index])
            return text
        }

        mutating func digits() -> Int {
            var count = 0
            while index < scalars.count, scalars[index].isASCII, ("0"..."9").contains(scalars[index]) {
                index += 1
                count += 1
            }

            return count
        }

        mutating func string() throws -> String {
            try expect("\"")
            var result = String.UnicodeScalarView()
            while true {
                guard index < scalars.count else {
                    throw JSONError("Unterminated string.")
                }

                let scalar = scalars[index]
                index += 1
                switch scalar {
                case "\"":
                    return String(result)
                case "\\":
                    guard index < scalars.count else {
                        throw JSONError("Bad escape.")
                    }

                    let escape = scalars[index]
                    index += 1
                    switch escape {
                    case "\"": result.append("\"")
                    case "\\": result.append("\\")
                    case "/": result.append("/")
                    case "b": result.append("\u{08}")
                    case "f": result.append("\u{0C}")
                    case "n": result.append("\n")
                    case "r": result.append("\r")
                    case "t": result.append("\t")
                    case "u":
                        let unit = try hex4()
                        if (0xD800...0xDBFF).contains(unit) {
                            guard peek("\\"), index + 1 < scalars.count, scalars[index + 1] == "u" else {
                                throw JSONError("Lone surrogate.")
                            }

                            index += 2
                            let low = try hex4()
                            guard (0xDC00...0xDFFF).contains(low),
                                  let combined = Unicode.Scalar(0x10000 + ((unit - 0xD800) << 10) + (low - 0xDC00))
                            else {
                                throw JSONError("Lone surrogate.")
                            }

                            result.append(combined)
                        } else {
                            guard let decoded = Unicode.Scalar(unit) else {
                                throw JSONError("Lone surrogate.")
                            }

                            result.append(decoded)
                        }
                    default:
                        throw JSONError("Bad escape.")
                    }
                default:
                    guard scalar.value >= 0x20 else {
                        throw JSONError("Control character in string.")
                    }

                    result.append(scalar)
                }
            }
        }

        mutating func hex4() throws -> UInt32 {
            guard index + 4 <= scalars.count else {
                throw JSONError("Bad escape.")
            }

            var value: UInt32 = 0
            for _ in 0..<4 {
                guard let digit = Int(String(scalars[index]), radix: 16) else {
                    throw JSONError("Bad escape.")
                }

                value = value * 16 + UInt32(digit)
                index += 1
            }

            return value
        }
    }
}

// MARK: - Writing

enum JSONWriter {
    /// Compact output, like System.Text.Json's default.
    static func compact(_ value: JSONValue) -> String {
        var out = ""
        write(value, into: &out, indent: nil, level: 0)
        return out
    }

    /// Indented output with two spaces, like `WriteIndented = true`.
    static func indented(_ value: JSONValue) -> String {
        var out = ""
        write(value, into: &out, indent: "  ", level: 0)
        return out
    }

    private static func write(_ value: JSONValue, into out: inout String, indent: String?, level: Int) {
        switch value {
        case .null:
            out += "null"
        case let .bool(flag):
            out += flag ? "true" : "false"
        case let .number(text):
            out += text
        case let .string(text):
            writeString(text, into: &out)
        case let .array(items):
            if items.isEmpty {
                out += "[]"
                return
            }

            out += "["
            for (i, item) in items.enumerated() {
                if i > 0 {
                    out += ","
                }

                newline(&out, indent: indent, level: level + 1)
                write(item, into: &out, indent: indent, level: level + 1)
            }

            newline(&out, indent: indent, level: level)
            out += "]"
        case let .object(members):
            if members.isEmpty {
                out += "{}"
                return
            }

            out += "{"
            for (i, (key, item)) in members.enumerated() {
                if i > 0 {
                    out += ","
                }

                newline(&out, indent: indent, level: level + 1)
                writeString(key, into: &out)
                out += indent == nil ? ":" : ": "
                write(item, into: &out, indent: indent, level: level + 1)
            }

            newline(&out, indent: indent, level: level)
            out += "}"
        }
    }

    private static func newline(_ out: inout String, indent: String?, level: Int) {
        guard let indent else {
            return
        }

        out += "\n" + String(repeating: indent, count: level)
    }

    private static func writeString(_ text: String, into out: inout String) {
        out += "\""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            case "\u{08}": out += "\\b"
            case "\u{0C}": out += "\\f"
            default:
                if scalar.value < 0x20 {
                    out += "\\u" + pad4Hex(scalar.value)
                } else {
                    out.unicodeScalars.append(scalar)
                }
            }
        }

        out += "\""
    }

    private static func pad4Hex(_ value: UInt32) -> String {
        let hex = String(value, radix: 16, uppercase: true)
        return String(repeating: "0", count: max(0, 4 - hex.count)) + hex
    }
}
