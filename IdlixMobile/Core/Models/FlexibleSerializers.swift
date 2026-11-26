import Foundation

@propertyWrapper
public struct FlexibleString: Codable, Sendable, Hashable {
    public var wrappedValue: String?

    public init(wrappedValue: String? = nil) {
        self.wrappedValue = wrappedValue
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            wrappedValue = nil
        } else if let str = try? container.decode(String.self) {
            wrappedValue = str
        } else if let dbl = try? container.decode(Double.self) {
            wrappedValue = String(dbl)
        } else if let int = try? container.decode(Int.self) {
            wrappedValue = String(int)
        } else if let int64 = try? container.decode(Int64.self) {
            wrappedValue = String(int64)
        } else if let bool = try? container.decode(Bool.self) {
            wrappedValue = String(bool)
        } else {
            wrappedValue = nil
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(wrappedValue)
    }
}

public enum FlexibleInt: Codable, Sendable, Hashable {
    case int(Int)

    public var value: Int {
        switch self {
        case .int(let v): return v
        }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let i = try? container.decode(Int.self) {
            self = .int(i)
        } else if let s = try? container.decode(String.self), let i = Int(s) {
            self = .int(i)
        } else if let d = try? container.decode(Double.self) {
            self = .int(Int(d))
        } else {
            self = .int(0)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(value)
    }
}
