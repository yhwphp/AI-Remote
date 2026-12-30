import Carbon
import CoreAudio
import Foundation

func translate<Q>(_ sel: AudioObjectPropertySelector, _ qualifier: Q) -> AudioObjectID {
  var a = AudioObjectPropertyAddress(
    mSelector: sel, mScope: kAudioObjectPropertyScopeGlobal,
    mElement: kAudioObjectPropertyElementMain)
  var q = qualifier
  var id = AudioObjectID(kAudioObjectUnknown)
  var size = UInt32(MemoryLayout<AudioObjectID>.size)
  let st = withUnsafeMutablePointer(to: &q) {
    AudioObjectGetPropertyData(
      AudioObjectID(kAudioObjectSystemObject), &a, UInt32(MemoryLayout<Q>.size), $0, &size, &id)
  }
  return st == noErr ? id : AudioObjectID(kAudioObjectUnknown)
}

// The HAL unit is opened only for a take, and has no input from the Mac.
final class DirectMic {
  static let uid = "BlackHole2ch_UID"
  private var route: OpaquePointer?
  private var timer: Timer?
  private var drainLimit: TimeInterval?
  var onFailure: () -> Void = {}
  var onDrained: () -> Void = {}

  static func property<T>(_ device: AudioObjectID, _ selector: UInt32, initial: T) -> T? {
    var a = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain)
    var value = initial, n = UInt32(MemoryLayout<T>.size)
    let status = withUnsafeMutablePointer(to: &value) {
      AudioObjectGetPropertyData(device, &a, 0, nil, &n, $0)
    }
    return status == noErr ? value : nil
  }

  enum State: Equatable {
    case missing, systemDefault, unsupported, ready(AudioDeviceID, Int)
    var available: Bool { if case .ready = self { return true }; return false }
    var hint: String {
      switch self {
      case .missing: return "未检测到 BlackHole 2ch。安装后请按安装器提示重启 Mac。"
      case .systemDefault: return "请将系统声音的输入和输出设为耳机或电脑，BlackHole 只供微信使用。"
      case .unsupported: return "请在「音频 MIDI 设置」中检查 BlackHole 2ch，可选 48 kHz。"
      case .ready(_, let rate): return "BlackHole 2ch 已就绪 · \(rate) Hz"
      }
    }
  }
  static func status() -> State {
    let id = translate(kAudioHardwarePropertyTranslateUIDToDevice, uid as CFString)
    guard id != 0, property(id, kAudioDevicePropertyDeviceIsAlive, initial: UInt32(0)) == 1
    else { return .missing }
    for selector in [kAudioHardwarePropertyDefaultInputDevice,
      kAudioHardwarePropertyDefaultOutputDevice, kAudioHardwarePropertyDefaultSystemOutputDevice] {
      guard let device = property(AudioObjectID(kAudioObjectSystemObject), selector, initial: UInt32(0)),
        device != id else { return .systemDefault }
    }
    guard let rate = property(id, kAudioDevicePropertyNominalSampleRate, initial: 0.0),
      (16000...96000).contains(rate), rate.rounded() == rate else { return .unsupported }
    return .ready(id, Int(rate))
  }
  static var weTypeSelected: Bool {
    guard let src = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
      let key = TISGetInputSourceProperty(src, kTISPropertyBundleID) else { return false }
    return Unmanaged<AnyObject>.fromOpaque(key).takeUnretainedValue() as? String
      == "com.tencent.inputmethod.wetype"
  }

  func start(rate: Int) -> Bool {
    stop()
    guard case .ready(let id, _) = Self.status(), let output = RAOpen(id, Int32(rate))
    else { return false }
    route = output
    // Keep the first syllable while the input method opens its capture session.
    guard append(Array(repeating: 0, count: rate * 32 / 100)) else { stop(); return false }
    let t = Timer(timeInterval: 0.08, repeats: true) { [weak self] _ in self?.check() }
    timer = t
    RunLoop.main.add(t, forMode: .common)
    return true
  }

  func append(_ pcm: [Int16]) -> Bool {
    guard let route, drainLimit == nil else { return false }
    return pcm.withUnsafeBufferPointer { RAAppend(route, $0.baseAddress, UInt32($0.count)) }
  }
  func finish() {
    drainLimit = ProcessInfo.processInfo.systemUptime + 2
  }
  private func check() {
    guard let output = route else { return }
    guard RAValid(output) else { stop(); onFailure(); return }
    if let limit = drainLimit {
      if RAPending(output) == 0 {
        timer?.invalidate()
        timer = nil
        onDrained()
      } else if ProcessInfo.processInfo.systemUptime >= limit {
        stop()
        onFailure()
      }
    }
  }
  func stop() {
    timer?.invalidate()
    timer = nil
    drainLimit = nil
    if let route { RAClose(route) }
    route = nil
  }
  deinit { stop() }
}
