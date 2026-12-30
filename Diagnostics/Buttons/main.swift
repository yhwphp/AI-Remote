import Foundation
import IOKit.hid

// A non-exclusive, read-only check. Never dispatch actions or read other keyboards.
let manager = IOHIDManagerCreate(kCFAllocatorDefault, 0)
IOHIDManagerSetDeviceMatching(manager,
  [kIOHIDVendorIDKey: 0x18d1, kIOHIDProductIDKey: 0x9450] as CFDictionary)
func deviceCount() -> Int {
  IOHIDManagerCopyDevices(manager).map { CFSetGetCount($0) } ?? 0
}
guard deviceCount() == 1 else {
  print("G9N9N HID 设备数为 \(deviceCount())，需要恰好一台才能检查独立按键。")
  exit(2)
}
var raw = DirectionCheck(), elements = DirectionCheck()
var reports = 0
func update(_ test: inout DirectionCheck, _ report: ButtonReport?, _ channel: String) {
  guard deviceCount() == 1 else { exit(2) }
  test.accept(report)
  if case .press(let key) = report {
    print("\(channel)  \(key.rawValue)")
    fflush(stdout)
  }
}
IOHIDManagerRegisterInputReportCallback(manager, { _, status, _, type, id, data, length in
  guard status == kIOReturnSuccess, type == kIOHIDReportTypeInput else {return}
  reports += 1
  // Require numbered, ID-prefixed frames. A missing prefix can shift the key by one byte.
  guard (2...4).contains(length), data[0] == id else {
    update(&raw, nil, "HID 报告")
    return
  }
  let bytes = Array(UnsafeBufferPointer(start: data.advanced(by: 1), count: length - 1))
  update(&raw, ButtonReport.decode(id: Int(id), bytes: bytes), "HID 报告")
}, nil)
IOHIDManagerRegisterInputValueCallback(manager, { _, status, _, value in
  guard status == kIOReturnSuccess, IOHIDValueGetLength(value) <= 8 else {return}
  let el = IOHIDValueGetElement(value)
  guard IOHIDElementGetUsagePage(el) == 12, let key = Key.table[IOHIDElementGetUsage(el)] else {return}
  update(&elements, IOHIDValueGetIntegerValue(value) == 0 ? .release : .press(key), "HID 元素")
}, nil)
IOHIDManagerRegisterDeviceRemovalCallback(manager, { _, _, _, _ in exit(2) }, nil)
IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
guard IOHIDManagerOpen(manager, 0) == kIOReturnSuccess else {
  print("无法以共享方式打开按键设备，请检查输入监控及其他程序的独占连接。")
  exit(3)
}
print("请在 20 秒内依次按上、下、左、右，每次按完松开。")
fflush(stdout)
RunLoop.main.run(until: Date(timeIntervalSinceNow: 20))
IOHIDManagerClose(manager, 0)
print("收到 \(reports) 条 HID 报告。报告通过 \(raw.passed)，元素通过 \(elements.passed)。")
exit(raw.passed || elements.passed ? 0 : 1)
