import AppKit

enum ButtonMode: String, CaseIterable {
  case standard = "标准按键"
  case individual = "按键兼容"
  case universal = "通用按键"
  case composer = "语音发送"
  var usesGestures: Bool { self == .universal || self == .composer }
}

// The A0 sends two indistinguishable, redacted ID 1 reports per click.
// Never infer a physical key or emit a key-down while awaiting the second report.
final class UniversalGestures {
  enum Action: Equatable { case down, up, focus, send, line, extra }
  var composer = false
  var fire: (Action) -> Void = { _ in }
  private var first: TimeInterval?
  private var lastTap: TimeInterval?
  private var pending: DispatchWorkItem?
  private var gap: TimeInterval { composer ? 0.48 : 0.34 }
  private var generation = 0
  private var acceptAfter: TimeInterval = 0

  func reset(until deadline: TimeInterval = 0) {
    pending?.cancel()
    pending = nil
    first = nil
    lastTap = nil
    generation += 1
    acceptAfter = max(acceptAfter, deadline)
  }
  // A missing half of a double tap must not turn its remaining half into Send.
  func rejectGroup(at time: TimeInterval) {
    reset(until: time + gap + 0.05)
  }
  var idle: Bool { first == nil && lastTap == nil }
  func edge(at t: TimeInterval) {
    guard t >= acceptAfter else { return }
    if let start = first {
      let duration = t - start
      first = nil
      guard duration >= 0.025, duration <= 4 else {
        reset()
        if duration > 4 { first = t }
        return
      }
      if duration >= 0.48 {
        let afterTap = lastTap != nil
        reset(until: composer ? t + 0.25 : 0)
        fire(composer ? (afterTap ? .extra : .focus) : .up)
      } else if lastTap != nil {
        reset(until: composer ? t + 0.34 : 0)
        fire(composer ? .line : .focus)
      } else {
        lastTap = t
        generation += 1
        let token = generation
        let work = DispatchWorkItem { [weak self] in
          guard let self, self.generation == token, self.first == nil else { return }
          self.reset()
          self.fire(self.composer ? .send : .down)
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + gap + 0.05, execute: work)
      }
    } else {
      if let last = lastTap {
        pending?.cancel()
        generation += 1
        if t - last > gap {
          reset()
          if !composer { fire(.down) }
          else { return }
        }
        else if t - last < 0.025 { reset(); return }
      }
      first = t
    }
  }
}

enum ExtraCommand: String, CaseIterable {
  case off = "不执行"
  case down = "向下滚动"
  case up = "向上滚动"
  case next = "切换到下一个 AI 应用"
}

// Use the accessibility tree to target the actual editor. Never click screen
// coordinates, copy the draft to the clipboard or log its contents.
enum ChatApp: String, CaseIterable {
  case codex = "com.openai.codex"
  case workBuddy = "com.tencent.workbuddy.mac"
  case dsh = "com.deepseek.dsh"

  case doubao = "com.bot.pc.doubao"
  case claude = "com.anthropic.claudefordesktop"
  case doubaoStore = "com.bot.neotix.doubao"
  case wenxin = "com.baidu.wenxin"
  case zhipu = "com.zhipu.chatglm"
  case qwen = "com.alibaba.tongyi"
  case gemini = "com.google.GeminiMacOS"
  case chatGPT = "com.openai.chat"
  case kimi = "com.moonshot.kimichat"
  case custom = "custom"

  var requiresUniqueEditor: Bool {
    switch self {
    case .custom, .gemini, .chatGPT, .qwen, .kimi, .doubaoStore, .wenxin, .zhipu: return true
    default: return false
    }
  }
  static func allowed(_ id: String?, onlyCodex: Bool) -> Bool {
    AppRules().target(id, onlyCodex: onlyCodex) != nil
  }

  // Keep the CSS module names independent of the hash generated at build time.
  func matches(editor: [String], parent: [String], container: [String]) -> Bool {
    switch self {
    case .codex:
      return editor.contains("ProseMirror") &&
        parent.contains { $0 == "ComposerLayoutBody" || $0.hasPrefix("ComposerLayoutBody-") }
    case .workBuddy:
      return editor.contains { $0.hasPrefix("_editable_") } && container.contains("cr-input-container")
    case .doubao:
      return editor.contains("ProseMirror") && container.contains("guidance-input-editor-viewport")
    case .claude: return editor.contains("ProseMirror")
    case .custom, .gemini, .chatGPT, .qwen, .kimi, .doubaoStore, .wenxin, .zhipu:
      return !editor.contains("ql-clipboard")
    case .dsh:
      return editor.contains { name in
        guard name.hasSuffix("_input") else { return false }
        let prefix = name.dropLast(6)
        return !prefix.isEmpty && parent.contains(prefix + "_grow") && container.contains(prefix + "_card")
      }
    }
  }
}

enum ChatEditor {
  private static func attribute(_ e: AXUIElement, _ key: String) -> CFTypeRef? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(e, key as CFString, &value) == .success else { return nil }
    return value
  }
  private static func window(_ app: AXUIElement) -> AXUIElement? {
    guard let w = attribute(app, kAXFocusedWindowAttribute),
      CFGetTypeID(w) == AXUIElementGetTypeID() else { return nil }
    return (w as! AXUIElement)
  }
  private static func parent(_ e: AXUIElement) -> AXUIElement? {
    guard let p = attribute(e, kAXParentAttribute), CFGetTypeID(p) == AXUIElementGetTypeID() else { return nil }
    return (p as! AXUIElement)
  }
  private static func classes(_ e: AXUIElement) -> [String] {
    attribute(e, "AXDOMClassList") as? [String] ?? []
  }
  static func target(_ pid: pid_t, _ rules: AppRules, onlyCodex: Bool = false) -> ChatApp? {
    rules.target(NSRunningApplication(processIdentifier: pid)?.bundleIdentifier, onlyCodex: onlyCodex)
  }
  private static func isComposer(_ e: AXUIElement, in app: ChatApp) -> Bool {
    let role = attribute(e, kAXRoleAttribute) as? String
    guard role == "AXTextArea" || (app == .kimi && role == "AXTextField"),
      attribute(e, kAXSubroleAttribute) as? String != "AXSecureTextField",
      attribute(e, kAXEnabledAttribute) as? Bool != false,
      attribute(e, "AXEditable") as? Bool != false,
      let wrapper = parent(e), let container = parent(wrapper) else { return false }
    if app.requiresUniqueEditor {
      var settable: DarwinBoolean = false
      return AXUIElementIsAttributeSettable(e, kAXFocusedAttribute as CFString, &settable) == .success &&
        settable.boolValue && app.matches(editor: classes(e), parent: [], container: [])
    }
    return app.matches(editor: classes(e), parent: classes(wrapper), container: classes(container))
  }
  // Use only the labeled send control in this editor's own card. The same
  // button can become Stop while a reply is being generated.
  private static func isSend(_ button: AXUIElement) -> Bool {
    guard let label = attribute(button, kAXDescriptionAttribute) as? String else { return false }
    return ["发送", "发送消息", "Send", "Send message"].contains(label)
  }
  static func sendButton(_ editor: AXUIElement, in app: ChatApp) -> AXUIElement? {
    guard app == .workBuddy || app == .dsh, isComposer(editor, in: app), let wrapper = parent(editor),
      let card = parent(wrapper) else { return nil }
    var stack = [card], remaining = 100
    while let e = stack.popLast(), remaining > 0 {
      remaining -= 1
      if CFEqual(e, wrapper) { continue }
      if attribute(e, kAXRoleAttribute) as? String == "AXButton" {
        let names = classes(e)
        let match = app == .workBuddy ? names.contains("cr-send-button") :
          names.contains { $0.hasSuffix("_primary") }
        if match && isSend(e) { return e }
        continue
      }
      if let children = attribute(e, kAXChildrenAttribute) as? [AXUIElement] {
        stack.append(contentsOf: children)
      }
    }
    return nil
  }

  static func pressSend(_ button: AXUIElement) -> Bool {
    guard attribute(button, kAXEnabledAttribute) as? Bool == true, isSend(button) else { return false }
    return AXUIElementPerformAction(button, kAXPressAction as CFString) == .success
  }

  struct Draft {
    let editor: AXUIElement
    let window: AXUIElement
    let count: Int
    func matches(_ other: Draft) -> Bool {
      count == other.count && CFEqual(editor, other.editor) && CFEqual(window, other.window)
    }
  }

  static func focusedDraft(_ pid: pid_t, rules: AppRules = AppRules()) -> Draft? {
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 0.12)
    guard let target = target(pid, rules), let win = window(app), let item = attribute(app, kAXFocusedUIElementAttribute),
      CFGetTypeID(item) == AXUIElementGetTypeID() else { return nil }
    let editor = item as! AXUIElement
    guard isComposer(editor, in: target), attribute(editor, kAXFocusedAttribute) as? Bool == true,
      let count = attribute(editor, kAXNumberOfCharactersAttribute) as? Int else { return nil }
    return Draft(editor: editor, window: win, count: count)
  }

  // Electron reports an empty paragraph as one newline. Check only on a
  // confirmed single tap, never during focus, dictation or scroll gestures.
  static func hasText(_ editor: AXUIElement) -> Bool {
    guard let value = attribute(editor, kAXValueAttribute) as? String else { return false }
    return ComposerGuard.hasText(value)
  }
  static func movePointer(_ editor: AXUIElement) {
    guard attribute(editor, kAXFocusedAttribute) as? Bool == true,
      let origin = attribute(editor, kAXPositionAttribute), let size = attribute(editor, kAXSizeAttribute),
      CFGetTypeID(origin) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID() else { return }
    var point = CGPoint.zero, area = CGSize.zero
    guard AXValueGetValue(origin as! AXValue, .cgPoint, &point),
      AXValueGetValue(size as! AXValue, .cgSize, &area),
      area.width > 0, area.height > 0 else { return }
    point.x += area.width / 2
    point.y += area.height / 2
    CGWarpMouseCursorPosition(point)
  }
  static func find(_ pid: pid_t, rules: AppRules = AppRules(), completion: @escaping (AXUIElement?) -> Void) {
    DispatchQueue.global(qos: .userInitiated).async {
      let app = AXUIElementCreateApplication(pid)
      AXUIElementSetMessagingTimeout(app, 0.25)
      guard let target = target(pid, rules), let root = window(app) else {
        DispatchQueue.main.async { completion(nil) }
        return
      }
      var stack = [root]
      var editor: AXUIElement?
      let deadline = ProcessInfo.processInfo.systemUptime + 1.6
      var remaining = 5000
      while let element = stack.popLast(), remaining > 0, ProcessInfo.processInfo.systemUptime < deadline {
        remaining -= 1
        if isComposer(element, in: target) {
          if editor != nil { editor = nil; break }
          editor = element
          if !target.requiresUniqueEditor { break }
          continue
        }
        if let children = attribute(element, kAXChildrenAttribute) as? [AXUIElement] {
          stack.append(contentsOf: children)
        }
      }
      let candidate = target.requiresUniqueEditor && !stack.isEmpty ? nil : editor
      DispatchQueue.main.async {
        guard let current = window(app), CFEqual(current, root) else { completion(nil); return }
        completion(candidate)
      }
    }
  }
  static func scroll(_ pid: pid_t, pixels: Int32) {
    guard let win = window(AXUIElementCreateApplication(pid)),
      let origin = attribute(win, kAXPositionAttribute), let size = attribute(win, kAXSizeAttribute),
      CFGetTypeID(origin) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID() else { return }
    var point = CGPoint.zero, dimensions = CGSize.zero
    guard AXValueGetValue(origin as! AXValue, .cgPoint, &point),
      AXValueGetValue(size as! AXValue, .cgSize, &dimensions),
      let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1,
        wheel1: pixels, wheel2: 0, wheel3: 0) else { return }
    event.flags = []
    event.location = CGPoint(x: point.x + dimensions.width * 0.56, y: point.y + dimensions.height * 0.44)
    event.postToPid(pid)
  }
  static func focus(_ editor: AXUIElement) -> Bool {
    AXUIElementSetAttributeValue(editor, kAXFocusedAttribute as CFString, kCFBooleanTrue) == .success

  }
}

enum ComposerGuard {
  static func hasText(_ value: String) -> Bool {
    value.rangeOfCharacter(from: CharacterSet.whitespacesAndNewlines
      .union(.controlCharacters).inverted) != nil
  }
  static func canSend(focused: Bool, hasText: Bool, busy: Bool) -> Bool {
    focused && hasText && !busy
  }
}
