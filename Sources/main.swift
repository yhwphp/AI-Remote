import AppKit
import ServiceManagement
import Combine
import SwiftUI

final class Delegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
  private var window: NSWindow!
  private var item: NSStatusItem!
  private var c: Controller!
  private var subscriptions = Set<AnyCancellable>()
  private let login = NSMenuItem(title: "开机启动", action: #selector(toggleLogin), keyEquivalent: "")
  private let pause = NSMenuItem(title: "开始连接", action: #selector(toggle), keyEquivalent: "")
  func applicationDidFinishLaunching(_ n: Notification) {
    let loginLaunch = Controller.isLoginLaunch(NSAppleEventManager.shared().currentAppleEvent)
    FirstRun.configure(.standard, weType: FirstRun.weTypeInstalled)
    let resume = UserDefaults.standard.bool(forKey: "resume")
    c = Controller()
    if CommandLine.arguments.contains("--try-universal-buttons") && !c.rememberUniversal {
      c.setButtonMode(.universal)
    }
    if CommandLine.arguments.contains("--enable-login-item") { c.setLogin(true) }
    NSWorkspace.shared.notificationCenter.publisher(
      for: NSWorkspace.didActivateApplicationNotification
    )
    .receive(on: RunLoop.main).sink { [weak self] _ in self?.c.resetButtons() }
    .store(in: &subscriptions)
    // Do not complete a pending single tap or pair edges across sleep.
    for notification in [NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification] {
      NSWorkspace.shared.notificationCenter.publisher(for: notification)
        .sink { [weak self] _ in self?.c.resetButtons() }
        .store(in: &subscriptions)
    }
    let menu = NSMenu()
    menu.delegate = self
    func add(_ title: String, _ action: Selector, _ key: String = "") {
      menu.addItem(withTitle: title, action: action, keyEquivalent: key).target = self
    }
    add("显示 AI Remote", #selector(show))
    pause.target = self
    menu.addItem(pause)
    add("按键方案", #selector(edit))
    add("应用管理", #selector(applications))
    add("Claude Code", #selector(claude))
    menu.addItem(.separator())
    login.target = self
    menu.addItem(login)
    add("版本号  " + appVersion, #selector(copyVersion))
    menu.items.last?.toolTip = "点击复制版本号"
    menu.addItem(.separator())
    add("退出 AI Remote", #selector(quit), "q")
    item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    item.menu = menu
    c.$hot.sink { [weak self] live in
      let img =
        NSImage(
          systemSymbolName: live ? "mic.fill" : "av.remote", accessibilityDescription: "AI Remote")
        ?? NSImage(systemSymbolName: "waveform", accessibilityDescription: "AI Remote")
      img?.isTemplate = true
      self?.item.button?.image = img
    }.store(in: &subscriptions)
    c.$message.combineLatest(c.$name).sink { [weak self] message, status in
      self?.item.button?.toolTip = status + " · " + message
    }.store(in: &subscriptions)
    c.$running.dropFirst().sink { [weak self] run in
      self?.pause.title = run ? "暂停连接" : "开始连接"
      UserDefaults.standard.set(run, forKey: "resume")
    }.store(in: &subscriptions)
    let main = NSMenu()
    let a = NSMenu()
    let edit = NSMenu()
    let first = NSMenuItem()
    main.addItem(first)
    first.submenu = a
    a.addItem(withTitle: "显示 AI Remote", action: #selector(show), keyEquivalent: "0").target = self
    a.addItem(withTitle: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
    a.addItem(withTitle: "退出 AI Remote", action: #selector(quit), keyEquivalent: "q").target = self
    let second = NSMenuItem()
    main.addItem(second)
    second.submenu = edit
    edit.title = "编辑"
    for (title, key, sel) in [
      ("撤销", "z", "undo:"), ("剪切", "x", "cut:"), ("复制", "c", "copy:"), ("粘贴", "v", "paste:"),
      ("全选", "a", "selectAll:"),
    ] {
      edit.addItem(withTitle: title, action: NSSelectorFromString(sel), keyEquivalent: key)
    }
    NSApp.mainMenu = main
    window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 936, height: 636),
      styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
    window.title = "AI Remote"
    window.delegate = self
    window.isReleasedWhenClosed = false
    window.appearance = NSAppearance(named: .aqua)
    window.contentView = NSHostingView(rootView: Dashboard(c: c))
    window.center()
    if !loginLaunch { show() }
    if resume { c.start() }
  }
  func windowWillClose(_ notification: Notification) {
    guard let closing = notification.object as? NSWindow, closing === window else { return }
    c.resetButtons()
    DispatchQueue.main.async { [weak self] in
      guard self?.window.isVisible == false else { return }
      NSApp.setActivationPolicy(.accessory)
    }
    c.testText = ""
    c.recognized = false
  }
  func applicationDidBecomeActive(_ notification: Notification) {
    c?.refresh()
    c?.resetButtons()
  }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    show()
    return true
  }
  func applicationWillTerminate(_ notification: Notification) {
    subscriptions.removeAll()
    c.claude.cancel()
    c.stop()
  }
  func menuNeedsUpdate(_ menu: NSMenu) {
    c.refreshLogin()
    login.title = c.loginNeedsApproval ? "开机启动（需系统批准）…" : "开机启动"
    login.state = c.loginEnabled ? .on : .off
  }
  @objc func toggleLogin() {
    c.refreshLogin()
    c.setLogin(!c.loginEnabled)
    if let error = c.loginError {
      c.loginError = nil
      let alert = NSAlert()
      alert.messageText = "开机启动设置未完成"
      alert.informativeText = error
      alert.runModal()
    }
  }
  @objc func copyVersion() {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(appVersion, forType: .string)
  }
  @objc func show() {
    if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
    if window.isMiniaturized { window.deminiaturize(nil) }
    window.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
  }
  @objc func applications() { c.tab = 3; show() }
  @objc func claude() { c.tab = 4; show() }
  @objc func edit() {
    c.tab = 1
    show()
  }
  @objc func toggle() { if c.running { c.stop() } else { c.start() } }
  @objc func quit() { NSApp.terminate(nil) }
}
if CommandLine.arguments.contains("--login-item-status") {
  switch SMAppService.mainApp.status {
  case .enabled: print("enabled")
  case .requiresApproval: print("requires approval")
  case .notRegistered: print("not registered")
  default: print("unavailable")
  }
  exit(0)
}
let app = NSApplication.shared
let delegate = Delegate()
app.setActivationPolicy(.accessory)
app.delegate = delegate
app.run()
