import Foundation
@main
enum TestDirectionCheck {
  static func main() {
    var raw = DirectionCheck()
    for key in [Key.up, .down, .left, .right] {
      raw.accept(.press(key))
      raw.accept(.press(key))
      raw.accept(.release)
    }
    guard raw.passed else { print("FAIL: four complete directions were not recognized"); exit(1) }
    var invalid = DirectionCheck()
    for key in [Key.up, .up, .up, .up] {
      invalid.accept(.press(key))
      invalid.accept(.release)
    }
    precondition(!invalid.passed)
    var broken = DirectionCheck()
    broken.accept(.press(.up))
    broken.accept(nil)
    broken.accept(.release)
    broken.accept(.press(.down))
    broken.accept(.press(.left))
    broken.accept(.release)
    broken.accept(.press(.right))
    precondition(broken.keys.isEmpty)
    print("PASS: direction sequence, repeats, ambiguous and incomplete input")
  }
}
