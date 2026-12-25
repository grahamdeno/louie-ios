import Foundation

/// A JSON value. The engine reads and writes a player's backup as `Json`, so a field it does not know
/// can be kept and written back unchanged.
public enum Json: Equatable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([Json])
    case object([String: Json])
}

public struct JsonError: Error, CustomStringConvertible {
    public let description: String
    init(_ text: String) { description = text }
}

extension Json {
    public static func num(_ n: Int) -> Json { .number(Double(n)) }

    public var isNull: Bool { if case .null = self { return true }; return false }
    public var stringValue: String? { if case .string(let s) = self { return s }; return nil }
    public var numberValue: Double? { if case .number(let d) = self { return d }; return nil }
    public var boolValue: Bool? { if case .bool(let b) = self { return b }; return nil }
    public var arrayValue: [Json]? { if case .array(let a) = self { return a }; return nil }
    public var objectValue: [String: Json]? { if case .object(let o) = self { return o }; return nil }
    /// The number as an Int when it is a whole number.
    public var intValue: Int? {
        if case .number(let d) = self, d == d.rounded(), abs(d) < 9e15 { return Int(d) }
        return nil
    }

    public subscript(key: String) -> Json? {
        if case .object(let o) = self { return o[key] }
        return nil
    }

    public subscript(index: Int) -> Json? {
        if case .array(let a) = self, index >= 0, index < a.count { return a[index] }
        return nil
    }

    public static func parse(_ text: String) throws -> Json {
        var p = JsonParser(bytes: Array(text.utf8))
        p.skipSpace()
        let v = try p.value()
        p.skipSpace()
        if p.i != p.bytes.count { throw JsonError("extra text at \(p.i)") }
        return v
    }

    /// JSON text, keys in sorted order so the same value always writes the same text.
    public func stringify() -> String {
        var out = ""
        write(&out)
        return out
    }

    func write(_ out: inout String) {
        switch self {
        case .null: out += "null"
        case .bool(let b): out += b ? "true" : "false"
        case .number(let d): out += jsNumberString(d)
        case .string(let s): writeJsonString(s, &out)
        case .array(let a):
            out += "["
            for (k, v) in a.enumerated() {
                if k > 0 { out += "," }
                v.write(&out)
            }
            out += "]"
        case .object(let o):
            out += "{"
            var first = true
            for key in o.keys.sorted() {
                if !first { out += "," }
                first = false
                writeJsonString(key, &out)
                out += ":"
                o[key]?.write(&out)
            }
            out += "}"
        }
    }
}

/// A number the way JavaScript prints it for the whole numbers a backup holds.
func jsNumberString(_ d: Double) -> String {
    if d.isNaN || d.isInfinite { return "null" }
    if d == d.rounded() && abs(d) < 1e15 { return String(Int64(d)) }
    return "\(d)"
}

private func writeJsonString(_ s: String, _ out: inout String) {
    out += "\""
    for scalar in s.unicodeScalars {
        switch scalar.value {
        case 0x22: out += "\\\""
        case 0x5C: out += "\\\\"
        case 0x08: out += "\\b"
        case 0x0C: out += "\\f"
        case 0x0A: out += "\\n"
        case 0x0D: out += "\\r"
        case 0x09: out += "\\t"
        case 0..<0x20:
            let hex = String(scalar.value, radix: 16)
            out += "\\u" + String(repeating: "0", count: 4 - hex.count) + hex
        default: out.unicodeScalars.append(scalar)
        }
    }
    out += "\""
}

/// How deep arrays and objects may nest. A damaged file past this is refused, not read.
public let jsonMaxDepth = 512

struct JsonParser {
    let bytes: [UInt8]
    var i = 0
    var depth = 0

    init(bytes: [UInt8]) { self.bytes = bytes }

    mutating func skipSpace() {
        while i < bytes.count, bytes[i] == 32 || bytes[i] == 9 || bytes[i] == 10 || bytes[i] == 13 { i += 1 }
    }

    mutating func value() throws -> Json {
        guard i < bytes.count else { throw JsonError("unexpected end") }
        switch bytes[i] {
        case 0x7B: return try object()
        case 0x5B: return try array()
        case 0x22: return .string(try string())
        case 0x74: try word("true"); return .bool(true)
        case 0x66: try word("false"); return .bool(false)
        case 0x6E: try word("null"); return .null
        default: return try number()
        }
    }

    mutating func word(_ w: String) throws {
        let u = Array(w.utf8)
        guard i + u.count <= bytes.count, Array(bytes[i..<(i + u.count)]) == u else { throw JsonError("bad word at \(i)") }
        i += u.count
    }

    mutating func number() throws -> Json {
        let start = i
        while i < bytes.count {
            let b = bytes[i]
            if (b >= 48 && b <= 57) || b == 45 || b == 43 || b == 46 || b == 101 || b == 69 { i += 1 } else { break }
        }
        guard i > start, let d = Double(String(decoding: bytes[start..<i], as: UTF8.self)) else { throw JsonError("bad number at \(start)") }
        return .number(d)
    }

    mutating func array() throws -> Json {
        depth += 1
        defer { depth -= 1 }
        if depth > jsonMaxDepth { throw JsonError("nested deeper than \(jsonMaxDepth)") }
        i += 1
        var out: [Json] = []
        skipSpace()
        if i < bytes.count, bytes[i] == 0x5D { i += 1; return .array(out) }
        while true {
            skipSpace()
            out.append(try value())
            skipSpace()
            guard i < bytes.count else { throw JsonError("unterminated array") }
            if bytes[i] == 0x2C { i += 1; continue }
            if bytes[i] == 0x5D { i += 1; return .array(out) }
            throw JsonError("bad array at \(i)")
        }
    }

    mutating func object() throws -> Json {
        depth += 1
        defer { depth -= 1 }
        if depth > jsonMaxDepth { throw JsonError("nested deeper than \(jsonMaxDepth)") }
        i += 1
        var out: [String: Json] = [:]
        skipSpace()
        if i < bytes.count, bytes[i] == 0x7D { i += 1; return .object(out) }
        while true {
            skipSpace()
            guard i < bytes.count, bytes[i] == 0x22 else { throw JsonError("bad key at \(i)") }
            let key = try string()
            skipSpace()
            guard i < bytes.count, bytes[i] == 0x3A else { throw JsonError("missing colon at \(i)") }
            i += 1
            skipSpace()
            out[key] = try value()
            skipSpace()
            guard i < bytes.count else { throw JsonError("unterminated object") }
            if bytes[i] == 0x2C { i += 1; continue }
            if bytes[i] == 0x7D { i += 1; return .object(out) }
            throw JsonError("bad object at \(i)")
        }
    }

    static func flush(_ run: inout [UInt8], _ units: inout [UInt16]) {
        if run.isEmpty { return }
        units.append(contentsOf: Array(String(decoding: run, as: UTF8.self).utf16))
        run = []
    }

    mutating func hex4() throws -> UInt16 {
        guard i + 4 <= bytes.count else { throw JsonError("short escape") }
        var v: UInt16 = 0
        for _ in 0..<4 {
            let b = bytes[i]
            var d: UInt16
            if b >= 48 && b <= 57 { d = UInt16(b - 48) }
            else if b >= 97 && b <= 102 { d = UInt16(b - 97 + 10) }
            else if b >= 65 && b <= 70 { d = UInt16(b - 65 + 10) }
            else { throw JsonError("bad hex at \(i)") }
            v = v * 16 + d
            i += 1
        }
        return v
    }

    mutating func string() throws -> String {
        i += 1
        var units: [UInt16] = []
        var run: [UInt8] = []
        while true {
            guard i < bytes.count else { throw JsonError("unterminated string") }
            let b = bytes[i]
            if b == 0x22 {
                i += 1
                JsonParser.flush(&run, &units)
                return String(decoding: units, as: UTF16.self)
            }
            if b == 0x5C {
                JsonParser.flush(&run, &units)
                i += 1
                guard i < bytes.count else { throw JsonError("bad escape") }
                let e = bytes[i]
                i += 1
                switch e {
                case 0x22: units.append(0x22)
                case 0x5C: units.append(0x5C)
                case 0x2F: units.append(0x2F)
                case 0x62: units.append(0x08)
                case 0x66: units.append(0x0C)
                case 0x6E: units.append(0x0A)
                case 0x72: units.append(0x0D)
                case 0x74: units.append(0x09)
                case 0x75: units.append(try hex4())
                default: throw JsonError("bad escape at \(i)")
                }
                continue
            }
            run.append(b)
            i += 1
        }
    }
}
