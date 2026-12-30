import AVFoundation
import Speech

final class LocalSpeech {
  private let service = SFSpeechRecognizer(locale: Locale(identifier: "zh-CN"))
  private var task: SFSpeechRecognitionTask?
  private var request: SFSpeechAudioBufferRecognitionRequest?
  private var format: AVAudioFormat?
  private var take = 0
  private var waiting = false
  private var text = ""
  var result: (String?, String) -> Void = { _, _ in }
  var supported: Bool { service?.supportsOnDeviceRecognition == true }
  func cancel() {
    take += 1
    task?.cancel()
    task = nil
    request = nil
    text = ""
    waiting = false
  }
  func start(rate: Int) -> Bool {
    cancel()
    guard SFSpeechRecognizer.authorizationStatus() == .authorized else {
      result(nil, "请先允许语音识别")
      return false
    }
    guard let service, service.supportsOnDeviceRecognition else {
      result(nil, "本机中文识别不可用，请下载普通话听写或改用微信输入法")
      return false
    }
    let r = SFSpeechAudioBufferRecognitionRequest()
    r.requiresOnDeviceRecognition = true
    r.shouldReportPartialResults = true
    r.taskHint = .dictation
    r.contextualStrings = ["Codex", "ChatGPT", "Claude", "GitHub"]
    format = AVAudioFormat(standardFormatWithSampleRate: Double(rate), channels: 1)
    request = r
    let current = take
    task = service.recognitionTask(with: r) { [weak self] value, err in
      DispatchQueue.main.async {
        guard let self, current == self.take else { return }
        if let value { self.text = value.bestTranscription.formattedString }
        if value?.isFinal == true || err != nil {
          self.task = nil
          if self.waiting { self.done() }
        }
      }
    }
    return true
  }
  func append(_ pcm: [Int16]) {
    guard let format, !pcm.isEmpty,
      let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(pcm.count))
    else { return }
    buffer.frameLength = buffer.frameCapacity
    for i in pcm.indices { buffer.floatChannelData![0][i] = Float(pcm[i]) / 32768 }
    request?.append(buffer)
  }
  func stop() {
    guard let request else { return }
    waiting = true
    request.endAudio()
    guard task != nil else {
      done()
      return
    }
    let current = take
    DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
      if self?.take == current { self?.done() }
    }
  }
  private func done() {
    let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
    cancel()
    result(words.isEmpty ? nil : words, words.isEmpty ? "没识别出文字，请靠近遥控器再试" : "已识别")
  }
}
