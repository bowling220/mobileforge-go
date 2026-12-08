import Foundation
import SwiftUI

struct ForgeRuntimeError: LocalizedError {
  let message: String
  var errorDescription: String? { message }
}

@MainActor
final class ForgeEngine: ObservableObject {
  @Published var payload: ForgePayload
  @Published var state: [String: ForgeValue] = [:]
  @Published var currentScreen: String = ""
  @Published var history: [String] = []
  @Published var toastMessage: String? = nil
  @Published var runtimeError: String? = nil

  private var toastTask: Task<Void, Never>?

  init(payload: ForgePayload) {
    self.payload = payload
    load(payload: payload, preserveState: false)
  }

  func load(payload newPayload: ForgePayload, preserveState: Bool) {
    let previousState = self.state
    let previousScreen = self.currentScreen
    self.payload = newPayload
    self.runtimeError = nil

    var nextState = newPayload.initialState
    if preserveState {
      for (key, val) in previousState where nextState[key] != nil {
        nextState[key] = val
      }
    } else {
      let persisted = loadPersisted(id: newPayload.id)
      for key in newPayload.ast.persist ?? [] {
        if let saved = persisted[key] { nextState[key] = saved }
      }
    }
    self.state = nextState

    if preserveState, newPayload.ast.screens.contains(where: { $0.name == previousScreen }) {
      self.currentScreen = previousScreen
    } else {
      self.currentScreen = newPayload.ast.screens.first?.name ?? ""
      self.history = []
    }
  }

  func reset() {
    clearPersisted(id: payload.id)
    load(payload: payload, preserveState: false)
    showToast("State reset")
  }

  func themeColor(_ key: String, fallback: String) -> Color {
    if let expr = payload.ast.theme?[key],
       let val = try? evaluate(expr, locals: [:]),
       case .string(let hex) = val {
      return Color(hex: hex)
    }
    return Color(hex: fallback)
  }

  // MARK: - Persistence

  private func persistKey(id: String) -> String { "mobileforge.go.persist.\(id)" }

  private func loadPersisted(id: String) -> [String: ForgeValue] {
    guard let data = UserDefaults.standard.data(forKey: persistKey(id: id)),
          let decoded = try? JSONDecoder().decode([String: ForgeValue].self, from: data) else {
      return [:]
    }
    return decoded
  }

  private func savePersisted() {
    let keys = payload.ast.persist ?? []
    guard !keys.isEmpty else { return }
    var subset: [String: ForgeValue] = [:]
    for key in keys { if let val = state[key] { subset[key] = val } }
    if let data = try? JSONEncoder().encode(subset) {
      UserDefaults.standard.set(data, forKey: persistKey(id: payload.id))
    }
  }

  private func clearPersisted(id: String) {
    UserDefaults.standard.removeObject(forKey: persistKey(id: id))
  }

  // MARK: - Expression Evaluation

  func evaluate(_ expr: ForgeExpr?, locals: [String: ForgeValue], stateOverride: [String: ForgeValue]? = nil, depth: Int = 0) throws -> ForgeValue {
    guard let expr else { return .null }
    if depth > 120 { throw ForgeRuntimeError(message: "Expression nested too deeply.") }
    let activeState = stateOverride ?? state

    switch expr.kind {
    case "literal":
      return expr.value ?? .null
    case "ref":
      guard let name = expr.name else { throw ForgeRuntimeError(message: "Missing identifier.") }
      if let local = locals[name] { return local }
      if let s = activeState[name] { return s }
      throw ForgeRuntimeError(message: "Unknown name \"\(name)\".")
    case "array":
      let items = expr.items ?? []
      return .array(try items.map { try evaluate($0, locals: locals, stateOverride: activeState, depth: depth + 1) })
    case "object":
      var obj: [String: ForgeValue] = [:]
      for entry in expr.entries ?? [] {
        obj[entry.key] = try evaluate(entry.value, locals: locals, stateOverride: activeState, depth: depth + 1)
      }
      return .object(obj)
    case "property":
      let target = try evaluate(expr.object, locals: locals, stateOverride: activeState, depth: depth + 1)
      return try lookup(target, key: .string(expr.property ?? ""))
    case "index":
      let target = try evaluate(expr.object, locals: locals, stateOverride: activeState, depth: depth + 1)
      let idx = try evaluate(expr.index, locals: locals, stateOverride: activeState, depth: depth + 1)
      return try lookup(target, key: idx)
    case "unary":
      let v = try evaluate(expr.exprValue, locals: locals, stateOverride: activeState, depth: depth + 1)
      if expr.op == "!" { return .bool(!v.isTruthy) }
      return .number(-v.numberValue)
    case "binary":
      let op = expr.op ?? ""
      let left = try evaluate(expr.left, locals: locals, stateOverride: activeState, depth: depth + 1)
      if op == "&&" { return left.isTruthy ? try evaluate(expr.right, locals: locals, stateOverride: activeState, depth: depth + 1) : left }
      if op == "||" { return left.isTruthy ? left : try evaluate(expr.right, locals: locals, stateOverride: activeState, depth: depth + 1) }
      let right = try evaluate(expr.right, locals: locals, stateOverride: activeState, depth: depth + 1)
      switch op {
      case "+":
        if case .string = left { return .string(left.stringValue + right.stringValue) }
        if case .string = right { return .string(left.stringValue + right.stringValue) }
        return .number(left.numberValue + right.numberValue)
      case "-": return .number(left.numberValue - right.numberValue)
      case "*": return .number(left.numberValue * right.numberValue)
      case "/":
        let d = right.numberValue
        if d == 0 { throw ForgeRuntimeError(message: "Cannot divide by zero.") }
        return .number(left.numberValue / d)
      case "%":
        let d = right.numberValue
        if d == 0 { throw ForgeRuntimeError(message: "Cannot divide by zero.") }
        return .number(left.numberValue.truncatingRemainder(dividingBy: d))
      case "==": return .bool(left == right)
      case "!=": return .bool(left != right)
      case ">": return .bool(left.numberValue > right.numberValue)
      case "<": return .bool(left.numberValue < right.numberValue)
      case ">=": return .bool(left.numberValue >= right.numberValue)
      case "<=": return .bool(left.numberValue <= right.numberValue)
      default: return .null
      }
    case "call":
      let args = try (expr.args ?? []).map { try evaluate($0, locals: locals, stateOverride: activeState, depth: depth + 1) }
      return try callBuiltin(expr.name ?? "", args: args)
    default:
      return .null
    }
  }

  private func lookup(_ target: ForgeValue, key: ForgeValue) throws -> ForgeValue {
    switch target {
    case .array(let arr):
      if case .string("length") = key { return .number(Double(arr.count)) }
      let idx = Int(key.numberValue)
      guard idx >= 0 && idx < arr.count else { throw ForgeRuntimeError(message: "Index out of bounds.") }
      return arr[idx]
    case .string(let s):
      if case .string("length") = key { return .number(Double(s.count)) }
      let idx = Int(key.numberValue)
      guard idx >= 0 && idx < s.count else { throw ForgeRuntimeError(message: "Index out of bounds.") }
      let char = s[s.index(s.startIndex, offsetBy: idx)]
      return .string(String(char))
    case .object(let obj):
      let k = key.stringValue
      guard let v = obj[k] else { throw ForgeRuntimeError(message: "Property \"\(k)\" does not exist.") }
      return v
    default:
      throw ForgeRuntimeError(message: "Cannot access property on this value.")
    }
  }

  private func callBuiltin(_ name: String, args: [ForgeValue]) throws -> ForgeValue {
    switch name {
    case "len":
      guard let first = args.first else { return .number(0) }
      switch first {
      case .string(let s): return .number(Double(s.count))
      case .array(let a): return .number(Double(a.count))
      default: throw ForgeRuntimeError(message: "len needs a list or text.")
      }
    case "trim": return .string((args.first?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines))
    case "upper": return .string((args.first?.stringValue ?? "").uppercased())
    case "lower": return .string((args.first?.stringValue ?? "").lowercased())
    case "round":
      let val = args.first?.numberValue ?? 0
      let digits = args.count > 1 ? max(0, min(10, Int(args[1].numberValue))) : 0
      let factor = pow(10.0, Double(digits))
      return .number((val * factor).rounded() / factor)
    case "min":
      return .number(args.map(\.numberValue).min() ?? 0)
    case "max":
      return .number(args.map(\.numberValue).max() ?? 0)
    case "contains":
      guard args.count == 2 else { return .bool(false) }
      switch args[0] {
      case .string(let s): return .bool(s.contains(args[1].stringValue))
      case .array(let a): return .bool(a.contains(args[1]))
      default: return .bool(false)
      }
    case "number":
      guard let first = args.first else { return .number(0) }
      return .number(first.numberValue)
    case "text":
      return .string(args.first?.stringValue ?? "")
    case "isEmpty":
      guard let first = args.first else { return .bool(true) }
      switch first {
      case .null: return .bool(true)
      case .string(let s): return .bool(s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      case .array(let a): return .bool(a.isEmpty)
      case .object(let o): return .bool(o.isEmpty)
      default: return .bool(false)
      }
    case "abs": return .number(abs(args.first?.numberValue ?? 0))
    case "floor": return .number(floor(args.first?.numberValue ?? 0))
    case "ceil": return .number(ceil(args.first?.numberValue ?? 0))
    case "replace":
      guard args.count == 3 else { return .string("") }
      return .string(args[0].stringValue.replacingOccurrences(of: args[1].stringValue, with: args[2].stringValue))
    case "startsWith":
      guard args.count == 2 else { return .bool(false) }
      return .bool(args[0].stringValue.hasPrefix(args[1].stringValue))
    case "endsWith":
      guard args.count == 2 else { return .bool(false) }
      return .bool(args[0].stringValue.hasSuffix(args[1].stringValue))
    case "first":
      if case .array(let a) = args.first { return a.first ?? .null }
      return .null
    case "last":
      if case .array(let a) = args.first { return a.last ?? .null }
      return .null
    case "today":
      let f = ISO8601DateFormatter(); f.formatOptions = [.withFullDate]
      return .string(f.string(from: Date()))
    case "sumBy":
      guard case .array(let a) = args.first else { return .number(0) }
      let field = args.count > 1 ? args[1].stringValue : nil
      let total = a.reduce(0.0) { acc, item in
        if let field, case .object(let obj) = item { return acc + (obj[field]?.numberValue ?? 0) }
        return acc + item.numberValue
      }
      return .number(total)
    case "searchBy":
      guard args.count == 3, case .array(let a) = args[0] else { return .array([]) }
      let field = args[1].stringValue
      let q = args[2].stringValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
      if q.isEmpty { return .array(a) }
      return .array(a.filter { item in
        if case .object(let obj) = item { return (obj[field]?.stringValue ?? "").lowercased().contains(q) }
        return item.stringValue.lowercased().contains(q)
      })
    default:
      throw ForgeRuntimeError(message: "Unknown function \"\(name)\".")
    }
  }

  func interpolate(_ text: String, locals: [String: ForgeValue]) -> String {
    guard text.contains("{") else { return text }
    var result = ""
    var i = text.startIndex
    while i < text.endIndex {
      if text[i] == "{", let close = text[i...].firstIndex(of: "}") {
        let inner = String(text[text.index(after: i)..<close]).trimmingCharacters(in: .whitespaces)
        if let evaluated = evalSimpleInline(inner, locals: locals) {
          result += evaluated.stringValue
        } else {
          result += "{\(inner)}"
        }
        i = text.index(after: close)
      } else {
        result.append(text[i])
        i = text.index(after: i)
      }
    }
    return result
  }

  private func evalSimpleInline(_ exprText: String, locals: [String: ForgeValue]) -> ForgeValue? {
    // Handles identifiers, member paths (a.b), len(x), and simple + 1 / - 1 arithmetic in string interpolation
    if let local = locals[exprText] { return local }
    if let s = state[exprText] { return s }
    if exprText.hasPrefix("len(") && exprText.hasSuffix(")") {
      let inner = String(exprText.dropFirst(4).dropLast())
      if let v = evalSimpleInline(inner, locals: locals) {
        return try? callBuiltin("len", args: [v])
      }
    }
    if exprText.contains(".") {
      let parts = exprText.split(separator: ".").map(String.init)
      if var cur = evalSimpleInline(parts[0], locals: locals) {
        for part in parts.dropFirst() {
          if let next = try? lookup(cur, key: .string(part)) { cur = next } else { return nil }
        }
        return cur
      }
    }
    if let plusRange = exprText.range(of: " + ") {
      let lhs = String(exprText[..<plusRange.lowerBound]).trimmingCharacters(in: .whitespaces)
      let rhs = String(exprText[plusRange.upperBound...]).trimmingCharacters(in: .whitespaces)
      let a = evalSimpleInline(lhs, locals: locals)?.numberValue ?? Double(lhs)
      let b = evalSimpleInline(rhs, locals: locals)?.numberValue ?? Double(rhs)
      if let a, let b { return .number(a + b) }
    }
    return nil
  }

  func displayText(_ expr: ForgeExpr?, locals: [String: ForgeValue]) -> String {
    guard let val = try? evaluate(expr, locals: locals) else { return "" }
    if case .string(let s) = val { return interpolate(s, locals: locals) }
    return val.stringValue
  }

  // MARK: - Transactional Action Execution

  func runActions(_ actions: [ForgeAction], locals: [String: ForgeValue]) {
    if containsAsync(actions) {
      Task { await runActionsAsync(actions, locals: locals) }
      return
    }
    var draftState = state
    var effects: [(String, String)] = []
    var steps = 0

    func exec(_ block: [ForgeAction], scope: [String: ForgeValue], callDepth: Int) throws {
      if callDepth > 30 { throw ForgeRuntimeError(message: "Named actions exceeded call limit.") }
      for action in block {
        steps += 1
        if steps > 5000 { throw ForgeRuntimeError(message: "Action exceeded step limit.") }
        switch action.kind {
        case "assign":
          guard let name = action.name, draftState[name] != nil else {
            throw ForgeRuntimeError(message: "Unknown state \"\(action.name ?? "")\".")
          }
          let v = try evaluate(action.value, locals: scope, stateOverride: draftState)
          switch action.op {
          case "=": draftState[name] = v
          case "+=": draftState[name] = .number((draftState[name]?.numberValue ?? 0) + v.numberValue)
          case "-=": draftState[name] = .number((draftState[name]?.numberValue ?? 0) - v.numberValue)
          default: break
          }
        case "if":
          let cond = try evaluate(action.condition, locals: scope, stateOverride: draftState)
          if cond.isTruthy {
            try exec(action.children ?? [], scope: scope, callDepth: callDepth)
          } else {
            try exec(action.otherwise ?? [], scope: scope, callDepth: callDepth)
          }
        case "go":
          let target = try evaluate(action.args?.first, locals: scope, stateOverride: draftState).stringValue
          guard payload.ast.screens.contains(where: { $0.name == target }) else {
            throw ForgeRuntimeError(message: "Screen \"\(target)\" does not exist.")
          }
          effects.append(("go", target))
        case "back":
          effects.append(("back", ""))
        case "notify":
          let msg = try evaluate(action.args?.first, locals: scope, stateOverride: draftState).stringValue
          effects.append(("notify", interpolate(msg, locals: scope)))
        case "append":
          guard let listName = action.args?.first?.name, case .array(var arr) = draftState[listName] else {
            throw ForgeRuntimeError(message: "append target must be a list.")
          }
          let item = try evaluate(action.args?[safe: 1], locals: scope, stateOverride: draftState)
          arr.append(item)
          draftState[listName] = .array(arr)
        case "remove":
          guard let listName = action.args?.first?.name, case .array(var arr) = draftState[listName] else {
            throw ForgeRuntimeError(message: "remove target must be a list.")
          }
          let idx = Int(try evaluate(action.args?[safe: 1], locals: scope, stateOverride: draftState).numberValue)
          guard idx >= 0 && idx < arr.count else { throw ForgeRuntimeError(message: "Index out of bounds.") }
          arr.remove(at: idx)
          draftState[listName] = .array(arr)
        case "update":
          guard let listName = action.args?.first?.name, case .array(var arr) = draftState[listName] else {
            throw ForgeRuntimeError(message: "update target must be a list.")
          }
          let idx = Int(try evaluate(action.args?[safe: 1], locals: scope, stateOverride: draftState).numberValue)
          guard idx >= 0 && idx < arr.count else { throw ForgeRuntimeError(message: "Index out of bounds.") }
          let replacement = try evaluate(action.args?[safe: 2], locals: scope, stateOverride: draftState)
          arr[idx] = replacement
          draftState[listName] = .array(arr)
        case "callAction":
          guard let name = action.name, let def = payload.ast.actions?[name] else {
            throw ForgeRuntimeError(message: "Unknown action \"\(action.name ?? "")\".")
          }
          let evalArgs = try (action.args ?? []).map { try evaluate($0, locals: scope, stateOverride: draftState) }
          var nextScope = scope
          for (idx, param) in def.params.enumerated() where idx < evalArgs.count {
            nextScope[param] = evalArgs[idx]
          }
          try exec(def.actions, scope: nextScope, callDepth: callDepth + 1)
        default:
          break
        }
      }
    }

    do {
      try exec(actions, scope: locals, callDepth: 0)
      self.state = draftState
      self.runtimeError = nil
      savePersisted()
      for (kind, value) in effects {
        if kind == "go" {
          history.append(currentScreen)
          currentScreen = value
        } else if kind == "back" {
          if let prev = history.popLast() { currentScreen = prev }
        } else if kind == "notify" {
          showToast(value)
        }
      }
    } catch {
      self.runtimeError = error.localizedDescription
    }
  }

  private func containsAsync(_ block: [ForgeAction], seen: Set<String> = []) -> Bool {
    for a in block {
      if a.kind == "fetch" { return true }
      if a.kind == "if", containsAsync(a.children ?? [], seen: seen) || containsAsync(a.otherwise ?? [], seen: seen) { return true }
      if a.kind == "try", containsAsync(a.tryBody ?? [], seen: seen) || containsAsync(a.catchBody ?? [], seen: seen) { return true }
      if a.kind == "callAction", let name = a.name, !seen.contains(name), let def = payload.ast.actions?[name] {
        var next = seen; next.insert(name)
        if containsAsync(def.actions, seen: next) { return true }
      }
    }
    return false
  }

  func runActionsAsync(_ actions: [ForgeAction], locals: [String: ForgeValue]) async {
    var steps = 0
    func execAsync(_ block: [ForgeAction], scope: [String: ForgeValue], callDepth: Int) async throws {
      if callDepth > 30 { throw ForgeRuntimeError(message: "Named actions exceeded call limit.") }
      for action in block {
        steps += 1
        if steps > 5000 { throw ForgeRuntimeError(message: "Action exceeded step limit.") }
        switch action.kind {
        case "assign":
          guard let name = action.name, state[name] != nil else { throw ForgeRuntimeError(message: "Unknown state \"\(action.name ?? "")\".") }
          let v = try evaluate(action.value, locals: scope)
          switch action.op {
          case "=": state[name] = v
          case "+=": state[name] = .number((state[name]?.numberValue ?? 0) + v.numberValue)
          case "-=": state[name] = .number((state[name]?.numberValue ?? 0) - v.numberValue)
          default: break
          }
          savePersisted()
        case "if":
          let cond = try evaluate(action.condition, locals: scope)
          try await execAsync(cond.isTruthy ? (action.children ?? []) : (action.otherwise ?? []), scope: scope, callDepth: callDepth)
        case "try":
          do {
            try await execAsync(action.tryBody ?? [], scope: scope, callDepth: callDepth)
          } catch {
            var catchScope = scope
            catchScope[action.catchVar ?? "error"] = .object(["message": .string(error.localizedDescription), "status": .number(0)])
            try await execAsync(action.catchBody ?? [], scope: catchScope, callDepth: callDepth)
          }
        case "fetch":
          guard let args = action.args, args.count >= 6, let target = args[5].name else {
            throw ForgeRuntimeError(message: "Invalid fetch action.")
          }
          let method = try evaluate(args[0], locals: scope).stringValue.uppercased()
          let rawUrl = interpolate(try evaluate(args[1], locals: scope).stringValue, locals: scope)
          let bodyVal = try evaluate(args[2], locals: scope)
          let headersVal = try evaluate(args[3], locals: scope)
          let timeoutMs = max(1000, try evaluate(args[4], locals: scope).numberValue)
          guard let url = URL(string: rawUrl), ["http", "https"].contains(url.scheme?.lowercased() ?? "") else {
            throw ForgeRuntimeError(message: "Invalid URL \"\(rawUrl)\".")
          }
          var req = URLRequest(url: url)
          req.httpMethod = method.isEmpty ? "GET" : method
          req.timeoutInterval = timeoutMs / 1000.0
          if case .object(let hObj) = headersVal {
            for (k, v) in hObj { req.setValue(v.stringValue, forHTTPHeaderField: k) }
          }
          if bodyVal != .null {
            req.httpBody = try? JSONEncoder().encode(bodyVal)
            if req.value(forHTTPHeaderField: "Content-Type") == nil { req.setValue("application/json", forHTTPHeaderField: "Content-Type") }
          }
          let (data, response) = try await SparkSafeSession.shared.perform(request: req)
          if data.count > 5 * 1024 * 1024 {
            throw ForgeRuntimeError(message: "Response exceeded 5 MB safety limit.")
          }
          if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw ForgeRuntimeError(message: "HTTP \(http.statusCode)")
          }
          if let decoded = try? JSONDecoder().decode(ForgeValue.self, from: data) {
            state[target] = decoded
          } else {
            state[target] = .string(String(data: data, encoding: .utf8) ?? "")
          }
          savePersisted()
        case "go":
          let target = try evaluate(action.args?.first, locals: scope).stringValue
          guard payload.ast.screens.contains(where: { $0.name == target }) else { throw ForgeRuntimeError(message: "Screen \"\(target)\" does not exist.") }
          history.append(currentScreen); currentScreen = target
        case "back":
          if let prev = history.popLast() { currentScreen = prev }
        case "notify":
          let msg = try evaluate(action.args?.first, locals: scope).stringValue
          showToast(interpolate(msg, locals: scope))
        case "callAction":
          guard let name = action.name, let def = payload.ast.actions?[name] else { throw ForgeRuntimeError(message: "Unknown action \"\(action.name ?? "")\".") }
          let evalArgs = try (action.args ?? []).map { try evaluate($0, locals: scope) }
          var nextScope = scope
          for (idx, param) in def.params.enumerated() where idx < evalArgs.count { nextScope[param] = evalArgs[idx] }
          try await execAsync(def.actions, scope: nextScope, callDepth: callDepth + 1)
        default:
          break
        }
      }
    }
    do {
      try await execAsync(actions, scope: locals, callDepth: 0)
      self.runtimeError = nil
    } catch {
      self.runtimeError = error.localizedDescription
    }
  }

  func setStateValue(_ key: String, _ value: ForgeValue) {
    state[key] = value
    savePersisted()
  }

  func showToast(_ message: String) {
    toastTask?.cancel()
    withAnimation { toastMessage = message }
    toastTask = Task {
      try? await Task.sleep(nanoseconds: 2_400_000_000)
      if !Task.isCancelled {
        withAnimation { self.toastMessage = nil }
      }
    }
  }
}

private final class SparkSafeSession: NSObject, URLSessionTaskDelegate {
  static let shared = SparkSafeSession()
  private let sensitiveHeaders: Set<String> = ["authorization", "cookie", "proxy-authorization", "x-api-key"]

  func perform(request: URLRequest) async throws -> (Data, URLResponse) {
    let session = URLSession(configuration: .ephemeral, delegate: self, delegateQueue: nil)
    defer { session.finishTasksAndInvalidate() }
    return try await session.data(for: request)
  }

  func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
    guard let nextUrl = request.url, ["http", "https"].contains(nextUrl.scheme?.lowercased() ?? "") else {
      completionHandler(nil); return
    }
    var cleanReq = request
    if let orig = task.originalRequest?.url, orig.host != nextUrl.host || orig.scheme != nextUrl.scheme || orig.port != nextUrl.port {
      if let fields = cleanReq.allHTTPHeaderFields {
        for key in fields.keys where sensitiveHeaders.contains(key.lowercased()) {
          cleanReq.setValue(nil, forHTTPHeaderField: key)
        }
      }
    }
    completionHandler(cleanReq)
  }
}

private extension Array {
  subscript(safe index: Int) -> Element? {
    indices.contains(index) ? self[index] : nil
  }
}

extension Color {
  init(hex: String) {
    let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
    var int: UInt64 = 0
    Scanner(string: cleaned).scanHexInt64(&int)
    let r, g, b: UInt64
    switch cleaned.count {
    case 6: (r, g, b) = ((int >> 16) & 0xFF, (int >> 8) & 0xFF, int & 0xFF)
    case 3: (r, g, b) = (((int >> 8) & 0xF) * 17, ((int >> 4) & 0xF) * 17, (int & 0xF) * 17)
    default: (r, g, b) = (17, 24, 19)
    }
    self.init(.sRGB, red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255, opacity: 1)
  }
}
