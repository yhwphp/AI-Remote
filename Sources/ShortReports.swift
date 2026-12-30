import Foundation

// These are GATT payloads. The report ID is supplied separately by BTLEServer.
enum ButtonReport: Equatable {
  case press(Key), release

  static func decode(id: Int, bytes: [UInt8]) -> ButtonReport? {
    let usage: UInt32
    switch (id, bytes.count) {
    case (1, 1), (1, 2):
      let slots = bytes.filter { $0 != 0 }
      guard slots.count <= 1 else { return nil }
      guard let index = slots.first else { return .release }
      let usages: [UInt32] = [
        0, 0x19e, 0, 0x42, 0x43, 0x44, 0x45, 0x41, 0xe2, 0, 0x223, 0x224,
        0xe9, 0xea, 0x77, 0x78, 0, 0x89,
      ]
      guard Int(index) < usages.count, usages[Int(index)] != 0 else { return nil }
      usage = usages[Int(index)]
    case (2, 2), (2, 3):
      guard bytes.count == 2 || bytes[2] == 0 else { return nil }
      usage = UInt32(bytes[0]) | (UInt32(bytes[1]) << 8)
    default: return nil
    }
    if usage == 0 { return .release }
    return Key.table[usage].map { .press($0) }
  }
}

struct ShortReportFilter {
  let target: UUID
  let universal: Bool
  private var dispatchTime: TimeInterval?
  private var pending: (key: Key, id: Int, time: TimeInterval)?
  enum Event: Equatable { case tap(Key), redacted, unverified, edge(TimeInterval) }

  init(target: UUID, universal: Bool = false) {
    self.target = target
    self.universal = universal
  }

  // A different device, missing identity or a stale dispatch must never authorize a key.
  mutating func parse(_ message: String, at time: TimeInterval) -> Event? {
    if message.hasPrefix("Dispatching GATT") {
      dispatchTime = nil
      guard message.hasPrefix("Dispatching GATT notification for device \"")
        || message.hasPrefix("Dispatching GATT indication for device \"") else { return nil }
      let fields = message.split(separator: "\"", omittingEmptySubsequences: false)
      if fields.count >= 3, UUID(uuidString: String(fields[1])) == target { dispatchTime = time }
      return nil
    }
    let prefix = "Updated input report for ID #"
    guard message.hasPrefix(prefix) else { return nil }
    defer { dispatchTime = nil }
    guard let t = dispatchTime, time >= t, time - t <= (universal ? 0.02 : 0.2) else {
      pending = nil
      return .unverified
    }
    let parts = message.dropFirst(prefix.count).split(separator: ":", maxSplits: 1)
    guard parts.count == 2, let id = Int(parts[0]), id == 1 || id == 2 else {
      pending = nil
      return nil
    }
    if universal {
      // No other device, report type, or log payload can stand in for a button.
      guard id == 1, parts[1].trimmingCharacters(in: .whitespaces) == "<private>" else {
        return .unverified
      }
      return .edge(time)
    }
    guard let bytes = Self.payload(String(parts[1])),
      let report = ButtonReport.decode(id: id, bytes: bytes)
    else {
      pending = nil
      return message.contains("<private>") ? .redacted : nil
    }
    switch report {
    case .press(let key):
      if pending?.key != key || pending?.id != id { pending = (key, id, time) }
    case .release:
      defer { pending = nil }
      guard let p = pending, p.id == id, time >= p.time, time - p.time < 1.5 else { return nil }
      return .tap(p.key)
    }
    return nil
  }

  private static func payload(_ text: String) -> [UInt8]? {
    let s = text.trimmingCharacters(in: .whitespaces)
    let raw: Substring
    if s.hasPrefix("<"), let end = s.firstIndex(of: ">") {
      raw = s[s.index(after: s.startIndex)..<end]
    } else if s.hasPrefix("{"), let start = s.range(of: #"\bbytes\s*=\s*0[xX]"#, options: .regularExpression),
      let end = s[start.upperBound...].firstIndex(where: { $0 == "}" || $0 == "," }) {
      raw = s[start.upperBound..<end]
    } else { return nil }
    let hex = raw.filter { !$0.isWhitespace }
    guard [2, 4, 6].contains(hex.count), hex.allSatisfy({ $0.isHexDigit }) else { return nil }
    var bytes = [UInt8]()
    var rest = hex[...]
    while !rest.isEmpty {
      guard let value = UInt8(rest.prefix(2), radix: 16) else { return nil }
      bytes.append(value)
      rest = rest.dropFirst(2)
    }
    return bytes
  }
}

enum ReportClock {
  static let secondsPerTick: Double = {
    var info = mach_timebase_info_data_t()
    mach_timebase_info(&info)
    return Double(info.numer) / Double(info.denom) / 1e9
  }()
  // log stream's machTimestamp includes sleep. All freshness and gesture
  // deadlines must use this same continuous clock, including after wake.
  static var now: UInt64 { mach_continuous_time() }
  static func seconds(_ ticks: UInt64) -> TimeInterval { Double(ticks) * secondsPerTick }
  static func isFresh(_ timestamp: UInt64, at current: UInt64 = now) -> Bool {
    current >= timestamp && seconds(current - timestamp) < 0.75
  }
}

// bluetoothd and BTLEServer can reach log stream out of timestamp order.
// Hold a bounded batch briefly, then apply the original device and age checks.
final class OrderedReports {
  typealias Item = (time: UInt64, message: String)
  private var items: [Item] = []
  private var parser: ShortReportFilter
  private var watermark: UInt64 = 0
  private var scheduled = false
  private let queue = DispatchQueue(label: "app.airemote.buttonOrder", qos: .userInitiated)
  var emit: (ShortReportFilter.Event, UInt64) -> Void = { _, _ in }
  init(target: UUID, universal: Bool) {
    parser = ShortReportFilter(target: target, universal: universal)
  }

  func receive(_ item: Item) {
    queue.async {
      self.append(item)
      self.schedule()
    }
  }

  private func schedule() {
    guard !scheduled, !items.isEmpty else { return }
    scheduled = true
    let cutoff = ReportClock.now
    queue.asyncAfter(deadline: .now() + 0.015) {
      self.drain(through: cutoff)
      self.scheduled = false
      self.schedule()
    }
  }

  func append(_ item: Item) {
    if item.time < watermark || items.count >= 128 {
      items.removeAll(keepingCapacity: true)
      parser = ShortReportFilter(target: parser.target, universal: parser.universal)
      emit(.unverified, item.time)
      return
    }
    items.append(item)
  }

  func drain(through cutoff: UInt64) {
    items.sort { $0.time < $1.time }
    let ready = items.prefix { $0.time <= cutoff }
    items.removeFirst(ready.count)
    for item in ready {
      watermark = item.time
      if let value = parser.parse(item.message, at: ReportClock.seconds(item.time)) {
        emit(value, item.time)
      }
    }
  }
}

// User-selected compatibility modes. Do not save log lines or change logging settings.
final class ShortReportReader {
  private var child: Process?
  private(set) var target: UUID?
  var event: (ShortReportFilter.Event) -> Void = { _ in }
  var failed: () -> Void = {}
  var noReports: () -> Void = {}
  private var received = false
  private struct Entry: Decodable { let eventMessage: String, machTimestamp: UInt64 }

  func start(_ id: UUID, universal: Bool) {
    guard target != id else { return }
    stop()
    let task = Process(), pipe = Pipe()
    task.executableURL = URL(fileURLWithPath: "/usr/bin/log")
    let filter = """
      subsystem == "com.apple.bluetooth" AND
      ((process == "bluetoothd" AND eventMessage CONTAINS "Dispatching GATT") OR
       ((process == "BTLEServer" OR category == "BTLEServer") AND
        eventMessage CONTAINS "Updated input report for ID #"))
      """
    task.arguments = ["stream", "--style", "ndjson", "--level", "debug", "--predicate", filter]
    task.standardOutput = pipe
    task.standardError = FileHandle.nullDevice
    task.terminationHandler = { [weak self] process in
      DispatchQueue.main.async {
        guard let self, self.child === process else { return }
        self.child = nil
        self.target = nil
        self.failed()
      }
    }
    child = task
    target = id
    received = false
    do { try task.run() } catch {
      child = nil
      target = nil
      failed()
      return
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 12) { [weak self, weak task] in
      guard let self, let task, self.child === task, !self.received else { return }
      self.noReports()
    }
    DispatchQueue.global(qos: .userInitiated).async { [weak self, weak task] in
      let ordered = OrderedReports(target: id, universal: universal)
      ordered.emit = { [weak self, weak task] value, timestamp in
        DispatchQueue.main.async { [weak self, weak task] in
          guard let self, let task, self.child === task, ReportClock.isFresh(timestamp) else { return }
          self.received = true
          self.event(value)
        }
      }
      var buffer = Data()
      let decoder = JSONDecoder()
      while let task, task.isRunning {
        let data = pipe.fileHandleForReading.availableData
        if data.isEmpty { break }
        buffer.append(data)
        while let newline = buffer.firstIndex(of: 10) {
          let line = buffer[..<newline]
          buffer.removeSubrange(...newline)
          guard let item = try? decoder.decode(Entry.self, from: line),
            ReportClock.isFresh(item.machTimestamp) else { continue }
          ordered.receive((item.machTimestamp, item.eventMessage))
        }
        if buffer.count > 65536 { buffer.removeAll() }
      }
    }
  }
  func stop() {
    let process = child
    child = nil
    target = nil
    if let process, process.isRunning { process.terminate() }
  }
  deinit { stop() }
}
