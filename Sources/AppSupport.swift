import AppKit

// A missing preference on an older installation meant "off". Keep that
// interpretation when migrating, including when the user had paused the app.
enum FirstRun {
  static func configure(_ defaults: UserDefaults, weType: Bool) {
    guard defaults.object(forKey: "initialConfiguration") == nil else { return }
    let old = ["mode", "layout", "otherApps", "resume", "rememberUniversal", "composerGestures",
      "lastVerifiedRemote", "extraCommand"].contains { defaults.object(forKey: $0) != nil }
    if !old {
      defaults.set(true, forKey: "otherApps")
      defaults.set(true, forKey: "composerGestures")
      defaults.set(true, forKey: "rememberUniversal")
      defaults.set(true, forKey: "resume")
      defaults.set(weType ? "微信输入法" : "本机普通话", forKey: "mode")
    }
    defaults.set(1, forKey: "initialConfiguration")
  }
  static var weTypeInstalled: Bool {
    let paths = ["/Library/Input Methods/WeType.app",
      NSHomeDirectory() + "/Library/Input Methods/WeType.app"]
    return paths.contains { Bundle(path: $0)?.bundleIdentifier == "com.tencent.inputmethod.wetype" }
      || NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.tencent.inputmethod.wetype") != nil
  }
}

enum ComposerAction: String, CaseIterable, Codable {
  case send = "发送", line = "换行", focus = "聚焦输入框", down = "向下滚动", up = "向上滚动", off = "不执行"
  var event: UniversalGestures.Action? {
    switch self {
    case .send: return .send
    case .line: return .line
    case .focus: return .focus
    case .down: return .down
    case .up: return .up
    case .off: return nil
    }
  }
}
struct AppRules: Codable, Equatable {
  var disabled: Set<String> = []
  var added: [String: String] = [:]
  var tap = ComposerAction.send
  var double = ComposerAction.line
  var hold = ComposerAction.focus

  func mapped(_ action: UniversalGestures.Action) -> UniversalGestures.Action? {
    switch action {
    case .send: return tap.event
    case .line: return double.event
    case .focus: return hold.event
    default: return action
    }
  }
  static let browsers: Set<String> = ["com.google.Chrome", "com.apple.Safari", "com.microsoft.edgemac",
    "com.brave.Browser", "company.thebrowser.Browser", "org.mozilla.firefox"]
  static func canAdd(_ id: String) -> Bool {
    guard !id.isEmpty, !browsers.contains(id), !ChatApp.builtins.contains(where: { $0.rawValue == id })
    else { return false }
    let name = id.lowercased()
    return !["terminal", "iterm", "warp", "alacritty", "ghostty", "wezterm", "kitty", "vscode",
      "xcode", "claude-code-url-handler", "airemote", "browser", "chromium", "chrome", "firefox",
      "safari", "jetbrains", "todesktop.230313mzl4w4u92"].contains(where: name.contains)
  }
  func target(_ id: String?, onlyCodex: Bool) -> ChatApp? {
    guard let id, !onlyCodex || id == ChatApp.codex.rawValue, !disabled.contains(id) else { return nil }
    if let native = ChatApp.builtins.first(where: { $0.rawValue == id }) { return native }
    return added[id] != nil && Self.canAdd(id) ? .custom : nil
  }

  func ids(onlyCodex: Bool) -> [String] {
    (ChatApp.builtins.map(\.rawValue) + added.keys.sorted()).filter { target($0, onlyCodex: onlyCodex) != nil }
  }
}

extension ChatApp {
  static var builtins: [ChatApp] { allCases.filter { $0 != .custom } }
  var title: String {
    switch self {
    case .codex: return "Codex"
    case .workBuddy: return "WorkBuddy"
    case .dsh: return "DeepSeek Harness"
    case .doubao: return "豆包 / 豆包工作"
    case .doubaoStore: return "豆包 · App Store"
    case .wenxin: return "文心"
    case .zhipu: return "智谱清言"
    case .claude: return "Claude / Claude Code"
    case .qwen: return "千问 / 千问办公"
    case .gemini: return "Gemini"
    case .chatGPT: return "ChatGPT"
    case .kimi: return "Kimi"
    case .custom: return "自定义应用"
    }
  }
}

// Dedicated, one-shot Claude Code input. Never focus a terminal or paste into a shell.
final class ClaudePrompt: ObservableObject {
  @Published var input = ""
  @Published var reply = ""
  @Published private(set) var busy = false
  @Published var focusRequest = 0
  var focused = false
  private var process: Process?
  private let executable: URL?
  init(executable: URL? = ClaudePrompt.installed) { self.executable = executable }
  static var installed: URL? {
    let paths = [NSHomeDirectory() + "/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"]
    return paths.first(where: FileManager.default.isExecutableFile).map { URL(fileURLWithPath: $0) }
  }
  static let arguments = ["--print", "--output-format", "text", "--tools", "", "--strict-mcp-config",
    "--disable-slash-commands", "--no-session-persistence", "--setting-sources", "user"]

  func submit() {
    guard !busy, ComposerGuard.hasText(input) else { return }
    guard let url = executable else { reply = "未找到 Claude Code，请先安装并登录。"; return }
    let task = Process(), pipe = Pipe(), output = Pipe()
    task.executableURL = url
    task.arguments = Self.arguments
    var env = ProcessInfo.processInfo.environment
    env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
    task.environment = env
    task.currentDirectoryURL = FileManager.default.temporaryDirectory
    task.standardInput = pipe
    task.standardOutput = output
    task.standardError = FileHandle.nullDevice
    do { try task.run() } catch { reply = "Claude Code 启动失败，请检查安装。"; return }
    let prompt = input
    input = ""
    process = task
    busy = true
    reply = "等待 Claude Code 回复…"
    DispatchQueue.global(qos: .userInitiated).async {
      try? pipe.fileHandleForWriting.write(contentsOf: Data(prompt.utf8))
      try? pipe.fileHandleForWriting.close()
    }
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      let data = output.fileHandleForReading.readDataToEndOfFile()
      task.waitUntilExit()
      DispatchQueue.main.async {
        guard let self, self.process === task else { return }
        self.busy = false
        self.process = nil
        if task.terminationStatus == 0 && !data.isEmpty {
          self.reply = String(decoding: data, as: UTF8.self)
        } else {
          if self.input.isEmpty { self.input = prompt }
          self.reply = "未取得回复，请检查 Claude Code 的登录、版本和网络。"
        }
      }
    }
  }
  func cancel() {
    if let process, process.isRunning { process.terminate() }
  }
}
