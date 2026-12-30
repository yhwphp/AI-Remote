import AppKit
import IOKit.hid

enum Key: String, CaseIterable {
  case up = "上"
  case down = "下"
  case left = "左"
  case right = "右"
  case ok = "确认"
  case back = "返回"
  case home = "主页"
  case plus = "音量 +"
  case minus = "音量 −"
  case mute = "静音"
  case youtube = "YouTube"
  case netflix = "Netflix"
  case source = "信号源"
  case power = "电源"
  static let table: [UInt32: Key] = [
    0x42: .up, 0x43: .down, 0x44: .left, 0x45: .right, 0x41: .ok, 0x224: .back, 0x223: .home,
    0xe9: .plus, 0xea: .minus, 0xe2: .mute, 0x77: .youtube, 0x78: .netflix, 0x89: .source,
    0x189: .source, 0x19e: .power, 0x30: .power,
  ]
}
enum Press: String, CaseIterable {
  case tap = "单击"
  case double = "双击"
  case hold = "长按"
}
struct Chord: Codable, Equatable {
  let code: UInt16
  let flags: UInt64
  let title: String
  init(_ c: UInt16, _ f: CGEventFlags = [], _ s: String = "") {
    code = c
    flags = f.rawValue
    title = s
  }
}
enum Job: String, CaseIterable, Codable {
  case off = "不执行"
  case prev = "上一会话"
  case next = "下一会话"
  case undo = "撤销"
  case redo = "恢复"
  case send = "回车发送"
  case line = "换行"
  case delete = "退格"
  case newChat = "新建会话"
  case top = "跳到顶部"
  case bottom = "跳到底部"
  case up = "向上滚动"
  case down = "向下滚动"
  case pageUp = "上一页"
  case pageDown = "下一页"
  case focus = "打开 Codex"
  case escape = "Esc"
  case all = "全选"
  case paste = "粘贴"
  case copy = "复制"
  case sidebar = "侧边栏"
  case custom = "自定义…"
  var chord: Chord? {
    let cmd = CGEventFlags.maskCommand
    switch self {
    case .prev: return Chord(33, [cmd, .maskAlternate])
    case .next: return Chord(30, [cmd, .maskAlternate])
    case .undo: return Chord(6, cmd)
    case .redo: return Chord(6, [cmd, .maskShift])
    case .send: return Chord(36)
    case .line: return Chord(36, .maskShift)
    case .delete: return Chord(51)
    case .newChat: return Chord(45, cmd)
    case .top: return Chord(126, cmd)
    case .bottom: return Chord(125, cmd)
    case .pageUp: return Chord(116)
    case .pageDown: return Chord(121)
    case .escape: return Chord(53)
    case .all: return Chord(0, cmd)
    case .paste: return Chord(9, cmd)
    case .copy: return Chord(8, cmd)
    case .sidebar: return Chord(11, cmd)
    default: return nil
    }
  }
  var repeats: Bool { self == .up || self == .down || self == .delete }
}
struct Binding: Codable, Equatable {
  let job: Job
  var key: Chord? = nil
  var title: String { key?.title ?? job.rawValue }
}
enum Scheme: String, CaseIterable, Codable {
  case coding = "Codex 办公"
  case read = "阅读翻页"
  case write = "语音写作"
  case slides = "演示文稿"
  case media = "影音播放"
  case custom = "空白方案"
}
struct Layout: Codable {
  var scheme = Scheme.coding
  var edits: [String: Binding] = [:]
  func id(_ key: Key, _ p: Press) -> String { scheme.rawValue + key.rawValue + p.rawValue }
  func lookup(_ key: Key, _ p: Press) -> Binding {
    if let value = edits[id(key, p)] { return value }
    var job = Job.off
    switch scheme {
    case .coding:
      if p == .tap {
        job =
          [
            Key.up: Job.prev, .down: .next, .left: .undo, .right: .redo, .ok: .send, .back: .delete,
            .home: .focus, .plus: .up, .minus: .down, .mute: .escape, .youtube: .focus,
            .netflix: .sidebar, .source: .newChat,
          ][key] ?? .off
      }
      if p == .double {
        job =
          [
            Key.ok: Job.line, .up: .top, .down: .bottom, .left: .all, .right: .paste,
            .home: .newChat,
          ][key] ?? .off
      }
      if p == .hold {
        job =
          [Key.up: Job.up, .down: .down, .plus: .up, .minus: .down, .back: .delete][key] ?? .off
      }
    case .write:
      if p == .tap {
        job =
          [
            Key.up: Job.pageUp, .down: .pageDown, .left: .undo, .right: .redo, .ok: .line,
            .back: .delete, .home: .all, .plus: .copy, .minus: .paste,
          ][key] ?? .off
      }
      if p == .hold && key == .back { job = .delete }
    case .read, .slides:
      if p == .tap {
        job =
          [
            Key.up: Job.pageUp, .down: .pageDown, .left: .pageUp, .right: .pageDown, .home: .top,
            .back: .escape, .ok: .pageDown, .plus: .up, .minus: .down,
          ][key] ?? .off
      }
      if p == .hold { job = [Key.up: Job.up, .down: .down][key] ?? .off }
    case .media:
      if p == .tap,
        let k = [
          Key.ok: Chord(49, [], "空格"), .left: Chord(123, [], "←"), .right: Chord(124, [], "→"),
          .up: Chord(126, [], "↑"), .down: Chord(125, [], "↓"),
        ][key]
      {
        return Binding(job: .custom, key: k)
      }
      if key == .back && p == .tap { job = .escape }
    case .custom: break
    }
    return Binding(job: job)
  }
}

final class Gestures {
  var binding: (Key, Press) -> Binding = { _, _ in Binding(job: .off) }
  var fire: (Binding) -> Void = { _ in }
  private var down: Key?, held = false, waiting: Key?
  private var holdWork: DispatchWorkItem?, singleWork: DispatchWorkItem?, repeating: Timer?
  private var started = Date()
  func reset() {
    holdWork?.cancel()
    singleWork?.cancel()
    repeating?.invalidate()
    waiting = nil
    down = nil
    held = false
  }
  func press(_ k: Key) {
    if down == k { return }
    if down != nil { release() }
    if let w = waiting, w != k {
      singleWork?.cancel()
      waiting = nil
      fire(binding(w, .tap))
    }
    if waiting == k { singleWork?.cancel() }
    down = k
    held = false
    let action = binding(k, .hold)
    guard action.job != .off else { return }
    let block = DispatchWorkItem { [weak self] in
      guard let self, self.down == k else { return }
      self.held = true
      self.waiting = nil
      self.fire(action)
      guard action.job.repeats else { return }
      self.started = Date()
      self.repeating = Timer.scheduledTimer(withTimeInterval: 0.105, repeats: true) {
        [weak self] t in
        guard let self, self.down == k,
          Date().timeIntervalSince(self.started) < (action.job == .delete ? 2 : 8)
        else {
          t.invalidate()
          return
        }
        self.fire(action)
      }
    }
    holdWork = block
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.48, execute: block)
  }
  func release() {
    guard let key = down else { return }
    down = nil
    holdWork?.cancel()
    repeating?.invalidate()
    guard !held else {
      held = false
      return
    }
    if waiting == key {
      waiting = nil
      singleWork?.cancel()
      fire(binding(key, .double))
    } else if binding(key, .double).job != .off {
      waiting = key
      let task = DispatchWorkItem { [weak self] in
        guard let self, self.waiting == key else { return }
        self.waiting = nil
        self.fire(self.binding(key, .tap))
      }
      singleWork = task
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.29, execute: task)
    } else {
      fire(binding(key, .tap))
    }
  }
}

final class Keys {
  var onValue: (Key, Bool) -> Void = { _, _ in }
  var onState: (Bool) -> Void = { _ in }
  private var manager: IOHIDManager?
  func start() -> Bool {
    if manager != nil { return true }
    let m = IOHIDManagerCreate(kCFAllocatorDefault, 0)
    // Exact Google model filter, never a global keyboard hook.
    IOHIDManagerSetDeviceMatching(
      m, [kIOHIDVendorIDKey: 0x18d1, kIOHIDProductIDKey: 0x9450] as CFDictionary)
    let ref = Unmanaged.passUnretained(self).toOpaque()
    IOHIDManagerRegisterDeviceMatchingCallback(
      m,
      { ctx, status, _, _ in
        if let ctx, status == kIOReturnSuccess {
          Unmanaged<Keys>.fromOpaque(ctx).takeUnretainedValue().onState(true)
        }
      }, ref)
    IOHIDManagerRegisterDeviceRemovalCallback(
      m,
      { ctx, _, _, _ in
        if let ctx { Unmanaged<Keys>.fromOpaque(ctx).takeUnretainedValue().onState(false) }
      }, ref)
    IOHIDManagerRegisterInputValueCallback(
      m,
      { ctx, status, _, value in
        guard let ctx, status == kIOReturnSuccess, IOHIDValueGetLength(value) <= 8 else { return }
        let el = IOHIDValueGetElement(value)
        guard IOHIDElementGetUsagePage(el) == 12, let key = Key.table[IOHIDElementGetUsage(el)]
        else { return }
        Unmanaged<Keys>.fromOpaque(ctx).takeUnretainedValue().onValue(
          key, IOHIDValueGetIntegerValue(value) != 0)
      }, ref)
    IOHIDManagerScheduleWithRunLoop(m, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
    guard IOHIDManagerOpen(m, IOOptionBits(kIOHIDOptionsTypeSeizeDevice)) == kIOReturnSuccess else {
      IOHIDManagerUnscheduleFromRunLoop(m, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
      return false
    }
    manager = m
    return true
  }
  func stop() {
    guard let m = manager else { return }
    IOHIDManagerUnscheduleFromRunLoop(m, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
    IOHIDManagerClose(m, 0)
    manager = nil
  }
}
enum Send {
  static func chord(_ key: Chord, to pid: pid_t) {
    for down in [true, false] {
      let e = CGEvent(keyboardEventSource: nil, virtualKey: key.code, keyDown: down)
      e?.flags = CGEventFlags(rawValue: key.flags)
      e?.postToPid(pid)
    }
  }
  static func type(_ words: String, to pid: pid_t) {
    var buffer: [UInt16] = []
    func flush() {
      guard !buffer.isEmpty else { return }
      for down in [true, false] {
        let e = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: down)
        e?.flags = []
        if down { e?.keyboardSetUnicodeString(stringLength: buffer.count, unicodeString: buffer) }
        e?.postToPid(pid)
      }
      buffer.removeAll()
    }
    for char in words {
      let chunk = Array(String(char).utf16)
      if buffer.count + chunk.count > 16 { flush() }
      buffer += chunk
    }
    flush()
  }
  static func fn(_ down: Bool) {
    let e = CGEvent(keyboardEventSource: nil, virtualKey: 63, keyDown: down)
    e?.type = .flagsChanged
    e?.flags = down ? .maskSecondaryFn : []
    e?.post(tap: .cghidEventTap)
  }
}
