// ATVV packet handling adapted from TVRemoteMapper and ATVVoice, see Notices/TVRemoteMapper.txt.
import CoreBluetooth
import Foundation

private func atvv(_ n: Int) -> CBUUID { CBUUID(string: "AB5E000\(n)-5A21-4F05-BC7D-AF01F617B664") }
private let service = atvv(1)
private let txID = atvv(2)
private let rxID = atvv(3)
private let ctlID = atvv(4)

struct ADPCM {
  static let steps: [Int] = [
    7, 8, 9, 10, 11, 12, 13, 14, 16, 17, 19, 21, 23, 25, 28, 31, 34, 37, 41, 45, 50, 55, 60, 66,
    73, 80, 88, 97, 107, 118, 130, 143, 157, 173, 190, 209, 230, 253, 279, 307, 337, 371, 408, 449,
    494, 544, 598, 658, 724, 796, 876, 963, 1060, 1166, 1282, 1411, 1552, 1707, 1878, 2066, 2272,
    2499, 2749, 3024, 3327, 3660, 4026, 4428, 4871, 5358, 5894, 6484, 7132, 7845, 8630, 9493,
    10442, 11487, 12635, 13899, 15289, 16818, 18500, 20350, 22385, 24623, 27086, 29794, 32767,
  ]
  var predictor = 0, index = 0
  mutating func decode(_ data: Data) -> [Int16] {
    data.flatMap { [$0 >> 4, $0 & 15] }.map { n in
      let step = Self.steps[index]
      var diff = step >> 3
      if n & 1 != 0 { diff += step >> 2 }
      if n & 2 != 0 { diff += step >> 1 }
      if n & 4 != 0 { diff += step }
      predictor = min(32767, max(-32768, predictor + (n & 8 != 0 ? -diff : diff)))
      index = min(88, max(0, index + [-1, -1, -1, -1, 2, 4, 6, 8][Int(n & 7)]))
      return Int16(predictor)
    }
  }
}

func supportedName(_ name: String?) -> Bool {
  let n = (name ?? "").lowercased()
  return (n.contains("chromecast") && n.contains("remote")) || n == "g9n9n"
    || n == "google tv remote" || n == "google tv voice remote"
}
struct VoicePacket {
  var decoder = ADPCM()
  var modern = true
  var codec: UInt8 = 2
  var stream: UInt8 = 0
  var rate: Int { codec == 2 ? 16000 : 8000 }
  mutating func sync(_ d: [UInt8], offset: Int) {
    guard offset >= 0 && d.count >= offset + 3 else { return }
    decoder.predictor = Int(Int16(bitPattern: UInt16(d[offset]) << 8 | UInt16(d[offset + 1])))
    decoder.index = min(88, Int(d[offset + 2]))
  }
  mutating func samples(_ d: Data) -> [Int16] {
    if modern { return decoder.decode(d) }
    guard d.count > 6 else { return [] }
    sync(Array(d.prefix(6)), offset: 3)
    return [Int16(decoder.predictor)] + decoder.decode(d.dropFirst(6))
  }
}

// Prefer a single connected remote. If none is connected, only retry the
// CoreBluetooth identifier learned from a successful ATVV handshake.
enum RemoteChoice: Equatable {
  case connected, remembered(UUID), wait, ambiguous
  static func select(connected: Int, saved: String?) -> RemoteChoice {
    if connected > 1 { return .ambiguous }
    if connected == 1 { return .connected }
    guard let saved, let id = UUID(uuidString: saved) else { return .wait }
    return .remembered(id)
  }
}

struct ButtonRecovery {
  private(set) var token: UUID?
  var active: Bool { token != nil }
  mutating func begin(running: Bool, busy: Bool) -> UUID? {
    guard running, !busy, !active else { return nil }
    token = UUID()
    return token
  }
  mutating func cancel() { token = nil }
  mutating func complete(_ expected: UUID) -> Bool {
    guard token == expected else { return false }
    cancel()
    return true
  }
}

// Give macOS a brief opportunity to restore its own connection before
// falling back to a cached voice peripheral. Never delay an existing link.
struct SystemReconnect {
  private var deadline: TimeInterval = 0
  mutating func disconnected(at now: TimeInterval) { deadline = now + 5 }
  func shouldWait(connected: Int, at now: TimeInterval) -> Bool {
    connected == 0 && now < deadline
  }
}

final class GoogleLink: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
  var status: (String, Bool) -> Void = { _, _ in }
  var begin: (Int) -> Void = { _ in }
  var feed: ([Int16]) -> Void = { _ in }
  var end: (Bool) -> Void = { _ in }
  var battery: (Int?) -> Void = { _ in }
  private var manager: CBCentralManager?
  private var target: CBPeripheral?
  private let savedKey = "lastVerifiedRemote"
  private var reconnect = SystemReconnect()
  private var connecting = false
  var connectedID: UUID? { ready ? target?.identifier : nil }
  private var tx: CBCharacteristic?
  private let power = CBUUID(string: "180F"), level = CBUUID(string: "2A19")
  private var notify = Set<CBUUID>()
  private var format = VoicePacket()
  private var timer: Timer?
  private var since = Date(), last = Date(), started = Date()
  private var ready = false, talking = false, retries = 0
  func start() {
    guard manager == nil else {
      search()
      return
    }
    manager = CBCentralManager(
      delegate: self, queue: .main, options: [CBCentralManagerOptionShowPowerAlertKey: false])
    timer = .scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.tick() }
  }
  private func tick() {
    if talking && (Date().timeIntervalSince(last) > 4 || Date().timeIntervalSince(started) > 65) {
      finish(cancel: true, close: true)
      status("收音超时，请重新按语音键", ready)
    }
    if target == nil {
      search()
    } else if connecting {
      // A sleeping remote may not advertise until the next button press.
      // Keep the pending connect alive, but allow a newly paired device to replace it.
      if let c = manager, c.state == .poweredOn, Date().timeIntervalSince(since) > 7 {
        since = Date()
        let list = connectedRemotes(c)
        if list.count == 1 && list.first?.identifier != target?.identifier {
          reset()
          search()
        } else if list.isEmpty {
          status("等待重连，按键唤醒遥控器", false)
        }
      }
    } else if !ready && Date().timeIntervalSince(since) > 7 {
      if retries < 2 && notify.count >= 2 {
        negotiate()
      } else {
        reset()
        status("语音未响应，请唤醒遥控器", false)
      }
    }
  }
  func stop() {
    timer?.invalidate()
    timer = nil
    reconnect = SystemReconnect()
    reset()
    manager?.delegate = nil
    manager = nil
  }
  private func reset() {
    finish(cancel: true, close: true)
    connecting = false
    let old = target
    target = nil
    old?.delegate = nil
    if let old, manager?.state == .poweredOn { manager?.cancelPeripheralConnection(old) }
    tx = nil
    notify.removeAll()
    ready = false
    retries = 0
    format = VoicePacket()
    battery(nil)
  }
  func centralManagerDidUpdateState(_ c: CBCentralManager) {
    guard c === manager else { return }
    if c.state == .poweredOn {
      search()
    } else {
      reset()
      status(c.state == .unauthorized ? "请允许蓝牙权限" : "等待 Mac 蓝牙开启", false)
    }
  }
  private func connectedRemotes(_ c: CBCentralManager) -> [CBPeripheral] {
    c.retrieveConnectedPeripherals(withServices: [
      service, CBUUID(string: "1812"), power,
    ]).filter { supportedName($0.name) }
  }
  private func search() {
    guard let c = manager, c.state == .poweredOn, target == nil else { return }
    let list = connectedRemotes(c)
    let p: CBPeripheral
    if reconnect.shouldWait(connected: list.count, at: ProcessInfo.processInfo.systemUptime) {
      status("等待系统重连遥控器", false)
      return
    }
    switch RemoteChoice.select(connected: list.count, saved: UserDefaults.standard.string(forKey: savedKey)) {
    case .connected: p = list[0]
    case .remembered(let id):
      guard let cached = c.retrievePeripherals(withIdentifiers: [id]).first,
        cached.identifier == id, cached.name == nil || supportedName(cached.name) else {
        status("请在蓝牙中连接 G9N9N", false)
        return
      }
      p = cached
    case .wait:
      status("等待已配对的 G9N9N", false)
      return
    case .ambiguous:
      status("检测到多只 Google 遥控器，暂不连接", false)
      return
    }
    since = Date()
    target = p
    connecting = true
    p.delegate = self
    status(list.isEmpty ? "正在重连，按键唤醒遥控器" : "正在连接语音通道…", false)
    c.connect(p)
  }
  func centralManager(_ c: CBCentralManager, didConnect p: CBPeripheral) {
    guard c === manager, p === target else { return }
    connecting = false
    since = Date()
    p.discoverServices([service, power])
  }
  func centralManager(_ c: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?)
  {
    if c === manager, p === target {
      reconnect.disconnected(at: ProcessInfo.processInfo.systemUptime)
      reset()
      status("已断开，等待唤醒", false)
    }
  }
  func centralManager(_ c: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) {
    if c === manager, p === target {
      reset()
      status("连接未完成，稍后重试", false)
    }
  }
  func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
    guard p === target else { return }
    for s in p.services ?? [] {
      if s.uuid == service { p.discoverCharacteristics([txID, rxID, ctlID], for: s) }
      if s.uuid == power { p.discoverCharacteristics([level], for: s) }
    }
  }
  func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: Error?) {
    guard p === target else { return }
    for ch in s.characteristics ?? [] {
      if ch.uuid == txID { tx = ch }
      if ch.uuid == ctlID || ch.uuid == rxID { p.setNotifyValue(true, for: ch) }
      if ch.uuid == level {
        if ch.properties.contains(.read) { p.readValue(for: ch) }
        if ch.properties.contains(.notify) { p.setNotifyValue(true, for: ch) }
      }
    }
  }
  func peripheral(
    _ p: CBPeripheral, didUpdateNotificationStateFor ch: CBCharacteristic, error: Error?
  ) {
    guard p === target, ch.uuid == rxID || ch.uuid == ctlID, ch.isNotifying else { return }
    notify.insert(ch.uuid)
    if notify.count == 2 && !ready { negotiate() }
  }
  private func negotiate() {
    retries += 1
    since = Date()
    send([0x0a, 1, 0, 0, 3, 3])
  }
  private func send(_ bytes: [UInt8]) {
    guard let target, target.state == .connected, let tx else { return }
    target.writeValue(
      Data(bytes), for: tx, type: tx.properties.contains(.write) ? .withResponse : .withoutResponse)
  }
  private func finish(cancel: Bool, close: Bool) {
    guard talking else { return }
    talking = false
    if close { send(format.modern ? [13, format.stream] : [13]) }
    end(cancel)
    format.decoder = ADPCM()
  }
  func peripheral(_ p: CBPeripheral, didUpdateValueFor ch: CBCharacteristic, error: Error?) {
    guard p === target, error == nil, let d = ch.value, let first = d.first else { return }
    if ch.uuid == level {
      if first <= 100 { battery(Int(first)) }
      return
    }
    if ch.uuid == rxID {
      if talking {
        last = Date()
        feed(format.samples(d))
      }
      return
    }
    guard ch.uuid == ctlID else { return }
    let bytes = Array(d)
    switch first {
    case 11 where bytes.count >= 7:
      if supportedName(p.name), notify.count == 2, tx != nil,
        UserDefaults.standard.string(forKey: savedKey) != p.identifier.uuidString {
        UserDefaults.standard.set(p.identifier.uuidString, forKey: savedKey)
      }
      format.modern = bytes[1] >= 1
      format.codec = bytes[format.modern ? 3 : 4] & 2 == 2 ? 2 : 1
      ready = true
      status("语音已连接", true)
    case 8:
      if talking {
        finish(cancel: false, close: true)
      } else {
        send(format.modern ? [12, 0] : [12, 0, format.codec])
      }
    case 4:
      guard !talking else { return }
      if bytes.count >= 4 {
        if bytes[2] == 1 || bytes[2] == 2 { format.codec = bytes[2] }
        format.stream = bytes[3]
      }
      ready = true
      status("语音已连接", true)
      talking = true
      started = Date()
      last = started
      begin(format.rate)
    case 10 where bytes.count >= 7: format.sync(bytes, offset: 4)
    case 0: finish(cancel: false, close: bytes.count < 2 || bytes[1] != 2)
    default: break
    }
  }
}
