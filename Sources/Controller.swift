import IOKit.hid
import ServiceManagement
import Carbon
import Speech
import SwiftUI

enum Mode: String, CaseIterable {
  case local = "本机普通话"
  case direct = "微信 · 独立"
  // Keep the existing preference for users who roll back to 0.1.3.
  var title: String { self == .direct ? "微信输入法" : rawValue }
  static func restored(_ saved: String?) -> Mode {
    if saved == "微信输入法" { return .direct }
    return saved.flatMap(Mode.init(rawValue:)) ?? .local
  }
}
let appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "开发版"
let codexID = ChatApp.codex.rawValue
final class Controller: ObservableObject {
  @Published var tab = 0 { didSet { resetButtons() } }
  @Published var rules = AppRules() {
    didSet {
      if !demo { UserDefaults.standard.set(try? JSONEncoder().encode(rules), forKey: "applicationRules") }
      resetButtons()
    }
  }
  let claude = ClaudePrompt()
  private var claudeVoice = false
  private var claudeSnapshot: String?
  @Published private(set) var loginEnabled = false
  @Published private(set) var loginNeedsApproval = false
  @Published var loginError: String?
  static func isLoginLaunch(_ event: NSAppleEventDescriptor?) -> Bool {
    guard let event, event.eventID == AEEventID(kAEOpenApplication) else { return false }
    return event.paramDescriptor(forKeyword: AEKeyword(keyAELaunchedAsLogInItem)) != nil
      || event.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue
        == OSType(keyAELaunchedAsLogInItem)
  }
  func refreshLogin() {
    let status = SMAppService.mainApp.status
    loginEnabled = status == .enabled
    loginNeedsApproval = status == .requiresApproval
  }
  func setLogin(_ enabled: Bool) {
    guard !demo else { return }
    loginError = nil
    let service = SMAppService.mainApp
    defer { refreshLogin() }
    do {
      if enabled {
        if service.status == .requiresApproval {
          SMAppService.openSystemSettingsLoginItems()
        } else if service.status != .enabled {
          try service.register()
        }
      } else if service.status == .enabled || service.status == .requiresApproval {
        try service.unregister()
      }
    } catch {
      loginError = "登录项设置未完成。请在「系统设置 → 通用 → 登录项」中检查 AI Remote。\n" + error.localizedDescription
    }
  }
  @Published var paired = false
  @Published var hasHID = false
  @Published private(set) var buttonMode = ButtonMode.standard
  var compatibility: Bool { buttonMode != .standard }
  private let universal = UniversalGestures()
  @Published var extraCommand: ExtraCommand = .off {
    didSet {
      if !demo { UserDefaults.standard.set(extraCommand.rawValue, forKey: "extraCommand") }
      resetButtons()
    }
  }
  var gestureScope: String { restrictToCodex ? "仅 Codex" : "已启用 \(rules.ids(onlyCodex: false).count) 个应用" }
  private var draft: ChatEditor.Draft?
  private var focusGeneration = 0
  private var voiceActive = false
  @Published private(set) var rememberUniversal = false
  private let shortReports = ShortReportReader()
  @Published private(set) var recovery = ButtonRecovery()
  var canRecover: Bool { running && !hot && !held && !voiceActive && !transcribing }
  @Published var running = false
  @Published var name = "尚未连接"
  @Published var lastKey = "请按方向键"
  @Published var message = "等待语音测试"
  @Published var power: Int?
  @Published var ax = false
  @Published var input = false
  @Published var permitted = false
  @Published var speech = false
  @Published var hot = false
  @Published var heard = false
  @Published var recognized = false
  @Published var readyMic = false
  @Published var routeState = DirectMic.State.missing
  private let direct = DirectMic()
  @Published var testText = ""
  @Published var level: Double = 0
  @Published var layout = Layout() {
    didSet {
      if !demo { UserDefaults.standard.set(try? JSONEncoder().encode(layout), forKey: "layout") }
    }
  }
  @Published var mode = Mode.local {
    didSet { if !demo { UserDefaults.standard.set(mode.rawValue, forKey: "mode") } }
  }
  @Published var selected: Key = .ok
  @Published var restrictToCodex = true {
    didSet {
      resetButtons()
      if !demo { UserDefaults.standard.set(!restrictToCodex, forKey: "otherApps") }
    }
  }
  let demo: Bool
  let gestures = Gestures()
  private var transcribing = false
  private lazy var link = GoogleLink()
  private lazy var keys = Keys()
  private lazy var speechService = LocalSpeech()
  private var pid: pid_t?
  private var held = false, accepting = false, test = false
  private var sequence = 0
  private var front: NSRunningApplication? { NSWorkspace.shared.frontmostApplication }
  init(demo: Bool = false) {
    self.demo = demo
    guard !demo else { return }
    if let saved = UserDefaults.standard.data(forKey: "layout"),
      let value = try? JSONDecoder().decode(Layout.self, from: saved)
    {
      layout = value
    }
    if let data = UserDefaults.standard.data(forKey: "applicationRules"),
      let saved = try? JSONDecoder().decode(AppRules.self, from: data) { rules = saved }
    mode = Mode.restored(UserDefaults.standard.string(forKey: "mode"))
    restrictToCodex = !UserDefaults.standard.bool(forKey: "otherApps")
    extraCommand = ExtraCommand(rawValue: UserDefaults.standard.string(forKey: "extraCommand") ?? "") ?? .off
    rememberUniversal = UserDefaults.standard.bool(forKey: "rememberUniversal")
    if rememberUniversal {
      buttonMode = UserDefaults.standard.bool(forKey: "composerGestures") ? .composer : .universal
      universal.composer = buttonMode == .composer
    }
    universal.fire = { [weak self] action in self?.universalAction(action) }
    gestures.binding = { [weak self] k, p in self?.layout.lookup(k, p) ?? Binding(job: .off) }
    gestures.fire = { [weak self] b in self?.execute(b) }
    shortReports.event = { [weak self] event in
      guard let self, self.compatibility, self.running, self.paired,
        self.input, self.ax, self.link.connectedID == self.shortReports.target else { return }
      switch event {
      case .tap(let k):
        self.key(k, true)
        self.key(k, false)
      case .redacted: self.lastKey = "已收到信号，系统隐藏了键值"
      case .unverified:
        self.universal.rejectGroup(at: ReportClock.seconds(ReportClock.now))
        self.lastKey = "按键来源未确认，请稍后重按"
      case .edge(let time):
        guard self.buttonMode.usesGestures, !self.voiceActive, !self.held, !self.transcribing else { return }
        if self.buttonMode == .composer, self.universal.idle {
          self.draft = nil
          self.claudeSnapshot = self.claudeActive && self.claude.focused ? self.claude.input : nil
          if let app = self.front, self.rules.target(app.bundleIdentifier, onlyCodex: self.restrictToCodex) != nil {
            self.draft = ChatEditor.focusedDraft(app.processIdentifier, rules: self.rules)
          }
        }
        self.universal.edge(at: time)
      }
    }
    shortReports.noReports = { [weak self] in self?.lastKey = "等待按键，请按方向键" }
    shortReports.failed = { [weak self] in self?.lastKey = "读取失败，请重开兼容模式" }
    keys.onState = { [weak self] ok in
      guard self?.compatibility == false else { return }
      self?.hasHID = ok
      self?.gestures.reset()
      self?.lastKey = ok ? "已连接，请按方向键" : "未连接按键"
    }
    keys.onValue = { [weak self] key, down in
      if self?.compatibility == false { self?.key(key, down) }
    }
    link.status = { [weak self] str, ok in
      self?.name = str
      self?.paired = ok
      self?.updateButtons()
    }
    link.battery = { [weak self] in self?.power = $0 }
    link.begin = { [weak self] rate in
      self?.voiceActive = true
      self?.resetButtons()
      self?.listen(rate)
    }
    link.feed = { [weak self] samples in self?.audio(samples) }
    link.end = { [weak self] cancel in
      self?.voiceActive = false
      self?.resetButtons(delay: 0.45)
      self?.finish(cancel)
    }
    direct.onFailure = { [weak self] in self?.routeFailed() }
    direct.onDrained = { [weak self] in self?.finishWeChat() }
    speechService.result = { [weak self] words, notice in self?.commit(words, notice) }
    refresh()
  }
  func refresh() {
    guard !demo else { return }
    refreshLogin()
    ax = AXIsProcessTrusted()
    input = IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted
    permitted = SFSpeechRecognizer.authorizationStatus() == .authorized
    speech = permitted && speechService.supported
    if mode == .direct { checkRoute() }
    updateButtons()
  }
  func resetButtons(delay: TimeInterval = 0) {
    gestures.reset()
    draft = nil
    claudeSnapshot = nil
    focusGeneration += 1
    universal.reset(until: ReportClock.seconds(ReportClock.now) + delay)
  }
  func setButtonMode(_ mode: ButtonMode, remember: Bool = false) {
    resetButtons()
    shortReports.stop()
    buttonMode = mode
    universal.composer = mode == .composer
    rememberUniversal = mode.usesGestures && remember
    if !demo {
      UserDefaults.standard.set(rememberUniversal && universal.composer, forKey: "composerGestures")
      UserDefaults.standard.set(rememberUniversal, forKey: "rememberUniversal")
    }
    lastKey = "请按方向键"
    refresh()
  }
  private var claudeActive: Bool {
    !demo && !restrictToCodex && NSApp.isActive && tab == 4 && NSApp.keyWindow?.title == "AI Remote"
      && !rules.disabled.contains(ChatApp.claude.rawValue)
  }
  private func universalAction(_ original: UniversalGestures.Action) {
    guard let action = buttonMode == .composer ? rules.mapped(original) : original else {
      lastKey = "该手势已关闭"
      return
    }
    guard running, paired, buttonMode.usesGestures, input, ax, !hot, !held,
      !voiceActive, !transcribing, link.connectedID == shortReports.target else { return }
    if buttonMode == .composer {
      switch original {
      case .send: lastKey = "单击 · " + rules.tap.rawValue
      case .line: lastKey = "双击 · " + rules.double.rawValue
      case .focus: lastKey = "长按 · " + rules.hold.rawValue
      default: lastKey = "短按再长按 · " + extraCommand.rawValue
      }
    } else {
      lastKey = action == .down ? "短按 · 向下滚动" : action == .up ? "长按 · 向上滚动" : "双击 · 聚焦输入框"
    }
    if claudeActive, buttonMode == .composer {
      defer { claudeSnapshot = nil }
      if action == .focus { claude.focusRequest += 1; return }
      guard claude.focused, claudeSnapshot == claude.input else { return }
      if action == .line { (NSApp.keyWindow?.firstResponder as? NSTextView)?.insertNewline(nil) }
      if action == .send { claude.submit() }
      return
    }
    guard !demo, !NSApp.isActive, let app = front,
      let target = rules.target(app.bundleIdentifier, onlyCodex: restrictToCodex), AXIsProcessTrusted() else { return }
    let targetPID = app.processIdentifier
    switch action {
    case .extra:
      guard buttonMode == .composer else { return }
      switch extraCommand {
      case .off: break
      case .up, .down: ChatEditor.scroll(targetPID, pixels: extraCommand == .up ? 360 : -360)
      case .next:
        let apps = rules.ids(onlyCodex: restrictToCodex)
        guard let id = app.bundleIdentifier, let index = apps.firstIndex(of: id) else { return }
        for offset in 1..<apps.count {
          let next = apps[(index + offset) % apps.count]
          if let active = NSRunningApplication.runningApplications(withBundleIdentifier: next).first {
            active.activate()
            break
          }
        }
      }
    case .send, .line:
      defer { draft = nil }
      guard buttonMode == .composer, let draft,
        let current = ChatEditor.focusedDraft(targetPID, rules: rules),
        draft.matches(current),
        front?.processIdentifier == targetPID, CGEventSource.flagsState(.combinedSessionState)
          .intersection([.maskShift, .maskCommand, .maskAlternate, .maskControl]).isEmpty else {
        lastKey = "请先聚焦会话输入框"
        return
      }
      if action == .line {
        Send.chord(Chord(36, .maskShift), to: targetPID)
        return
      }
      guard ComposerGuard.canSend(focused: true, hasText: ChatEditor.hasText(current.editor),
        busy: voiceActive || held || hot || transcribing), front?.processIdentifier == targetPID else {
        lastKey = "未发送，请核对输入框文字"
        return
      }
      if target != .workBuddy && target != .dsh {
        Send.chord(Chord(36), to: targetPID)
      } else {
        guard let button = ChatEditor.sendButton(current.editor, in: target),
          let checked = ChatEditor.focusedDraft(targetPID, rules: rules), current.matches(checked),
          front?.processIdentifier == targetPID, ChatEditor.pressSend(button) else {
          lastKey = "未发送，请检查发送按钮是否可用"
          return
        }
      }
      resetButtons(delay: 0.35)
    case .down, .up: ChatEditor.scroll(targetPID, pixels: action == .up ? 360 : -360)
    case .focus:
      focusGeneration += 1
      let generation = focusGeneration
      ChatEditor.find(targetPID, rules: rules) { [weak self] element in
        guard let self, self.focusGeneration == generation,
          self.front?.processIdentifier == targetPID, !self.voiceActive else { return }
        guard let element, ChatEditor.focus(element) else {
          self.lastKey = "未找到当前会话输入框"
          return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
          guard let self, self.focusGeneration == generation,
            self.front?.processIdentifier == targetPID else { return }
          if self.buttonMode == .composer { ChatEditor.movePointer(element) }
        }
      }
    }
  }
  private func updateButtons() {
    guard running, !recovery.active else { return }
    if !input || !ax || compatibility {
      keys.stop()
      hasHID = false
    }
    guard input && ax else {
      shortReports.stop()
      resetButtons()
      lastKey = !input ? "请允许输入监控" : "请允许辅助功能"
      return
    }
    if compatibility {
      guard paired, let id = link.connectedID else {
        shortReports.stop()
        resetButtons()
        lastKey = "等待遥控器连接"
        return
      }
      if shortReports.target != id {
        resetButtons()
        lastKey = buttonMode == .composer ? "请试用已设置的手势" : buttonMode == .universal ? "请双击聚焦输入框" : "兼容模式，请按方向键"
        shortReports.start(id, universal: buttonMode.usesGestures)
      }
    } else {
      shortReports.stop()
      if !keys.start() { lastKey = "按键被占用，请重试" }
      else if paired && !hasHID { lastKey = "未检测到按键设备，请试「按键兼容」" }
    }
  }
  func open(_ pane: String) {
    guard !demo, let url = URL(string: "x-apple.systempreferences:" + pane) else { return }
    NSWorkspace.shared.open(url)
  }
  func authorize(_ item: Int) {
    guard !demo else { return }
    switch item {
    case 0:
      if !IOHIDRequestAccess(kIOHIDRequestTypeListenEvent) {
        open("com.apple.preference.security?Privacy_ListenEvent")
      }
    case 1:
      _ = AXIsProcessTrustedWithOptions(
        [kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary)
    default:
      if SFSpeechRecognizer.authorizationStatus() == .denied {
        open("com.apple.preference.security?Privacy_SpeechRecognition")
      } else {
        SFSpeechRecognizer.requestAuthorization { [weak self] _ in
          DispatchQueue.main.async { self?.refresh() }
        }
      }
    }
    refresh()
  }
  // Keep the saved resume choice intact while the user reconnects in Settings.
  func beginRecovery() {
    guard !demo, let token = recovery.begin(running: running, busy: !canRecover) else { return }
    resetButtons()
    shortReports.stop()
    keys.stop()
    link.stop()
    paired = false
    hasHID = false
    name = "等待系统连接遥控器"
    lastKey = "重连后请按方向键"
    open("com.apple.BluetoothSettings")
    DispatchQueue.main.asyncAfter(deadline: .now() + 120) { [weak self] in
      self?.finishRecovery(token)
    }
  }
  func finishRecovery(_ expected: UUID) {
    guard running, recovery.complete(expected) else { return }
    name = "重新连接语音…"
    refresh()
    link.start()
  }
  func start() {
    guard !demo else { return }
    if running { stop() }
    running = true
    name = "请允许蓝牙访问"
    refresh()
    link.start()
  }
  func stop() {
    guard !demo else { return }
    recovery.cancel()
    running = false
    voiceActive = false
    shortReports.stop()
    resetButtons()
    keys.stop()
    link.stop()
    cancelVoice()
    readyMic = false
    paired = false
    hasHID = false
    name = "已暂停"
    lastKey = "请按方向键"
  }
  func changeMode(_ new: Mode) {
    cancelVoice()
    readyMic = false
    mode = new
    if mode == .direct && !demo { checkRoute() }
    testText = ""
    recognized = false
    message = "等待语音测试"
  }
  private func checkRoute() {
    routeState = DirectMic.status()
    readyMic = routeState.available
  }
  private func routeFailed() {
    cancelVoice()
    checkRoute()
    message = readyMic ? "转接中断，请松开语音键后重试" : routeState.hint
  }
  func set(_ k: Key, _ p: Press, _ b: Binding) {
    let id = layout.id(k, p)
    layout.edits[id] = b
    resetButtons()
  }
  func restore() {
    for k in Key.allCases {
      for p in Press.allCases {
        let id = layout.id(k, p)
        layout.edits.removeValue(forKey: id)
      }
    }
  }
  private func key(_ k: Key, _ down: Bool) {
    guard running else { return }
    if down {
      lastKey = k.rawValue + " 键已收到"
      selected = k
    }
    if k == .home && down && NSApp.isActive && tab == 0 && layout.lookup(k, .tap).job == .focus {
      launch()
      return
    }
    if NSApp.isActive {
      resetButtons()
      return
    }
    if down { gestures.press(k) } else { gestures.release() }
  }
  private func allowed(_ app: NSRunningApplication) -> Bool {
    !app.isTerminated && (!restrictToCodex || app.bundleIdentifier == codexID)
  }
  func launch() {
    guard !demo else { return }
    guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: codexID) else {
      message = "未找到 Codex，请先在这台 Mac 安装"
      return
    }
    NSWorkspace.shared.openApplication(at: url, configuration: .init()) { _, _ in }
  }
  private func execute(_ b: Binding) {
    guard running, !demo, !hot, !held, !NSApp.isActive, !transcribing else { return }
    if b.job == .focus {
      launch()
      return
    }
    guard AXIsProcessTrusted(), let app = front, allowed(app),
      rules.target(app.bundleIdentifier, onlyCodex: restrictToCodex) != nil else { return }
    if let chord = b.key ?? b.job.chord {
      Send.chord(chord, to: app.processIdentifier)
    } else if b.job == .up || b.job == .down {
      let e = CGEvent(
        scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1,
        wheel1: b.job == .up ? 170 : -170, wheel2: 0, wheel3: 0)
      e?.flags = []
      e?.postToPid(app.processIdentifier)
    }
  }
  private func cancelVoice() {
    sequence += 1
    transcribing = false
    accepting = false
    hot = false
    level = 0
    direct.stop()
    speechService.cancel()
    releaseFn()
    pid = nil
  }
  private func releaseFn() {
    if held {
      Send.fn(false)
      held = false
    }
  }
  static func wechatStatus(heard: Bool, testing: Bool, hasText: Bool) -> String {
    guard heard else { return "未收到遥控器声音，请再试" }
    if testing && hasText { return "测试框已有文字，请核对" }
    return "已收到遥控器声音。若微信未出字，可在「语音与权限」改用本机普通话。"
  }
  func updateTestText(_ text: String) {
    guard mode != .local else { return }
    recognized = heard && !text.isEmpty
    if heard && !hot && !held && test {
      message = Self.wechatStatus(heard: heard, testing: true, hasText: recognized)
    }
  }
  private func listen(_ rate: Int) {
    cancelVoice()
    guard running else { return }
    test = NSApp.isActive && tab == 0
    claudeVoice = claudeActive && claude.focused
    if !test && !claudeVoice {
      guard let app = front, !NSApp.isActive, allowed(app) else {
        message = "请先点进目标输入框"
        return
      }
      guard AXIsProcessTrusted() else {
        message = "需要辅助功能权限"
        return
      }
      pid = app.processIdentifier
    }
    heard = false
    recognized = false
    message = "正在接收语音…"
    if test { testText = "" }
    if mode == .local {
      accepting = speechService.start(rate: rate)
    } else {
      guard AXIsProcessTrusted() else {
        message = "请在系统设置中允许 AI Remote 使用辅助功能"
        return
      }
      checkRoute()
      guard readyMic else { message = routeState.hint; return }
      guard DirectMic.weTypeSelected else { message = "请先切换到微信输入法"; return }
      guard direct.start(rate: rate) else {
        message = "无法打开 BlackHole 2ch，请检查设备和采样率"
        return
      }
      held = true
      accepting = true
      Send.fn(true)
    }
    hot = accepting
  }
  private func audio(_ data: [Int16]) {
    guard accepting, !data.isEmpty else { return }
    if claudeVoice && (!claudeActive || !claude.focused) { cancelVoice(); return }
    if !test && !claudeVoice && front?.processIdentifier != pid {
      cancelVoice()
      message = "窗口已切换，已取消本次输入"
      return
    }
    if test && (!NSApp.isActive || tab != 0) {
      cancelVoice()
      return
    }
    let peak = data.reduce(0) { max($0, abs(Int($1))) }
    if peak > 32 && !heard { heard = true }
    level = max(Double(peak) / 32768, level * 0.8)
    switch mode {
    case .local: speechService.append(data)
    case .direct:
      if !direct.append(data) { routeFailed() }
    }
  }
  private func finish(_ cancel: Bool) {
    if cancel {
      cancelVoice()
      message = "收音中断，请再试一次"
      return
    }
    guard accepting else { return }
    accepting = false
    hot = false
    level = 0
    if mode == .local {
      transcribing = true
      message = "正在识别…"
      speechService.stop()
    } else {
      message = "正在送出最后一段语音…"
      direct.finish()
    }
  }
  private func finishWeChat() {
    let current = sequence
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) { [weak self] in
      guard let self, current == self.sequence else { return }
      self.releaseFn()
      self.direct.stop()
      self.message = Self.wechatStatus(
        heard: self.heard, testing: self.test, hasText: !self.testText.isEmpty)
    }
  }
  private func commit(_ words: String?, _ notice: String) {
    transcribing = false
    message = notice
    guard let words else { return }
    if claudeVoice {
      if claudeActive && claude.focused { claude.input += words }
      return
    }
    if test {
      if tab == 0 && NSApp.isActive {
        testText = words
        recognized = true
        message = "测试框已出字"
      }
      return
    }
    guard let app = front, allowed(app), app.processIdentifier == pid, AXIsProcessTrusted() else {
      message = "窗口已切换，未写入"
      return
    }
    Send.type(words, to: app.processIdentifier)
    message = "已发送文字到前台，请核对"
  }
}
