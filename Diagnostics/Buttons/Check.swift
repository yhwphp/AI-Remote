// Each independent input source must prove that it delivered all four directions.
struct DirectionCheck {
  private var down: Key?
  private var ambiguous = false
  private(set) var keys: [Key] = []
  var passed: Bool { keys == [.up, .down, .left, .right] }

  mutating func accept(_ report: ButtonReport?) {
    switch report {
    case .press(let k):
      if let down, down != k { ambiguous = true }
      down = k
    case .release:
      if let down, !ambiguous {
        keys.append(down)
        if keys.count > 4 { keys.removeFirst() }
      }
      down = nil
      ambiguous = false
    case nil:
      down = nil
      ambiguous = true
    }
  }
}
