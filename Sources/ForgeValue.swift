import Foundation

// MARK: - Dynamic Forge Value (JSON-compatible)

enum ForgeValue: Equatable, Codable {
  case null
  case bool(Bool)
  case number(Double)
  case string(String)
  case array([ForgeValue])
  case object([String: ForgeValue])

  init(from decoder: Decoder) throws {
    let container = try decoder.singleValueContainer()
    if container.decodeNil() {
      self = .null
    } else if let b = try? container.decode(Bool.self) {
      self = .bool(b)
    } else if let n = try? container.decode(Double.self) {
      self = .number(n)
    } else if let s = try? container.decode(String.self) {
      self = .string(s)
    } else if let arr = try? container.decode([ForgeValue].self) {
      self = .array(arr)
    } else if let obj = try? container.decode([String: ForgeValue].self) {
      self = .object(obj)
    } else {
      self = .null
    }
  }

  func encode(to encoder: Encoder) throws {
    var container = encoder.singleValueContainer()
    switch self {
    case .null: try container.encodeNil()
    case .bool(let b): try container.encode(b)
    case .number(let n): try container.encode(n)
    case .string(let s): try container.encode(s)
    case .array(let a): try container.encode(a)
    case .object(let o): try container.encode(o)
    }
  }

  var isTruthy: Bool {
    switch self {
    case .null: return false
    case .bool(let b): return b
    case .number(let n): return n != 0 && !n.isNaN
    case .string(let s): return !s.isEmpty
    case .array, .object: return true
    }
  }

  var numberValue: Double {
    switch self {
    case .number(let n): return n
    case .string(let s): return Double(s.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
    case .bool(let b): return b ? 1 : 0
    default: return 0
    }
  }

  var stringValue: String {
    switch self {
    case .null: return ""
    case .bool(let b): return b ? "true" : "false"
    case .number(let n):
      if n.isFinite && n.rounded() == n { return String(Int64(n)) }
      return String(n)
    case .string(let s): return s
    case .array(let a): return "[\(a.map(\.stringValue).joined(separator: ", "))]"
    case .object(let o):
      let pairs = o.sorted(by: { $0.key < $1.key }).map { "\($0.key): \($0.value.stringValue)" }
      return "{\(pairs.joined(separator: ", "))}"
    }
  }
}

// MARK: - Forge AST Payload (matches MobileForge Studio /app.json)

struct ForgePayload: Decodable {
  let version: Int
  let id: String
  let name: String
  let ast: ForgeAST
  let initialState: [String: ForgeValue]
}

struct ForgeAST: Decodable {
  let name: String
  let theme: [String: ForgeExpr]?
  let screens: [ForgeScreen]
  let persist: [String]?
  let components: [String: ForgeComponentDef]?
  let actions: [String: ForgeActionDef]?
}

struct ForgeScreen: Decodable {
  let name: String
  let children: [ForgeNode]
}

struct ForgeComponentDef: Decodable {
  let name: String
  let params: [String]
  let children: [ForgeNode]
}

struct ForgeActionDef: Decodable {
  let name: String
  let params: [String]
  let actions: [ForgeAction]
}

struct ForgeObjectEntry: Decodable {
  let key: String
  let value: ForgeExpr
}

final class ForgeExpr: Decodable {
  let kind: String
  let value: ForgeValue?
  let name: String?
  let items: [ForgeExpr]?
  let entries: [ForgeObjectEntry]?
  let object: ForgeExpr?
  let property: String?
  let index: ForgeExpr?
  let op: String?
  let left: ForgeExpr?
  let right: ForgeExpr?
  let exprValue: ForgeExpr?
  let args: [ForgeExpr]?

  private enum CodingKeys: String, CodingKey {
    case kind, value, name, items, entries, object, property, index, op, left, right, args
  }

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    kind = try c.decode(String.self, forKey: .kind)
    name = try c.decodeIfPresent(String.self, forKey: .name)
    items = try c.decodeIfPresent([ForgeExpr].self, forKey: .items)
    entries = try c.decodeIfPresent([ForgeObjectEntry].self, forKey: .entries)
    object = try c.decodeIfPresent(ForgeExpr.self, forKey: .object)
    property = try c.decodeIfPresent(String.self, forKey: .property)
    index = try c.decodeIfPresent(ForgeExpr.self, forKey: .index)
    op = try c.decodeIfPresent(String.self, forKey: .op)
    left = try c.decodeIfPresent(ForgeExpr.self, forKey: .left)
    right = try c.decodeIfPresent(ForgeExpr.self, forKey: .right)
    args = try c.decodeIfPresent([ForgeExpr].self, forKey: .args)
    if kind == "unary" {
      exprValue = try c.decodeIfPresent(ForgeExpr.self, forKey: .value)
      value = nil
    } else {
      exprValue = nil
      value = try c.decodeIfPresent(ForgeValue.self, forKey: .value)
    }
  }
}

final class ForgeAction: Decodable {
  let kind: String
  let name: String?
  let op: String?
  let value: ForgeExpr?
  let condition: ForgeExpr?
  let children: [ForgeAction]?
  let otherwise: [ForgeAction]?
  let tryBody: [ForgeAction]?
  let catchVar: String?
  let catchBody: [ForgeAction]?
  let args: [ForgeExpr]?
}

final class ForgeNode: Decodable, Identifiable {
  let id: Int
  let type: String
  let value: ForgeExpr?
  let props: [String: ForgeExpr]?
  let children: [ForgeNode]?
  let otherwise: [ForgeNode]?
  let actions: [ForgeAction]?
  let events: [String: [ForgeAction]]?
  let condition: ForgeExpr?
  let variable: String?
  let source: ForgeExpr?
  let name: String?
}
