import AppKit
import UniformTypeIdentifiers
import SwiftUI

private let blue = Color(red: 0.16, green: 0.34, blue: 0.92)
private let ink = Color(red: 0.09, green: 0.14, blue: 0.24)
private let muted = Color(red: 0.36, green: 0.41, blue: 0.50)
private let soft = Color(red: 0.94, green: 0.96, blue: 1)
private let mint = Color(red: 0.03, green: 0.52, blue: 0.37)

struct Pad: View {
  let hot: Bool
  var body: some View {
    ZStack {
      Capsule().fill(
        LinearGradient(
          colors: [.white, Color(white: 0.94), Color(white: 0.81)], startPoint: .leading,
          endPoint: .trailing)
      )
      .overlay(Capsule().stroke(.white, lineWidth: 1))
      .shadow(color: ink.opacity(0.2), radius: 12, x: 6, y: 14)
      VStack(spacing: 10) {
        ZStack {
          Circle().fill(
            LinearGradient(
              colors: [Color(white: 0.90), Color(white: 0.99)], startPoint: .top, endPoint: .bottom)
          )
          Circle().fill(.white).frame(width: 42).shadow(color: .black.opacity(0.2), radius: 2, y: 1)
          ForEach(0..<4, id: \.self) { i in
            Image(systemName: "chevron.up").font(.system(size: 8, weight: .bold)).foregroundStyle(
              muted
            )
            .offset(y: -32).rotationEffect(.degrees(Double(i) * 90))
          }
        }.frame(width: 86, height: 86)
        ForEach(0..<4, id: \.self) { i in
          HStack(spacing: 11) {
            ForEach(0..<2, id: \.self) { j in
              let mic = i == 0 && j == 1
              Image(
                systemName: [
                  ["arrow.uturn.backward", "mic.fill"], ["house", "speaker.slash"],
                  ["play.fill", "film"], ["power", "rectangle.portrait.and.arrow.right"],
                ][i][j]
              )
              .font(.system(size: 12, weight: .semibold)).foregroundStyle(mic ? Color.white : ink)
              .frame(width: 32, height: 32).background(
                mic ? (hot ? mint : blue) : Color.white, in: Circle()
              )
              .shadow(color: .black.opacity(0.16), radius: 1.4, y: 1)
            }
          }
        }
        Spacer()
        Image(systemName: "waveform").font(.system(size: 18, weight: .semibold)).foregroundStyle(
          muted
        )
        .padding(.bottom, 24)
      }.padding(.top, 8)
    }.frame(width: 102, height: 324)
  }
}
private struct Tile: ViewModifier {
  func body(content: Content) -> some View {
    content.padding(17).frame(maxWidth: .infinity, alignment: .leading)
      .background(Color.white, in: RoundedRectangle(cornerRadius: 16))
      .overlay(RoundedRectangle(cornerRadius: 16).stroke(ink.opacity(0.07)))
  }
}
private struct Recorder: NSViewRepresentable {
  let done: (Chord?) -> Void
  final class Capture: NSView {
    var handler: ((Chord?) -> Void)?
    override var acceptsFirstResponder: Bool { true }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
      guard window?.firstResponder === self else { return false }
      keyDown(with: event)
      return true
    }
    override func keyDown(with e: NSEvent) {
      if e.keyCode == 53 {
        handler?(nil)
        return
      }
      guard !e.isARepeat else { return }
      let mods = e.modifierFlags.intersection([.control, .shift, .option, .command])
      var name = ""
      for (flag, symbol) in [
        (NSEvent.ModifierFlags.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘"),
      ] where mods.contains(flag) { name += symbol }
      let labels: [UInt16: String] = [
        36: "↩", 48: "Tab", 49: "空格", 51: "⌫", 123: "←", 124: "→", 125: "↓", 126: "↑", 116: "PgUp",
        121: "PgDn",
      ]
      name += labels[e.keyCode] ?? e.charactersIgnoringModifiers?.uppercased() ?? "按键"
      handler?(Chord(e.keyCode, CGEventFlags(rawValue: UInt64(mods.rawValue)), name))
    }
  }
  func makeNSView(context: Context) -> Capture {
    let n = Capture()
    n.handler = done
    DispatchQueue.main.async { n.window?.makeFirstResponder(n) }
    return n
  }
  func updateNSView(_ nsView: Capture, context: Context) {}
}

struct Dashboard: View {
  @ObservedObject var c: Controller
  @State private var record: Press?
  @State private var repairPrompt = false
  @State private var confirmReset = false
  @State private var showCompatibility = false
  @State private var choice = ButtonMode.standard
  @State private var remember = false
  private func commandPicker(_ title: String, _ action: SwiftUI.Binding<ComposerAction>) -> some View {
    Picker(title, selection: action) {
      ForEach(ComposerAction.allCases, id: \.self) { Text($0.rawValue).tag($0) }
    }.frame(maxWidth: 400)
  }
  private func chooseButtons() {
    choice = c.buttonMode
    remember = c.rememberUniversal
    showCompatibility = true
  }
  private let sidebarItems = [
    ("连接与测试", "waveform"), ("按键方案", "slider.horizontal.3"), ("语音与权限", "mic.badge.plus"),
    ("应用管理", "square.grid.2x2"),
  ]
  var body: some View {
    HStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 6) {
        HStack(spacing: 9) {
          Image(systemName: "waveform").font(.system(size: 17, weight: .bold)).foregroundStyle(
            .white
          )
          .frame(width: 34, height: 34).background(blue, in: RoundedRectangle(cornerRadius: 10))
          Text("AI Remote").font(.system(size: 19, weight: .bold, design: .rounded))
        }.padding(.bottom, 36).padding(.leading, 9)
        ForEach(sidebarItems.indices, id: \.self) { i in
          Button {
            c.tab = i
            c.refresh()
          } label: {
            HStack(spacing: 9) {
              Image(systemName: sidebarItems[i].1).frame(width: 20)
              Text(sidebarItems[i].0).fontWeight(.medium)
              Spacer()
            }.padding(.horizontal, 12).frame(height: 41)
              .background(c.tab == i ? soft : .clear, in: RoundedRectangle(cornerRadius: 10))
              .foregroundStyle(c.tab == i ? blue : muted)
          }.buttonStyle(.plain)
        }
        Spacer()
        Text("Chromecast · G9N9N").font(.system(size: 12, weight: .medium))
        HStack {
          Circle().fill(c.paired ? mint : Color.orange).frame(width: 7, height: 7)
          Text(c.paired ? "语音已连接" : "语音未连接")
          if let p = c.power { Text("\(p)%") }
        }.font(.caption).foregroundStyle(muted)
        Divider().padding(.vertical, 8)
        Text("AI REMOTE  ·  \(appVersion) β").font(.system(size: 10, weight: .semibold, design: .monospaced))
          .foregroundStyle(muted)
      }.padding(.vertical, 28).padding(.horizontal, 16).frame(width: 194).background(.white)
      VStack(alignment: .leading, spacing: 17) {
        HStack {
          VStack(alignment: .leading, spacing: 6) {
            Text(c.tab == 4 ? "Claude Code" : sidebarItems[c.tab].0).font(.system(size: 25, weight: .bold))
            Text(["配对、授权，然后试说一句。", "直接使用预设，或选择按键修改动作。", "只有选用微信输入法时，才需要虚拟麦克风。", "选择哪些 Mac 应用可以响应普通按键。", "使用本机命令行客户端提问。"][c.tab])
              .foregroundStyle(muted)
          }
          Spacer()
          if c.tab == 0 {
            Button(c.running ? "暂停连接" : "开始连接") { if c.running { c.stop() } else { c.start() } }
              .buttonStyle(.borderedProminent).controlSize(.large)
          } else {
            Button("返回测试") { c.tab = 0 }.controlSize(.large)
          }
        }.frame(height: 59)
        switch c.tab {
        case 0: connect
        case 1:
          if c.buttonMode.usesGestures {
            VStack(alignment: .leading, spacing: 14) {
              Text(c.buttonMode.rawValue).font(.title2.bold())
              Text(c.gestureScope + " · 使用任意普通蓝牙键").foregroundStyle(muted)
              if c.buttonMode == .composer {
                Text("按住语音键说话，松开后核对文字。普通键长按约一秒后松开。").foregroundStyle(muted)
                commandPicker("单击", $c.rules.tap)
                commandPicker("双击", $c.rules.double)
                commandPicker("长按", $c.rules.hold)
                Picker("短按一次再长按", selection: $c.extraCommand) {
                  ForEach(ExtraCommand.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.frame(maxWidth: 400)
                Button("恢复默认手势") {
                  c.rules.tap = .send
                  c.rules.double = .line
                  c.rules.hold = .focus
                  c.extraCommand = .off
                }
              } else {
                Text("短按向下滚动，长按向上滚动，双击聚焦会话输入框。")
              }
              Text("普通键共用以上动作。原先的独立按键方案已保留。").foregroundStyle(muted)
              Button("切换模式与启动设置") { chooseButtons() }
            }.modifier(Tile())
          } else { editor }
        case 3: ApplicationPane(c: c)
        case 4: ClaudePane(chat: c.claude)
        default: settings
        }
        Spacer(minLength: 0)
      }.padding(.horizontal, 28).padding(.top, 22).padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity).background(
          Color(red: 0.966, green: 0.973, blue: 0.986))
    }.frame(width: 936, height: 636).foregroundStyle(ink).tint(blue).environment(
      \.colorScheme, .light
    )
    .sheet(isPresented: SwiftUI.Binding(get: { record != nil }, set: { if !$0 { record = nil } })) {
      VStack(spacing: 18) {
        Text("按下想使用的快捷键").font(.title2.bold())
        Text("例如 ⌘ Z。按 Esc 取消。").foregroundStyle(muted)
        Button("取消") { record = nil }
        if let p = record {
          Recorder { value in
            if let value { c.set(c.selected, p, Binding(job: .custom, key: value)) }
            record = nil
          }.frame(width: 3, height: 3)
        }
      }.padding(36)
    }
    .sheet(isPresented: $showCompatibility) {
      VStack(alignment: .leading, spacing: 14) {
        Text("普通按键").font(.title2.bold())
        Picker("模式", selection: $choice) {
          ForEach(ButtonMode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }.pickerStyle(.segmented).labelsHidden()
        switch choice {
        case .standard:
          Text("通过系统 HID 设备接收按键，使用已保存的按键方案。没有按键设备时可试用通用按键。")
        case .individual:
          Text("系统能提供具体键值时，按键方案中的单击和双击有效。若系统隐藏了键值，请选通用按键。此选项仅本次生效。")
        case .composer:
          Text("长按\(c.rules.hold.rawValue) · 双击\(c.rules.double.rawValue) · 单击\(c.rules.tap.rawValue)").font(.headline).foregroundStyle(blue)
          Text("请在「应用管理」选择客户端，在「按键方案」自定义手势。按住语音键说话。双击间隔在 0.48 秒内，漏报可能误发，请先核对草稿。")
          Toggle("下次启动时继续使用语音发送", isOn: $remember)
        case .universal:
          Text("任意普通键执行同一套动作，在限定的 AI 应用前台生效。不会改动已保存的独立键位。")
          Text("短按下滚　·　长按上滚　·　双击聚焦输入框").font(.headline).foregroundStyle(blue)
          Text("长按约一秒，松开执行。按键数据不完整可能漏判或误判。语音键仍按住说话。").foregroundStyle(muted)
          Toggle("下次启动时继续使用通用按键", isOn: $remember)
        }
        if choice != .standard {
          Text("连接期间读取实时蓝牙日志，可能涉及其他设备。仅处理与遥控器通知匹配的输入报告，不保存、不上传，不更改系统日志设置。恢复标准按键后停止读取。")
            .font(.callout).foregroundStyle(muted)
        }
        HStack {
          Button("取消") { showCompatibility = false }
          Spacer()
          Button("应用") {
            c.setButtonMode(choice, remember: remember)
            showCompatibility = false
          }.buttonStyle(.borderedProminent)
        }
      }.frame(width: 430).padding(24).fixedSize(horizontal: false, vertical: true)
    }
    .alert("恢复当前方案的默认按键？", isPresented: $confirmReset) {
      Button("取消", role: .cancel) {}
      Button("恢复", role: .destructive) { c.restore() }
    }
  }
  private func title(_ step: String, _ name: String) -> some View {
    HStack(spacing: 9) {
      Text(step).font(.system(size: 12, weight: .bold, design: .rounded)).foregroundStyle(blue)
        .frame(width: 25, height: 25).background(soft, in: Circle())
      Text(name).font(.system(size: 16, weight: .semibold))
    }
  }
  private func mark(_ ok: Bool, _ text: String) -> some View {
    Label(text, systemImage: ok ? "checkmark.circle.fill" : "circle")
      .foregroundStyle(ok ? mint : muted).font(.system(size: 12, weight: .medium))
  }
  private var connect: some View {
    HStack(alignment: .top, spacing: 15) {
      VStack(spacing: 6) {
        Text("GOOGLE TV").font(.system(size: 11, weight: .bold, design: .monospaced)).tracking(2.2)
          .padding(.top, 23)
        Text("G9N9N").font(.system(size: 22, weight: .bold, design: .rounded))
        Spacer()
        Pad(hot: c.hot).rotationEffect(.degrees(11))
        Spacer()
        Text(c.name).multilineTextAlignment(.center).font(.system(size: 13, weight: .medium))
          .padding(.horizontal, 9).padding(.bottom, 23)
      }
      .frame(width: 208, height: 501)
      .background(
        LinearGradient(
          colors: [
            Color(red: 0.86, green: 0.9, blue: 1), Color(red: 0.86, green: 0.96, blue: 0.96),
          ], startPoint: .topLeading, endPoint: .bottomTrailing),
        in: RoundedRectangle(cornerRadius: 21))
      VStack(alignment: .leading, spacing: 12) {
        VStack(alignment: .leading, spacing: 9) {
          HStack {
            title("1", "连接遥控器")
            Spacer()
            if let token = c.recovery.token {
              Button("完成重连") { c.finishRecovery(token) }.buttonStyle(.borderedProminent)
            } else if c.running || c.demo {
              Button("恢复普通键") { repairPrompt = true }
                .disabled(!c.canRecover && !c.demo)
                .alert("重新连接遥控器？", isPresented: $repairPrompt) {
                  Button("暂停重连并打开蓝牙") { c.beginRecovery() }
                  Button("取消", role: .cancel) {}
                } message: {
                  Text("语音和按键会暂停最多 2 分钟。只断开 Chromecast Remote，长按返回＋主页到灯闪，再在蓝牙里连接它。若灯长亮，可取下一节遥控器电池再装回。无需关闭蓝牙或断开耳机。")
                }
            }
            Button("打开蓝牙") { c.open("com.apple.BluetoothSettings") }
          }
          Text(c.recovery.active ? "长按返回＋主页至灯闪，在蓝牙中连接 Chromecast Remote。点「完成重连」，或等 2 分钟自动重试。" : "长按返回＋主页至灯闪，在蓝牙里连接 Chromecast Remote。语音正常但方向键没反应时，点「恢复普通键」。")
            .foregroundStyle(muted).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
        }.modifier(Tile())
        VStack(alignment: .leading, spacing: 9) {
          HStack {
            title("2", "允许控制与语音")
            Spacer()
            Button("设置权限") {
              c.tab = 2
              c.refresh()
            }
          }
          HStack(spacing: 14) {
            mark(c.input, "输入监控")
            mark(c.ax, "辅助功能")
            mark(c.mode == .local ? c.speech : c.readyMic, c.mode == .local ? "本机识别" : "BlackHole 2ch")
          }
        }.modifier(Tile())
        VStack(alignment: .leading, spacing: 11) {
          HStack {
            title("3", "试试按键和说话")
            Spacer()
            Text(c.lastKey).font(.caption).foregroundStyle(muted)
          }
          Text(c.buttonMode == .composer ? "长按\(c.rules.hold.rawValue)，双击\(c.rules.double.rawValue)，单击\(c.rules.tap.rawValue)。此页只显示手势。" : c.buttonMode == .universal ? "短按下滚，长按上滚，双击聚焦。此页只显示测试结果。" : "点下方输入框，按住语音键说一句，松开看文字。").foregroundStyle(muted)
          TextField("识别结果只在这里显示", text: $c.testText, axis: .vertical)
            .textFieldStyle(.plain).lineLimit(2...3).padding(11)
            .background(soft, in: RoundedRectangle(cornerRadius: 10))
            .onChange(of: c.testText) { _, v in
              c.updateTestText(v)
            }
          HStack {
            mark(c.heard, "收到声音")
            ProgressView(value: min(1, c.level * 6)).frame(width: 65)
            Spacer()
            mark(c.recognized, "测试框有文字")
          }
          Text(c.message).font(.caption).foregroundStyle(muted).lineLimit(2).fixedSize(
            horizontal: false, vertical: true)
        }.modifier(Tile())
        HStack {
          Text((c.buttonMode.usesGestures ? c.gestureScope : c.layout.scheme.rawValue) + " · " + c.mode.title).foregroundStyle(muted)
          Spacer()
          Button(c.buttonMode.usesGestures ? c.buttonMode.rawValue + " ✓" : (c.compatibility ? "兼容已开" : "按键兼容")) { chooseButtons() }
          Button("打开 Codex  ↗") { c.launch() }
        }
        .padding(.horizontal, 5)
      }
    }
  }
  private var editor: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Picker("方案", selection: $c.layout.scheme) {
          ForEach(Scheme.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }.frame(width: 222)
        Spacer()
        Button("恢复当前方案") { confirmReset = true }
      }
      HStack(alignment: .top, spacing: 16) {
        VStack(spacing: 4) {
          ForEach(Key.allCases, id: \.self) { k in
            Button {
              c.selected = k
            } label: {
              HStack {
                Text(k.rawValue)
                Spacer()
                Text(c.layout.lookup(k, .tap).title).foregroundStyle(muted)
              }
              .padding(.horizontal, 10).frame(height: 24)
              .background(c.selected == k ? soft : .clear, in: RoundedRectangle(cornerRadius: 8))
            }.buttonStyle(.plain)
          }
        }.frame(width: 222).modifier(Tile()).frame(width: 256)
        VStack(alignment: .leading, spacing: 17) {
          Text(c.selected.rawValue + " 键").font(.title2.bold())
          ForEach(Press.allCases, id: \.self) { p in
            let b = c.layout.lookup(c.selected, p)
            HStack {
              Text(p.rawValue).foregroundStyle(muted)
              Spacer()
              Menu {
                ForEach(Job.allCases, id: \.self) { j in
                  Button(j.rawValue) {
                    if j == .custom { record = p } else { c.set(c.selected, p, Binding(job: j)) }
                  }
                }
              } label: {
                Text(b.title)
              }.frame(width: 175)
            }
          }
          Divider()
          Text("选择「自定义…」后按下键盘组合键。更改会自动保存在本机。").foregroundStyle(muted).fixedSize(
            horizontal: false, vertical: true)
          Toggle("仅在 Codex 中执行", isOn: $c.restrictToCodex).toggleStyle(.switch)
          Text("打开 Codex 的动作始终可用。要控制其他应用，请关闭上方开关。滚动时将指针移到正文。").font(.caption).foregroundStyle(muted)
            .fixedSize(horizontal: false, vertical: true)
          Text("语音键始终保留按住说话。").foregroundStyle(blue)
        }.modifier(Tile())
      }
    }
  }
  private func permission(_ i: Int, _ t: String, _ detail: String, _ done: Bool) -> some View {
    HStack {
      VStack(alignment: .leading, spacing: 5) {
        Text(t).fontWeight(.semibold)
        Text(detail).font(.caption).foregroundStyle(muted)
      }
      Spacer()
      if done { mark(true, "已允许") } else { Button("授权") { c.authorize(i) } }
    }.frame(minHeight: 44)
  }
  private var settings: some View {
    VStack(alignment: .leading, spacing: 13) {
      VStack(alignment: .leading, spacing: 12) {
        Picker("输入方式", selection: SwiftUI.Binding(get: { c.mode }, set: { c.changeMode($0) })) {
          ForEach(Mode.allCases, id: \.self) { Text($0.title).tag($0) }
        }.pickerStyle(.segmented)
        if c.mode == .local {
          Text("在 Mac 上识别普通话，不上传声音。需要本机普通话听写资源。若不可用，请在「系统设置 → 键盘 → 听写」中添加普通话，或改用微信输入法。")
            .foregroundStyle(muted).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
        } else {
          Text("微信输入法 → 语音输入 → 麦克风选 BlackHole 2ch，按住说话设为 Fn。系统和会议应用继续选耳机。")
            .foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
          Text(c.routeState.hint).font(.callout).foregroundStyle(c.readyMic ? mint : ink)
            .fixedSize(horizontal: false, vertical: true)
        }
      }.modifier(Tile())
      VStack(alignment: .leading, spacing: 10) {
        HStack {
          Text("系统权限").font(.headline)
          Spacer()
          Button("重新检查") { c.refresh() }
        }
        permission(0, "输入监控", "识别 Google 遥控器上的按键。", c.input)
        Divider()
        permission(1, "辅助功能", "向当前应用输入文字和快捷键。", c.ax)
        if c.mode == .local {
          Divider()
          permission(
            2, "语音识别", c.permitted && !c.speech ? "已授权，但当前没有可用的本机普通话识别。" : "只在按住语音键时处理遥控器声音。",
            c.permitted)
        }
      }.modifier(Tile())
      HStack {
        Text("首次授权后若系统要求退出，请重新打开 AI Remote。").font(.caption).foregroundStyle(muted)
        Spacer()
        Button("蓝牙权限") { c.open("com.apple.preference.security?Privacy_Bluetooth") }
      }
      HStack(spacing: 16) {
        Toggle("仅在 Codex 中执行按键和输入", isOn: $c.restrictToCodex)
        Spacer()
        if c.loginNeedsApproval {
          Button("在系统设置中允许登录启动") { c.setLogin(true) }
        } else {
          Toggle("登录后自动启动", isOn: SwiftUI.Binding(
            get: { c.loginEnabled }, set: { c.setLogin($0) }))
            .help("登录后在菜单栏启动，恢复上次的连接状态")
        }
      }
      .alert("登录后自动启动", isPresented: SwiftUI.Binding(
        get: { c.loginError != nil }, set: { if !$0 { c.loginError = nil } })) {
        Button("知道了", role: .cancel) { c.loginError = nil }
      } message: { Text(c.loginError ?? "") }
    }
  }
}

private struct ApplicationPane: View {
  @ObservedObject var c: Controller
  @State private var warning = ""
  private func add() {
    let dialog = NSOpenPanel()
    dialog.directoryURL = URL(fileURLWithPath: "/Applications")
    dialog.allowedContentTypes = [.applicationBundle]
    dialog.prompt = "添加"
    guard dialog.runModal() == .OK, let url = dialog.url,
      let id = Bundle(url: url)?.bundleIdentifier else { return }
    guard AppRules.canAdd(id) else {
      warning = "已内置的应用、终端、浏览器或代码编辑器不能作为自定义应用添加。"
      return
    }
    c.rules.added[id] = url.deletingPathExtension().lastPathComponent
    c.rules.disabled.remove(id)
    warning = ""
  }
  private func row(_ id: String, _ name: String, custom: Bool) -> some View {
    HStack {
      Text(name)
      Spacer()
      Toggle(name, isOn: SwiftUI.Binding(get: { !c.rules.disabled.contains(id) }, set: { enabled in
        if enabled { c.rules.disabled.remove(id) } else { c.rules.disabled.insert(id) }
      })).labelsHidden().toggleStyle(.switch).controlSize(.small).tint(blue)
      if custom {
        Button("移除") {
          c.rules.added[id] = nil
          c.rules.disabled.remove(id)
        }.buttonStyle(.borderless)
      } else {
        Text(NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) != nil ? "已安装" :
          id == ChatApp.claude.rawValue && ClaudePrompt.installed != nil ? "已装命令行" : "未安装")
          .font(.caption).foregroundStyle(muted).frame(width: 80, alignment: .trailing)
      }
    }.padding(.vertical, 2).help(id)
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Toggle("仅在 Codex 中执行按键和输入", isOn: $c.restrictToCodex)
        Spacer()
        Button("添加应用…", action: add)
      }
      if !warning.isEmpty { Text(warning).foregroundStyle(.orange).font(.callout) }
      ScrollView {
        VStack(spacing: 6) {
          ForEach(ChatApp.builtins, id: \.rawValue) { app in
            row(app.rawValue, app.title, custom: false)
          }
          ForEach(c.rules.added.keys.sorted(), id: \.self) { id in
            row(id, c.rules.added[id] ?? id, custom: true)
          }
        }.padding(.trailing, 12)
      }
      Divider()
      Text(c.restrictToCodex ? "已限制为 Codex。关闭上方开关可使用其他应用。" :
        "列表控制普通按键。语音仍可用于其他应用。自定义应用使用多行输入框，回车发送，Shift + 回车换行。请先用空白草稿测试。")
        .font(.callout).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
    }.modifier(Tile())
  }
}

private struct ClaudePane: View {
  @ObservedObject var chat: ClaudePrompt
  @FocusState private var focused: Bool
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text("每次独立提问，使用本机 claude 命令和当前账号。发送后由 Claude 处理，可能计费。此处禁用工具，不会控制终端或修改项目。")
        .foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
      ScrollView {
        Text(chat.reply.isEmpty ? "回复会显示在这里" : chat.reply)
          .foregroundStyle(chat.reply.isEmpty ? muted : ink).textSelection(.enabled)
          .frame(maxWidth: .infinity, alignment: .leading)
      }
      Divider()
      TextEditor(text: $chat.input).focused($focused).frame(height: 115).padding(8)
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(blue.opacity(focused ? 0.7 : 0.18)))
        .onChange(of: focused) { _, value in chat.focused = value }
        .onChange(of: chat.focusRequest) { _, _ in focused = true }
        .onDisappear { chat.focused = false }
      HStack {
        Text(ClaudePrompt.installed == nil ? "请先安装并登录 Claude Code" : "本机 Claude Code · 单次提问")
          .font(.callout).foregroundStyle(muted)
        Spacer()
        if chat.busy { Button("停止") { chat.cancel() } }
        else {
          Button("发送给 Claude") { chat.submit() }.buttonStyle(.borderedProminent)
            .disabled(!ComposerGuard.hasText(chat.input) || ClaudePrompt.installed == nil)
        }
      }
    }.modifier(Tile())
  }
}
