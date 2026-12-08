import SwiftUI
import UIKit

struct ForgeAppView: View {
  @ObservedObject var engine: ForgeEngine

  private var accent: Color { engine.themeColor("accent", fallback: "#b9f66b") }
  private var background: Color { engine.themeColor("background", fallback: "#111813") }
  private var surface: Color { engine.themeColor("surface", fallback: "#202a22") }
  private var text: Color { engine.themeColor("text", fallback: "#f4f7ef") }

  var body: some View {
    ZStack(alignment: .bottom) {
      background.ignoresSafeArea()

      if let screen = engine.payload.ast.screens.first(where: { $0.name == engine.currentScreen }) {
        ScrollView {
          VStack(alignment: .leading, spacing: 16) {
            ForEach(screen.children) { node in
              ForgeNodeView(
                node: node,
                engine: engine,
                locals: [:],
                depth: 0,
                accent: accent,
                background: background,
                surface: surface,
                text: text
              )
            }
          }
          .padding(20)
        }
      } else {
        Text("No screen named \"\(engine.currentScreen)\"")
          .foregroundStyle(text.opacity(0.7))
      }

      VStack(spacing: 8) {
        if let err = engine.runtimeError {
          Text(err)
            .font(.system(size: 13, weight: .medium))
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Color(hex: "#492824"))
            .foregroundStyle(Color(hex: "#ffe4dd"))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        if let toast = engine.toastMessage {
          Text(toast)
            .font(.system(size: 14, weight: .semibold))
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(surface)
            .foregroundStyle(text)
            .clipShape(Capsule())
            .shadow(radius: 8)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
      }
      .padding(.bottom, 20)
      .padding(.horizontal, 16)
    }
    .preferredColorScheme(.dark)
  }
}

struct ForgeNodeView: View {
  let node: ForgeNode
  @ObservedObject var engine: ForgeEngine
  let locals: [String: ForgeValue]
  let depth: Int
  let accent: Color
  let background: Color
  let surface: Color
  let text: Color

  private func prop(_ key: String) -> ForgeValue? {
    guard let expr = node.props?[key] else { return nil }
    return try? engine.evaluate(expr, locals: locals)
  }

  private func numProp(_ key: String, default def: CGFloat) -> CGFloat {
    guard let v = prop(key) else { return def }
    return CGFloat(v.numberValue)
  }

  private func strProp(_ key: String) -> String? {
    guard let v = prop(key), case .string(let s) = v else { return nil }
    return s
  }

  private func boolProp(_ key: String) -> Bool {
    prop(key)?.isTruthy ?? false
  }

  private func bindName() -> String? {
    node.props?["bind"]?.name
  }

  private func horizontalAlign(_ value: String?) -> HorizontalAlignment {
    switch value {
    case "center": return .center
    case "end": return .trailing
    default: return .leading
    }
  }

  private func verticalAlign(_ value: String?) -> VerticalAlignment {
    switch value {
    case "center": return .center
    case "end": return .bottom
    default: return .top
    }
  }

  private func fontWeight(_ weight: Double) -> Font.Weight {
    if weight >= 700 { return .bold }
    if weight >= 600 { return .semibold }
    if weight >= 500 { return .medium }
    return .regular
  }

  var body: some View {
    if depth > 40 {
      EmptyView()
    } else {
      content
    }
  }

  @ViewBuilder
  private var content: some View {
    switch node.type {
    case "if":
      let passed = (try? engine.evaluate(node.condition, locals: locals).isTruthy) ?? false
      if passed {
        ForEach(node.children ?? []) { child in
          childView(child, locals: locals)
        }
      } else {
        ForEach(node.otherwise ?? []) { child in
          childView(child, locals: locals)
        }
      }

    case "each":
      let list: [ForgeValue] = {
        if let val = try? engine.evaluate(node.source, locals: locals), case .array(let arr) = val { return arr }
        return []
      }()
      ForEach(Array(list.enumerated()), id: \.offset) { idx, item in
        var nextLocals = locals
        let _ = {
          if let vName = node.variable { nextLocals[vName] = item }
          nextLocals["index"] = .number(Double(idx))
        }()
        ForEach(node.children ?? []) { child in
          childView(child, locals: nextLocals)
        }
      }

    case "use":
      if let compName = node.name, let def = engine.payload.ast.components?[compName] {
        let compLocals: [String: ForgeValue] = {
          var map: [String: ForgeValue] = [:]
          for param in def.params {
            if let expr = node.props?[param], let val = try? engine.evaluate(expr, locals: locals) {
              map[param] = val
            }
          }
          return map
        }()
        ForEach(def.children) { child in
          childView(child, locals: compLocals)
        }
      }

    case "stack":
      VStack(alignment: horizontalAlign(strProp("align")), spacing: numProp("spacing", default: 12)) {
        ForEach(node.children ?? []) { child in
          childView(child, locals: locals)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(numProp("padding", default: 0))

    case "row":
      let between = strProp("justify") == "between"
      let kids = node.children ?? []
      HStack(alignment: verticalAlign(strProp("align")), spacing: numProp("spacing", default: 10)) {
        ForEach(Array(kids.enumerated()), id: \.element.id) { idx, child in
          childView(child, locals: locals)
          if between && idx < kids.count - 1 {
            Spacer(minLength: 8)
          }
        }
      }
      .padding(numProp("padding", default: 0))

    case "card":
      let bg = strProp("background").map(Color.init(hex:)) ?? surface
      VStack(alignment: .leading, spacing: numProp("spacing", default: 12)) {
        ForEach(node.children ?? []) { child in
          childView(child, locals: locals)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(numProp("padding", default: 16))
      .background(bg)
      .clipShape(RoundedRectangle(cornerRadius: numProp("radius", default: 16), style: .continuous))

    case "scroll":
      ScrollView {
        VStack(alignment: .leading, spacing: 12) {
          ForEach(node.children ?? []) { child in
            childView(child, locals: locals)
          }
        }
      }

    case "grid":
      let cols = max(1, Int(numProp("columns", default: 2)))
      let spacing = numProp("spacing", default: 12)
      LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: spacing), count: cols), spacing: spacing) {
        ForEach(node.children ?? []) { child in
          childView(child, locals: locals)
        }
      }

    case "text":
      let fg = strProp("color").map(Color.init(hex:)) ?? (boolProp("muted") ? text.opacity(0.65) : text)
      Text(engine.displayText(node.value, locals: locals))
        .font(.system(size: numProp("size", default: 16), weight: fontWeight(Double(numProp("weight", default: 400)))))
        .foregroundStyle(fg)
        .strikethrough(strProp("decoration") == "line-through")

    case "badge":
      Text(engine.displayText(node.value, locals: locals))
        .font(.system(size: 11, weight: .semibold))
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(accent.opacity(0.18))
        .foregroundStyle(accent)
        .clipShape(Capsule())

    case "icon":
      Text(engine.displayText(node.value, locals: locals))
        .font(.system(size: numProp("size", default: 22)))

    case "button":
      let variant = strProp("variant") ?? "primary"
      let isDisabled = boolProp("disabled")
      Button {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        engine.runActions(node.actions ?? [], locals: locals)
      } label: {
        Text(engine.displayText(node.value, locals: locals))
          .font(.system(size: 15, weight: .semibold))
          .frame(maxWidth: variant == "ghost" ? nil : .infinity)
          .padding(.vertical, variant == "ghost" ? 8 : 12)
          .padding(.horizontal, variant == "ghost" ? 12 : 16)
          .foregroundStyle(variant == "ghost" ? accent : background)
          .background(variant == "ghost" ? surface.opacity(0.65) : accent)
          .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
      }
      .disabled(isDisabled)
      .opacity(isDisabled ? 0.45 : 1)

    case "input":
      let key = bindName()
      let placeholder = engine.displayText(node.value, locals: locals)
      let binding = Binding<String>(
        get: { key.flatMap { engine.state[$0]?.stringValue } ?? "" },
        set: { newVal in
          guard let key else { return }
          if strProp("type") == "number" {
            engine.setStateValue(key, .number(Double(newVal) ?? 0))
          } else {
            engine.setStateValue(key, .string(newVal))
          }
          if let onChange = node.events?["change"] {
            engine.runActions(onChange, locals: locals)
          }
        }
      )
      Group {
        if strProp("type") == "password" {
          SecureField(placeholder, text: binding)
        } else {
          TextField(placeholder, text: binding)
            .keyboardType(strProp("type") == "email" ? .emailAddress : (strProp("type") == "number" ? .decimalPad : .default))
        }
      }
      .padding(12)
      .background(surface)
      .foregroundStyle(text)
      .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
      .onSubmit {
        if let onSubmit = node.events?["submit"] {
          engine.runActions(onSubmit, locals: locals)
        }
      }

    case "textarea":
      let key = bindName()
      let rows = max(3, Int(numProp("rows", default: 4)))
      let binding = Binding<String>(
        get: { key.flatMap { engine.state[$0]?.stringValue } ?? "" },
        set: { newVal in
          guard let key else { return }
          engine.setStateValue(key, .string(newVal))
          if let onChange = node.events?["change"] {
            engine.runActions(onChange, locals: locals)
          }
        }
      )
      VStack(alignment: .leading, spacing: 6) {
        Text(engine.displayText(node.value, locals: locals))
          .font(.caption)
          .foregroundStyle(text.opacity(0.65))
        TextEditor(text: binding)
          .scrollContentBackground(.hidden)
          .frame(minHeight: CGFloat(rows * 24))
          .padding(10)
          .background(surface)
          .foregroundStyle(text)
          .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
      }

    case "toggle":
      let key = bindName()
      let binding = Binding<Bool>(
        get: { key.flatMap { engine.state[$0]?.isTruthy } ?? false },
        set: { newVal in
          guard let key else { return }
          engine.setStateValue(key, .bool(newVal))
          if let onChange = node.events?["change"] {
            engine.runActions(onChange, locals: locals)
          }
        }
      )
      Toggle(engine.displayText(node.value, locals: locals), isOn: binding)
        .tint(accent)
        .foregroundStyle(text)

    case "slider":
      let key = bindName()
      let minVal = Double(numProp("min", default: 0))
      let maxVal = Double(numProp("max", default: 100))
      let stepVal = max(0.01, Double(numProp("step", default: 1)))
      let binding = Binding<Double>(
        get: { key.flatMap { engine.state[$0]?.numberValue } ?? minVal },
        set: { newVal in
          guard let key else { return }
          engine.setStateValue(key, .number(newVal))
          if let onChange = node.events?["change"] {
            engine.runActions(onChange, locals: locals)
          }
        }
      )
      Slider(value: binding, in: minVal...max(minVal + 1, maxVal), step: stepVal)
        .tint(accent)

    case "select":
      let key = bindName()
      let options: [ForgeValue] = {
        if case .array(let arr) = prop("options") { return arr }
        return []
      }()
      let binding = Binding<String>(
        get: { key.flatMap { engine.state[$0]?.stringValue } ?? "" },
        set: { newVal in
          guard let key else { return }
          if let matched = options.first(where: { $0.stringValue == newVal }) {
            engine.setStateValue(key, matched)
          } else {
            engine.setStateValue(key, .string(newVal))
          }
          if let onChange = node.events?["change"] {
            engine.runActions(onChange, locals: locals)
          }
        }
      )
      HStack {
        Text(engine.displayText(node.value, locals: locals))
          .foregroundStyle(text.opacity(0.8))
        Spacer()
        Picker(engine.displayText(node.value, locals: locals), selection: binding) {
          ForEach(Array(options.enumerated()), id: \.offset) { _, opt in
            Text(opt.stringValue).tag(opt.stringValue)
          }
        }
        .tint(accent)
      }
      .padding(12)
      .background(surface)
      .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

    case "progress":
      let val = Double(numProp("value", default: 0))
      let maxVal = max(1, Double(numProp("max", default: 100)))
      ProgressView(value: min(max(val, 0), maxVal), total: maxVal)
        .tint(accent)

    case "image":
      let urlStr = engine.displayText(node.value, locals: locals)
      let height = numProp("height", default: 160)
      let mode: ContentMode = strProp("fit") == "contain" ? .fit : .fill
      AsyncImage(url: URL(string: urlStr)) { img in
        img.resizable().aspectRatio(contentMode: mode)
      } placeholder: {
        RoundedRectangle(cornerRadius: 12).fill(surface)
      }
      .frame(height: height)
      .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

    case "spacer":
      Spacer(minLength: numProp("height", default: 12))

    case "divider":
      Divider().overlay(text.opacity(0.15))

    default:
      EmptyView()
    }
  }

  private func childView(_ child: ForgeNode, locals: [String: ForgeValue]) -> ForgeNodeView {
    ForgeNodeView(
      node: child,
      engine: engine,
      locals: locals,
      depth: depth + 1,
      accent: accent,
      background: background,
      surface: surface,
      text: text
    )
  }
}
