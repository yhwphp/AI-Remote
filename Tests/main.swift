import AppKit
import Carbon
import Foundation
import SwiftUI

precondition(appVersion == CommandLine.arguments.last)
precondition(Bundle.main.bundleIdentifier == "app.airemote.g9n9n.tests")
let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
func wait(_ delay: Double) { RunLoop.main.run(until: Date().addingTimeInterval(delay)) }
let controller = Controller(demo: true)
let window = NSWindow(
  contentRect: NSRect(x: 0, y: 0, width: 936, height: 636), styleMask: .borderless,
  backing: .buffered, defer: false)
window.appearance = NSAppearance(named: .aqua)
let host = NSHostingView(rootView: Dashboard(c: controller))
window.contentView = host
func render(_ tab: Int, _ suffix: String = "") {
  controller.tab = tab
  wait(0.12)
  host.layoutSubtreeIfNeeded()
  let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
  host.cacheDisplay(in: host.bounds, to: rep)
  try! rep.representation(using: .png, properties: [:])!.write(
    to: URL(fileURLWithPath: "Build/page\(tab)\(suffix).png"))
}
for t in 0...2 { render(t) }
precondition(
  supportedName("Chromecast Remote") && !supportedName("MI RC")
    && !supportedName("Xiaomi Bluetooth Remote 2 Pro") && !supportedName(nil))
var frame = VoicePacket()
precondition(frame.samples(Data([0x78])) == [11, 9])
frame.modern = false
precondition(frame.samples(Data([0, 0, 0, 0xff, 0xff, 0, 0x78])) == [-1, 10, 8])
precondition(frame.samples(Data([1, 0])).isEmpty)
frame.sync([0, 0, 255], offset: 0)
precondition(frame.decoder.index == 88)
print("PASS: name filter, ADPCM v1, legacy, invalid frames")
var layout = Layout()
let engine = Gestures()
engine.binding = { layout.lookup($0, $1) }
var events: [Job] = []
engine.fire = { events.append($0.job) }
func tap(_ k: Key) {
  engine.press(k)
  engine.release()
}
tap(.ok)
tap(.ok)
wait(0.37)
precondition(events == [.line])
tap(.ok)
wait(0.37)
precondition(events == [.line, .send])
tap(.up)
wait(0.4)
precondition(events.last == .prev)
tap(.left)
tap(.left)
wait(0.35)
precondition(events.last == .all)
engine.press(.down)
wait(0.74)
engine.release()
let n = events.count
wait(0.32)
precondition(events.count == n && events.last == .down && !events.contains(.next))
tap(.ok)
engine.reset()
wait(0.35)
precondition(events.count == n)
engine.press(.back)
wait(0.57)
engine.reset()
let n2 = events.count
wait(0.3)
precondition(events.count == n2)
let id = layout.id(.left, .tap)
layout.edits[id] = Binding(job: .custom, key: Chord(6, .maskCommand, "⌘Z"))
let copy = try JSONDecoder().decode(Layout.self, from: JSONEncoder().encode(layout))
precondition(copy.lookup(.left, .tap).title == "⌘Z")
layout.scheme = .write
precondition(layout.lookup(.left, .tap).job == .undo)
print(
  "PASS: quick double never sends, single submit, previous, select all, scroll release, pending and hold cancellation, saved custom shortcut, profile isolation, UI previews"
)

let device = UUID()
let marker = "Dispatching GATT notification for device \"\(device.uuidString)\""
let otherMarker = "Dispatching GATT indication for device \"\(UUID().uuidString)\""
let inputPrefix = "Updated input report for ID #"
let pressed = inputPrefix + "1: <03>"
let released = inputPrefix + "1: <00>"
var filter = ShortReportFilter(target: device)
func receive(_ data: String, _ time: Double) -> ShortReportFilter.Event? {
  _ = filter.parse(marker, at: time)
  return filter.parse(data, at: time + 0.01)
}
precondition(filter.parse(pressed, at: 0) == .unverified)
precondition(receive(pressed, 1) == nil)
precondition(receive(pressed, 1.02) == nil)
precondition(receive(released, 1.1) == .tap(.up))
precondition(receive(released, 1.2) == nil)
precondition(receive(inputPrefix + "2: {length = 2, bytes = 0x2402}", 2) == nil)
precondition(receive(inputPrefix + "2: <00 00>", 2.1) == .tap(.back))
precondition(receive(inputPrefix + "2: <private>", 3) == .redacted)
let sonoma = "Dispatching GATT indication for device \"\(device.uuidString)\" to session \"test\""
_ = filter.parse(sonoma, at: 3.1)
precondition(filter.parse(inputPrefix + "1: <private>", at: 3.101) == .redacted)
_ = filter.parse(otherMarker, at: 3.2)
precondition(filter.parse(inputPrefix + "1: <private>", at: 3.201) == .unverified)
precondition(receive(inputPrefix + "3: <private>", 3.3) == nil)
_ = filter.parse(sonoma, at: 3.4)
precondition(filter.parse(pressed, at: 3.4003) == nil)
_ = filter.parse(sonoma, at: 3.5)
precondition(filter.parse(released, at: 3.5003) == .tap(.up))
_ = filter.parse(otherMarker, at: 4)
precondition(filter.parse(pressed, at: 4.1) == .unverified)
precondition(receive(released, 4.2) == nil)
_ = filter.parse(marker, at: 5)
precondition(filter.parse(pressed, at: 5.4) == .unverified)
precondition(receive(pressed, 6) == nil)
precondition(receive(released, 8) == nil)
precondition(receive(pressed, 9) == nil)
precondition(receive(inputPrefix + "1: <ZZ>", 9.1) == nil)
precondition(receive(released, 9.2) == nil)
precondition(ButtonReport.decode(id: 1, bytes: [0,7]) == .press(.ok))
precondition(ButtonReport.decode(id: 1, bytes: [3,7]) == nil)
precondition(ButtonReport.decode(id: 1, bytes: [9]) == nil)
precondition(ButtonReport.decode(id: 2, bytes: [0x41]) == nil)
precondition(ButtonReport.decode(id: 3, bytes: [0x41,0]) == nil)
let indices: [UInt8] = [3,4,5,6,7,11,10,12,13,8,14,15,17,1]
precondition(indices.count == Key.allCases.count)
for (index,key) in zip(indices, Key.allCases) {
  precondition(ButtonReport.decode(id: 1, bytes: [index]) == .press(key))
}
for (usage,key) in Key.table {
  precondition(ButtonReport.decode(id: 2, bytes: [UInt8(usage & 255), UInt8(usage >> 8)]) == .press(key))
}
print("PASS: short reports, all 14 keys, duplicate/release, invalid, expired, hidden and unrelated reports")

precondition(Controller.wechatStatus(heard: false, testing: true, hasText: false).contains("未收到"))
precondition(Controller.wechatStatus(heard: true, testing: true, hasText: false).contains("本机普通话"))
precondition(Controller.wechatStatus(heard: true, testing: true, hasText: true).contains("测试框已有文字"))
precondition(!Controller.wechatStatus(heard: true, testing: false, hasText: true).contains("已有文字"))
print("PASS: distinguish audio arrival from confirmed test field text")

precondition(Mode.allCases.map { $0.title } == ["本机普通话", "微信输入法"])
precondition(Mode.restored("微信输入法") == .direct && Mode.restored("微信 · 独立") == .direct)
precondition(Mode.restored(nil) == .local && Mode.restored("本机普通话") == .local)
precondition(Mode(rawValue: "微信 · 独立") == .direct)
precondition(!DirectMic.State.missing.available && !DirectMic.State.systemDefault.available)
precondition(DirectMic.State.ready(12,48000).available)
controller.changeMode(.direct)
controller.routeState = .ready(12,48000)
controller.readyMic = true
render(2, "direct")
controller.heard = true
controller.updateTestText("测试")
precondition(controller.recognized)
controller.routeState = .missing
controller.readyMic = false
render(2, "missing")
controller.changeMode(.local)
precondition(!controller.recognized && controller.testText.isEmpty)
print("PASS: independent mode, legacy preferences, connected/missing previews")
print("Local HAL status:", DirectMic.status().hint, "WeType selected:", DirectMic.weTypeSelected)

let loginEvent = NSAppleEventDescriptor(eventClass: AEEventClass(kCoreEventClass),
  eventID: AEEventID(kAEOpenApplication), targetDescriptor: nil,
  returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
precondition(!Controller.isLoginLaunch(nil) && !Controller.isLoginLaunch(loginEvent))
loginEvent.setParam(NSAppleEventDescriptor(enumCode: OSType(keyAELaunchedAsLogInItem)),
  forKeyword: AEKeyword(keyAEPropData))
precondition(Controller.isLoginLaunch(loginEvent))
loginEvent.removeParamDescriptor(withKeyword: AEKeyword(keyAEPropData))
loginEvent.setParam(NSAppleEventDescriptor(boolean: true), forKeyword: AEKeyword(keyAELaunchedAsLogInItem))
precondition(Controller.isLoginLaunch(loginEvent))
print("PASS: distinguish manual launch and login events")

let remembered = UUID()
precondition(RemoteChoice.select(connected: 0, saved: nil) == .wait)
precondition(RemoteChoice.select(connected: 0, saved: "bad-id") == .wait)
precondition(RemoteChoice.select(connected: 0, saved: remembered.uuidString) == .remembered(remembered))
precondition(RemoteChoice.select(connected: 1, saved: remembered.uuidString) == .connected)
precondition(RemoteChoice.select(connected: 2, saved: remembered.uuidString) == .ambiguous)
print("PASS: first pairing, invalid cache, reconnect, replacement and multiple remotes")

// Unified log timestamps advance through sleep, even when systemUptime does not.
let liveReport = mach_continuous_time()
precondition(ReportClock.isFresh(liveReport))
let sleepTicks = UInt64(37.077 / ReportClock.secondsPerTick)
let wakeTicks = UInt64(19676 / ReportClock.secondsPerTick) + sleepTicks
precondition(ReportClock.isFresh(wakeTicks, at: wakeTicks + UInt64(0.003 / ReportClock.secondsPerTick)))
precondition(!ReportClock.isFresh(wakeTicks + 1, at: wakeTicks))
precondition(!ReportClock.isFresh(wakeTicks - sleepTicks, at: wakeTicks))
precondition(!ReportClock.isFresh(wakeTicks, at: wakeTicks + UInt64(0.76 / ReportClock.secondsPerTick)))
print("PASS: fresh post-wake reports, stale pre-sleep reports and future timestamps")

var simple = ShortReportFilter(target: device, universal: true)
let hidden = inputPrefix + "1: <private>"
_ = simple.parse(sonoma, at: 10)
precondition(simple.parse(hidden, at: 10.001) == .edge(10.001))
precondition(simple.parse(hidden, at: 10.002) == .unverified)
_ = simple.parse(otherMarker, at: 11)
precondition(simple.parse(hidden, at: 11.0004) == .unverified)
_ = simple.parse(sonoma, at: 12)
precondition(simple.parse(hidden, at: 12.1) == .unverified)
_ = simple.parse(sonoma, at: 13)
precondition(simple.parse(inputPrefix + "2: <private>", at: 13.001) == .unverified)
_ = simple.parse(sonoma, at: 14)
precondition(simple.parse(pressed, at: 14.001) == .unverified)
let ordered = OrderedReports(target: device, universal: true)
var orderedEvents: [ShortReportFilter.Event] = []
ordered.emit = { value, _ in orderedEvents.append(value) }
func ticks(_ seconds: Double) -> UInt64 { UInt64(seconds / ReportClock.secondsPerTick) }
ordered.append((ticks(1.001), hidden))
ordered.append((ticks(1), sonoma))
ordered.drain(through: ticks(1.01))
precondition(orderedEvents == [.edge(ReportClock.seconds(ticks(1.001)))])
ordered.append((ticks(2.002), hidden))
ordered.append((ticks(2.001), otherMarker))
ordered.append((ticks(2), sonoma))
ordered.drain(through: ticks(2.01))
precondition(orderedEvents.last == .unverified)
ordered.append((ticks(3), sonoma))
ordered.append((ticks(3.137), hidden))
ordered.drain(through: ticks(3.2))
precondition(orderedEvents.count == 3 && orderedEvents.last == .unverified)
print("PASS: reordered log records, intervening device and stale identity rejected")
let ug = UniversalGestures()
var commands: [UniversalGestures.Action] = []
ug.fire = { commands.append($0) }
func edges(_ times: Double...) { for t in times { ug.edge(at: t) } }
edges(1, 1.14)
wait(0.43)
precondition(commands == [.down])
edges(2, 2.89)
precondition(commands == [.down,.up])
edges(4, 4.10, 4.23, 4.34)
wait(0.43)
precondition(commands == [.down,.up,.focus])
edges(5, 5.1)
ug.reset(until: 6)
edges(5.2,5.28,7,7.002,8)
ug.reset()
edges(9,15)
wait(0.45)
precondition(commands == [.down,.up,.focus])
controller.setButtonMode(.universal, remember:true)
precondition(controller.rememberUniversal && controller.compatibility)
render(1,"common")
controller.setButtonMode(.standard)
precondition(!controller.rememberUniversal && !controller.compatibility)
print("PASS: redacted target report pairs, short, hold, double, suppression, stale events, mode selection")

precondition(!ComposerGuard.canSend(focused: false, hasText: true, busy: false))
precondition(!ComposerGuard.canSend(focused: true, hasText: ComposerGuard.hasText(""), busy: false))
precondition(!ComposerGuard.canSend(focused: true, hasText: ComposerGuard.hasText("  \n"), busy: false))
precondition(!ComposerGuard.canSend(focused: true, hasText: ComposerGuard.hasText("好"), busy: true))
precondition(ComposerGuard.canSend(focused: true, hasText: ComposerGuard.hasText("好"), busy: false))
print("PASS: Codex empty paragraph, lost focus and voice suppression")
let writer = UniversalGestures()
writer.composer = true
var results: [UniversalGestures.Action] = []
writer.fire = { results.append($0) }
writer.edge(at: 0.048)
writer.rejectGroup(at: 0.184)
writer.edge(at: 0.272)
writer.edge(at: 0.467)
wait(0.62)
precondition(results.isEmpty)
print("PASS: uncertain double tap cannot issue a single send")
writer.edge(at: 1)
writer.edge(at: 1.12)
wait(0.41)
precondition(results.isEmpty)
writer.edge(at: 1.54)
writer.edge(at: 1.68)
wait(0.60)
precondition(results == [.line])
writer.edge(at: 3)
writer.edge(at: 3.12)
wait(0.60)
precondition(results == [.line, .send])
writer.edge(at: 5)
writer.edge(at: 6)
writer.edge(at: 7)
writer.edge(at: 7.2)
writer.reset()
wait(0.60)
precondition(results == [.line, .send, .focus])
for t in [9.0, 9.12, 9.28, 10.2] { writer.edge(at: t) }
wait(0.60)
precondition(results == [.line, .send, .focus, .extra])
precondition(controller.extraCommand == .off)
controller.restrictToCodex = false
controller.setButtonMode(.composer, remember: true)
precondition(controller.rememberUniversal && controller.buttonMode == .composer)
render(1,"composer")
print("PASS: composer double newline without send, delayed single send, hold focus, tap-hold, cancel")

precondition(ChatApp.allowed("com.openai.codex", onlyCodex: true))
for id in ["com.tencent.workbuddy.mac", "com.deepseek.dsh"] {
  precondition(ChatApp.allowed(id, onlyCodex: false))
  precondition(!ChatApp.allowed(id, onlyCodex: true))
}
precondition(!ChatApp.allowed("com.tencent.workbuddy.mac.helper", onlyCodex: false))
precondition(!ChatApp.allowed(nil, onlyCodex: false))
precondition(ChatApp.codex.matches(editor: ["ProseMirror"], parent: ["ComposerLayoutBody-a"], container: []))
precondition(!ChatApp.codex.matches(editor: ["ProseMirror"], parent: ["question"], container: []))
precondition(ChatApp.workBuddy.matches(editor: ["_editable_a"], parent: [], container: ["cr-input-container"]))
precondition(!ChatApp.workBuddy.matches(editor: ["_editable_a"], parent: [], container: ["search"]))
precondition(ChatApp.dsh.matches(editor: ["Ab_input"], parent: ["Ab_grow"], container: ["Ab_card"]))
precondition(!ChatApp.dsh.matches(editor: ["Ab_searchInput"], parent: ["Ab_grow"], container: ["Ab_card"]))
precondition(!ChatApp.dsh.matches(editor: ["Ab_input"], parent: ["Cd_grow"], container: ["Cd_card"]))
print("PASS: chat app scope, three editors, search and question exclusions")

let suite = "app.airemote.g9n9n.test." + UUID().uuidString
let fresh = UserDefaults(suiteName: suite)!
defer { fresh.removePersistentDomain(forName: suite) }
FirstRun.configure(fresh, weType: true)
precondition(fresh.bool(forKey: "resume") && fresh.bool(forKey: "otherApps"))
precondition(fresh.bool(forKey: "rememberUniversal") && fresh.bool(forKey: "composerGestures"))
precondition(Mode.restored(fresh.string(forKey:"mode")) == .direct)
fresh.set(false, forKey: "resume")
FirstRun.configure(fresh, weType: false)
precondition(!fresh.bool(forKey: "resume") && Mode.restored(fresh.string(forKey:"mode")) == .direct)
fresh.removePersistentDomain(forName:suite)
FirstRun.configure(fresh, weType: false)
precondition(Mode.restored(fresh.string(forKey:"mode")) == .local)
fresh.removePersistentDomain(forName:suite)
fresh.set(false, forKey:"resume")
fresh.set("本机普通话", forKey:"mode")
FirstRun.configure(fresh, weType: true)
precondition(!fresh.bool(forKey:"resume") && !fresh.bool(forKey:"otherApps") && !fresh.bool(forKey:"rememberUniversal"))
precondition(Mode.restored(fresh.string(forKey:"mode")) == .local)
print("PASS: fresh install with and without WeType, explicit pause and legacy defaults")
var rules = AppRules()
for id in ["com.bot.pc.doubao","com.alibaba.tongyi","com.google.GeminiMacOS","com.anthropic.claudefordesktop","com.moonshot.kimichat"] {
  precondition(rules.target(id, onlyCodex: false) != nil && rules.target(id, onlyCodex: true) == nil)
}
for id in ["com.apple.Terminal","com.googlecode.iterm2","com.google.Chrome","com.apple.Safari","com.anthropic.claude-code-url-handler"] {
  precondition(!AppRules.canAdd(id) && rules.target(id, onlyCodex:false) == nil)
}
precondition(ChatApp.doubao.matches(editor:["ProseMirror"],parent:[],container:["guidance-input-editor-viewport"]))
precondition(!ChatApp.doubao.matches(editor:["ProseMirror"],parent:[],container:[]))
precondition(rules.mapped(.send) == .send && rules.mapped(.line) == .line && rules.mapped(.focus) == .focus)
rules.tap = .off
rules.double = .down
rules.hold = .up
rules.added["example.test.chat"] = "Test"
rules.disabled.insert(ChatApp.qwen.rawValue)
let restoredRules = try JSONDecoder().decode(AppRules.self,from: JSONEncoder().encode(rules))
precondition(restoredRules.target("example.test.chat",onlyCodex:false) == .custom)
precondition(restoredRules.target(ChatApp.qwen.rawValue,onlyCodex:false) == nil)
precondition(restoredRules.mapped(.send) == nil && restoredRules.mapped(.line) == .down && restoredRules.mapped(.focus) == .up)
print("PASS: native client scope, excluded shell/browser, disabled app, custom gestures and rule persistence")
render(3)
render(4)

// Exercise the CLI pipe locally. The test never invokes a real model.
let cliDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try FileManager.default.createDirectory(at: cliDir, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: cliDir) }
let helper = cliDir.appendingPathComponent("offline-echo")
try "#!/bin/sh\n[ \"$1\" = --print ] || exit 1\nexec /bin/cat\n".write(to: helper, atomically:true, encoding:.utf8)
try FileManager.default.setAttributes([.posixPermissions:0o700],ofItemAtPath: helper.path)
let offline = ClaudePrompt(executable: helper)
offline.input = "  \n"
offline.submit()
precondition(!offline.busy)
let sample = "一行\n第二行 \" $HOME ; `whoami`"
offline.input = sample
offline.submit()
for _ in 0..<60 where offline.busy { wait(0.05) }
precondition(offline.reply == sample && offline.input.isEmpty && !offline.busy)
print("PASS: Claude prompt delivered literally through stdin with a local echo fixture")

var recovery = ButtonRecovery()
precondition(recovery.begin(running: false, busy: false) == nil)
precondition(recovery.begin(running: true, busy: true) == nil)
let firstRepair = recovery.begin(running: true, busy: false)!
precondition(recovery.active && recovery.begin(running: true, busy: false) == nil)
recovery.cancel()
precondition(!recovery.complete(firstRepair))
let secondRepair = recovery.begin(running: true, busy: false)!
precondition(!recovery.complete(firstRepair) && recovery.active)
precondition(recovery.complete(secondRepair) && !recovery.active)
precondition(!recovery.complete(secondRepair))
print("PASS: remote recovery rejects busy calls, cancelled and duplicate timers")

var reconnect = SystemReconnect()
precondition(!reconnect.shouldWait(connected: 0, at: 1))
reconnect.disconnected(at: 2)
precondition(reconnect.shouldWait(connected: 0, at: 4))
precondition(!reconnect.shouldWait(connected: 1, at: 4))
precondition(!reconnect.shouldWait(connected: 0, at: 7))
print("PASS: prefer system reconnect, immediate existing link, timed fallback")
