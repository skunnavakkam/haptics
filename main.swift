import Foundation
#if canImport(CoreHaptics)
import CoreHaptics
#endif
#if os(macOS)
import AppKit
#endif

#if os(macOS) || os(iOS) || os(tvOS) || os(watchOS)
import Darwin
#elseif os(Linux)
import Glibc
#endif

// MARK: - ANSI + Terminal Utilities

enum ANSI {
  static let reset = "\u{001B}[0m"
  static let bold = "\u{001B}[1m"
  static let dim = "\u{001B}[2m"
  static let italic = "\u{001B}[3m"
  static let underline = "\u{001B}[4m"

  static func fg(_ r: Int, _ g: Int, _ b: Int) -> String { "\u{001B}[38;2;\(r);\(g);\(b)m" }
  static func bg(_ r: Int, _ g: Int, _ b: Int) -> String { "\u{001B}[48;2;\(r);\(g);\(b)m" }
}

struct Terminal {
  static func size() -> (width: Int, height: Int) {
    var width = 80
    var height = 24
    #if os(macOS) || os(iOS) || os(tvOS) || os(watchOS)
    var ws = winsize()
    if ioctl(STDOUT_FILENO, TIOCGWINSZ, &ws) == 0 {
      width = max(20, Int(ws.ws_col))
      height = max(10, Int(ws.ws_row))
    }
    #elseif os(Linux)
    var ws = winsize()
    if ioctl(1, TIOCGWINSZ, &ws) == 0 {
      width = max(20, Int(ws.ws_col))
      height = max(10, Int(ws.ws_row))
    }
    #endif
    return (width, height)
  }

  static func clearScreen() {
    print("\u{001B}[2J\u{001B}[H")
  }

  static func hideCursor() {
    print("\u{001B}[?25l", terminator: "")
    fflush(stdout)
  }

  static func showCursor() {
    print("\u{001B}[?25h", terminator: "")
    fflush(stdout)
  }

  static func centerText(_ colored: String, plainLength: Int, totalWidth: Int) -> String {
    let padding = max(0, totalWidth - plainLength)
    let left = padding / 2
    let right = padding - left
    return String(repeating: " ", count: left) + colored + String(repeating: " ", count: right)
  }

  static func printBox(title: String?, lines: [String], accent: (Int, Int, Int) = (99, 205, 218), text: (Int, Int, Int) = (230, 230, 230)) {
    let (tw, _) = size()
    let contentMax = max(lines.map { $0.count }.max() ?? 0, (title?.count ?? 0))
    let innerWidth = min(max(40, contentMax), max(20, tw - 8))
    let leftPadCount = max(0, (tw - (innerWidth + 4)) / 2)
    let leftPad = String(repeating: " ", count: leftPadCount)
    let borderColor = ANSI.fg(accent.0, accent.1, accent.2)
    let textColor = ANSI.fg(text.0, text.1, text.2)

    print(leftPad + borderColor + "╔" + String(repeating: "═", count: innerWidth + 2) + "╗" + ANSI.reset)
    if let title = title {
      let titleStyled = ANSI.bold + ANSI.fg(accent.0, accent.1, accent.2) + title + ANSI.reset
      let centered = centerText(titleStyled, plainLength: title.count, totalWidth: innerWidth + 2)
      print(leftPad + borderColor + "║" + ANSI.reset + centered + borderColor + "║" + ANSI.reset)
      print(leftPad + borderColor + "╠" + String(repeating: "═", count: innerWidth + 2) + "╣" + ANSI.reset)
    }
    for line in lines {
      let lineStyled = textColor + line + ANSI.reset
      let centered = centerText(lineStyled, plainLength: line.count, totalWidth: innerWidth + 2)
      print(leftPad + borderColor + "║" + ANSI.reset + centered + borderColor + "║" + ANSI.reset)
    }
    print(leftPad + borderColor + "╚" + String(repeating: "═", count: innerWidth + 2) + "╝" + ANSI.reset)
  }

  static func prompt(_ text: String, accent: (Int, Int, Int) = (99, 205, 218)) {
    let color = ANSI.fg(accent.0, accent.1, accent.2)
    print("  " + color + text + ANSI.reset + " ", terminator: "")
    fflush(stdout)
  }
}

// Frequencies to train and quiz on (Hz)
let trainingFrequencies: [Double] = [2, 3, 5, 7, 11]

protocol HapticOutput {
  func prepare() throws
  func playPulseTrain(frequencyHz: Double, duration: TimeInterval) throws
  func playSuperposition(freqA: Double, freqB: Double, duration: TimeInterval) throws
  func startPulseTrainIndefinite(frequencyHz: Double) throws -> HapticPlayback
  func startSuperpositionIndefinite(freqA: Double, freqB: Double) throws -> HapticPlayback
}

final class HapticPlayback {
  private let stopAction: () -> Void
  init(stopAction: @escaping () -> Void) { self.stopAction = stopAction }
  func stop() { stopAction() }
}

#if canImport(CoreHaptics)
final class CoreHapticsOutput: HapticOutput {
  private var engine: CHHapticEngine?

  func prepare() throws {
    let capabilities = CHHapticEngine.capabilitiesForHardware()
    guard capabilities.supportsHaptics else {
      throw NSError(domain: "haptics", code: 1, userInfo: [NSLocalizedDescriptionKey: "Device does not support haptics"])
    }
    engine = try CHHapticEngine()
    try engine?.start()
  }

  func playPulseTrain(frequencyHz: Double, duration: TimeInterval) throws {
    guard let engine else { return }
    let events = CoreHapticsOutput.makeTransientEvents(frequencyHz: frequencyHz, duration: duration)
    let pattern = try CHHapticPattern(events: events, parameters: [])
    let player = try engine.makePlayer(with: pattern)
    try player.start(atTime: 0)
    Thread.sleep(forTimeInterval: duration + 0.05)
  }

  func playSuperposition(freqA: Double, freqB: Double, duration: TimeInterval) throws {
    guard let engine else { return }
    let eventsA = CoreHapticsOutput.makeTransientEvents(frequencyHz: freqA, duration: duration)
    let eventsB = CoreHapticsOutput.makeTransientEvents(frequencyHz: freqB, duration: duration)
    let events = (eventsA + eventsB).sorted { $0.relativeTime < $1.relativeTime }
    let pattern = try CHHapticPattern(events: events, parameters: [])
    let player = try engine.makePlayer(with: pattern)
    try player.start(atTime: 0)
    Thread.sleep(forTimeInterval: duration + 0.05)
  }

  func startPulseTrainIndefinite(frequencyHz: Double) throws -> HapticPlayback {
    guard let engine else { return HapticPlayback { } }
    let queue = DispatchQueue(label: "ch.pulse.indef", qos: .userInitiated)
    let timer = DispatchSource.makeTimerSource(queue: queue)
    let interval = max(0.01, 1.0 / max(0.1, frequencyHz))
    timer.schedule(deadline: .now(), repeating: interval)
    timer.setEventHandler { [weak engine] in
      guard let engine else { return }
      let intensity = CHHapticEventParameter(parameterID: .hapticIntensity, value: 1.0)
      let sharpness = CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.5)
      if let pattern = try? CHHapticPattern(events: [CHHapticEvent(eventType: .hapticTransient, parameters: [intensity, sharpness], relativeTime: 0)], parameters: []),
         let player = try? engine.makePlayer(with: pattern) {
        try? player.start(atTime: 0)
      }
    }
    timer.resume()
    return HapticPlayback { timer.cancel() }
  }

  func startSuperpositionIndefinite(freqA: Double, freqB: Double) throws -> HapticPlayback {
    guard let engine else { return HapticPlayback { } }
    let queue = DispatchQueue(label: "ch.super.indef", qos: .userInitiated)
    let timerA = DispatchSource.makeTimerSource(queue: queue)
    let timerB = DispatchSource.makeTimerSource(queue: queue)
    let intervalA = max(0.01, 1.0 / max(0.1, freqA))
    let intervalB = max(0.01, 1.0 / max(0.1, freqB))
    let fire: () -> Void = { [weak engine] in
      guard let engine else { return }
      let intensity = CHHapticEventParameter(parameterID: .hapticIntensity, value: 1.0)
      let sharpness = CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.5)
      if let pattern = try? CHHapticPattern(events: [CHHapticEvent(eventType: .hapticTransient, parameters: [intensity, sharpness], relativeTime: 0)], parameters: []),
         let player = try? engine.makePlayer(with: pattern) {
        try? player.start(atTime: 0)
      }
    }
    timerA.schedule(deadline: .now(), repeating: intervalA)
    timerB.schedule(deadline: .now(), repeating: intervalB)
    timerA.setEventHandler(handler: fire)
    timerB.setEventHandler(handler: fire)
    timerA.resume(); timerB.resume()
    return HapticPlayback { timerA.cancel(); timerB.cancel() }
  }

  private static func makeTransientEvents(frequencyHz: Double, duration: TimeInterval) -> [CHHapticEvent] {
    guard frequencyHz > 0, duration > 0 else { return [] }
    let numPulses = max(1, Int((duration * frequencyHz).rounded(.down)))
    var events: [CHHapticEvent] = []
    events.reserveCapacity(numPulses)
    let intensity = CHHapticEventParameter(parameterID: .hapticIntensity, value: 1.0)
    let sharpness = CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.5)
    for i in 0..<numPulses {
      let time = Double(i) / frequencyHz
      events.append(CHHapticEvent(eventType: .hapticTransient, parameters: [intensity, sharpness], relativeTime: time))
    }
    return events
  }
}
#endif

final class ConsoleHapticsOutput: HapticOutput {
  func prepare() throws {}

  func playPulseTrain(frequencyHz: Double, duration: TimeInterval) throws {
    guard frequencyHz > 0, duration > 0 else { return }
    let numPulses = max(1, Int((duration * frequencyHz).rounded(.down)))
    let period = 1.0 / frequencyHz
    print("[console] Pulses @ \(frequencyHz) Hz for \(String(format: "%.1f", duration))s:", terminator: " ")
    fflush(stdout)
    for i in 0..<numPulses {
      _ = i
      print("•", terminator: "")
      fflush(stdout)
      Thread.sleep(forTimeInterval: period)
    }
    print("")
  }

  func playSuperposition(freqA: Double, freqB: Double, duration: TimeInterval) throws {
    guard duration > 0 else { return }
    print("[console] Superposition @ \(freqA) Hz + \(freqB) Hz for \(String(format: "%.1f", duration))s")
    // Emit ticks at combined cadence for a rough feel
    let maxFreq = max(freqA, freqB)
    let tickPeriod = 1.0 / max(1.0, maxFreq * 2)
    let ticks = Int((duration / tickPeriod).rounded(.down))
    for _ in 0..<ticks {
      print("•", terminator: "")
      fflush(stdout)
      Thread.sleep(forTimeInterval: tickPeriod)
    }
    print("")
  }

  func startPulseTrainIndefinite(frequencyHz: Double) throws -> HapticPlayback {
    let queue = DispatchQueue(label: "console.pulse.indef", qos: .userInitiated)
    let timer = DispatchSource.makeTimerSource(queue: queue)
    let interval = max(0.01, 1.0 / max(0.1, frequencyHz))
    timer.schedule(deadline: .now(), repeating: interval)
    timer.setEventHandler {
      print("•", terminator: "")
      fflush(stdout)
    }
    timer.resume()
    return HapticPlayback { timer.cancel(); print("") }
  }

  func startSuperpositionIndefinite(freqA: Double, freqB: Double) throws -> HapticPlayback {
    print("[console] Superposition @ \(freqA) + \(freqB) Hz (press Enter to stop)")
    let queue = DispatchQueue(label: "console.super.indef", qos: .userInitiated)
    let timerA = DispatchSource.makeTimerSource(queue: queue)
    let timerB = DispatchSource.makeTimerSource(queue: queue)
    let intervalA = max(0.01, 1.0 / max(0.1, freqA))
    let intervalB = max(0.01, 1.0 / max(0.1, freqB))
    let handler = {
      print("•", terminator: "")
      fflush(stdout)
    }
    timerA.schedule(deadline: .now(), repeating: intervalA)
    timerB.schedule(deadline: .now(), repeating: intervalB)
    timerA.setEventHandler(handler: handler)
    timerB.setEventHandler(handler: handler)
    timerA.resume(); timerB.resume()
    return HapticPlayback { timerA.cancel(); timerB.cancel(); print("") }
  }
}

func chooseHapticsOutput() -> HapticOutput {
#if os(macOS)
  // Prefer macOS trackpad haptics when available
  return MacTrackpadHapticsOutput()
#else
  #if canImport(CoreHaptics)
  let capabilities = CHHapticEngine.capabilitiesForHardware()
  if capabilities.supportsHaptics {
    return (try? CoreHapticsOutput()) ?? ConsoleHapticsOutput()
  }
  #endif
  return ConsoleHapticsOutput()
#endif
}

func runTraining(output: HapticOutput) {
  print("")
  Terminal.printBox(
    title: "🎯 TRAINING MODE",
    lines: [
      "Learn each frequency — hold to feel the rhythm",
      "Press Enter to start/stop"
    ]
  )
  
  for (index, f) in trainingFrequencies.enumerated() {
    let freqInt = Int(f)
    let title = "Frequency \(index + 1)/\(trainingFrequencies.count): \(freqInt) Hz"
    Terminal.printBox(title: title, lines: [])
    Terminal.prompt("Press Enter to START ▶")
    _ = readLine()
    
    print("")
    
    // Start visual pulse indicator alongside haptics
    let visualPulse = startVisualPulseIndicator(frequencyHz: f)
    
    var playback: HapticPlayback?
    do { playback = try output.startPulseTrainIndefinite(frequencyHz: f) } catch { print("Error: \(error)") }
    
    print("\n")
    Terminal.prompt("Press Enter to STOP ■")
    _ = readLine()
    
    playback?.stop()
    visualPulse.stop()
    print("\n")
  }
}

func startVisualPulseIndicator(frequencyHz: Double) -> HapticPlayback {
  let queue = DispatchQueue(label: "visual.pulse", qos: .userInitiated)
  let timer = DispatchSource.makeTimerSource(queue: queue)
  let interval = max(0.01, 1.0 / max(0.1, frequencyHz))
  
  let frames = ["⠋","⠙","⠹","⠸","⠼","⠴","⠦","⠧","⠇","⠏"]
  var frameIndex = 0
  Terminal.hideCursor()
  timer.schedule(deadline: .now(), repeating: interval)
  timer.setEventHandler {
    let dot = (frameIndex % 2 == 0) ? "●" : "○"
    let spinner = frames[frameIndex % frames.count]
    let accent = ANSI.fg(99, 205, 218)
    let text = ANSI.fg(230, 230, 230)
    print("\r  " + accent + "🔊" + ANSI.reset + " " + text + "Playing" + ANSI.reset + "  " + accent + spinner + ANSI.reset + "  Pulse: " + accent + dot + ANSI.reset + "   ", terminator: "")
    fflush(stdout)
    frameIndex = (frameIndex + 1) % frames.count
  }
  timer.resume()
  return HapticPlayback {
    timer.cancel()
    Terminal.showCursor()
    print("")
  }
}

func parseFrequencies(from input: String) -> [Double] {
  input
    .split(whereSeparator: { $0 == "," || $0 == " " || $0 == ";" || $0 == "/" })
    .compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
}

func runQuiz(output: HapticOutput, rounds: Int = 5) {
  print("")
  Terminal.printBox(
    title: "🧪 QUIZ MODE",
    lines: [
      "Identify two superposed frequencies",
      "Choices: \(trainingFrequencies.map { String(Int($0)) }.joined(separator: ", ")) Hz"
    ]
  )
  
  var score = 0
  let freqs = trainingFrequencies
  for round in 1...rounds {
    let a = freqs.randomElement() ?? 2
    var b = freqs.randomElement() ?? 3
    while b == a {
      b = freqs.randomElement() ?? 5
    }
    Terminal.printBox(title: "Round \(round)/\(rounds)", lines: [])
    Terminal.prompt("Press Enter to START ▶")
    _ = readLine()
    
    var playback: HapticPlayback?
    do { playback = try output.startSuperpositionIndefinite(freqA: a, freqB: b) } catch { print("Error playing haptics: \(error)") }
    let accent = ANSI.fg(99, 205, 218)
    let text = ANSI.fg(230, 230, 230)
    print("  " + accent + "🎵" + ANSI.reset + " " + text + "Playing superposition..." + ANSI.reset)
    Terminal.prompt("Press Enter to STOP ■")
    _ = readLine()
    playback?.stop()
    
    print("\n  " + ANSI.bold + "What two frequencies?" + ANSI.reset + " " + ANSI.dim + "(e.g., '2 5')" + ANSI.reset + ": ", terminator: "")
    let guess = readLine() ?? ""
    let values = parseFrequencies(from: guess).map { Int($0) }
    let correct = Set([Int(a), Int(b)])
    let guessed = Set(values)
    
    if guessed == correct {
      let msg = "Correct! \(correct.sorted().map(String.init).joined(separator: " + ")) Hz"
      Terminal.printBox(title: nil, lines: ["✅ " + msg], accent: (80, 220, 120))
      score += 1
    } else {
      let msg = "Not quite. It was \(correct.sorted().map(String.init).joined(separator: " + ")) Hz"
      Terminal.printBox(title: nil, lines: ["❌ " + msg], accent: (240, 100, 100))
    }
    print("")
  }
  
  let percentage = Int((Double(score) / Double(rounds)) * 100)
  var lines: [String] = ["Score: \(score)/\(rounds) (\(percentage)%)"]
  if percentage >= 80 {
    lines.append("🌟 Excellent work!")
  } else if percentage >= 60 {
    lines.append("👍 Good job!")
  } else {
    lines.append("📚 Keep practicing!")
  }
  Terminal.printBox(title: "📊 FINAL SCORE", lines: lines)
}

func main() {
  Terminal.clearScreen()
  Terminal.printBox(
    title: "✨ HAPTIC THINGS ✨",
    lines: [
      "Frequency Training & Quiz System"
    ]
  )

  let output = chooseHapticsOutput()
  do {
    try output.prepare()
    let accent = ANSI.fg(99, 205, 218)
    let text = ANSI.fg(230, 230, 230)
    print("\n" + accent + "✓" + ANSI.reset + " " + text + "Haptic system initialized" + ANSI.reset)
  } catch {
    let warn = ANSI.fg(240, 170, 60)
    let text = ANSI.fg(230, 230, 230)
    print("\n" + warn + "⚠️" + ANSI.reset + " " + text + "Haptics not available; continuing with console fallback." + ANSI.reset)
    print("   Reason: \(error.localizedDescription)")
  }

  runTraining(output: output)
  runQuiz(output: output, rounds: 5)

  Terminal.printBox(title: nil, lines: ["Thank you for using Haptic Things! 👋"])
  print("")
}

main()

#if os(macOS)
// MARK: - macOS Trackpad Haptics (AppKit)

final class MacTrackpadHapticsOutput: HapticOutput {
  private let performer = NSHapticFeedbackManager.defaultPerformer

  func prepare() throws {
    // No explicit preparation needed for NSHapticFeedbackManager
  }

  func playPulseTrain(frequencyHz: Double, duration: TimeInterval) throws {
    guard frequencyHz > 0, duration > 0 else { return }
    let numPulses = max(1, Int((duration * frequencyHz).rounded(.down)))
    let period = 1.0 / frequencyHz
    for _ in 0..<numPulses {
      performer.perform(.generic, performanceTime: .now)
      Thread.sleep(forTimeInterval: period)
    }
  }

  func playSuperposition(freqA: Double, freqB: Double, duration: TimeInterval) throws {
    guard duration > 0 else { return }
    // Generate merged schedule of click times for both frequencies.
    let timesA = eventTimes(for: freqA, duration: duration)
    let timesB = eventTimes(for: freqB, duration: duration)
    var merged = mergeAndDedup(timesA, timesB)
    let start = Date()

    // Drive clicks according to relative schedule using sleeps.
    var lastElapsed: TimeInterval = 0
    while let next = merged.first {
      merged.removeFirst()
      let elapsed = Date().timeIntervalSince(start)
      let delay = max(0, next - elapsed)
      if delay > 0 { Thread.sleep(forTimeInterval: delay) }
      performer.perform(.generic, performanceTime: .now)
      lastElapsed = next
    }

    // Ensure total duration has passed
    let remaining = duration - Date().timeIntervalSince(start)
    if remaining > 0 { Thread.sleep(forTimeInterval: remaining) }
  }

  private func eventTimes(for frequencyHz: Double, duration: TimeInterval) -> [TimeInterval] {
    guard frequencyHz > 0, duration > 0 else { return [] }
    let numPulses = max(1, Int((duration * frequencyHz).rounded(.down)))
    var times: [TimeInterval] = []
    times.reserveCapacity(numPulses)
    let period = 1.0 / frequencyHz
    for i in 0..<numPulses { times.append(Double(i) * period) }
    return times
  }

  private func mergeAndDedup(_ a: [TimeInterval], _ b: [TimeInterval]) -> [TimeInterval] {
    var i = 0, j = 0
    var out: [TimeInterval] = []
    let eps = 1e-4
    while i < a.count || j < b.count {
      let nextA = i < a.count ? a[i] : .infinity
      let nextB = j < b.count ? b[j] : .infinity
      let next = min(nextA, nextB)
      if out.isEmpty || abs(out.last! - next) > eps { out.append(next) }
      if abs(nextA - next) < eps { i += 1 }
      if abs(nextB - next) < eps { j += 1 }
    }
    return out
  }

  func startPulseTrainIndefinite(frequencyHz: Double) throws -> HapticPlayback {
    let queue = DispatchQueue(label: "trackpad.pulse.indef", qos: .userInitiated)
    let timer = DispatchSource.makeTimerSource(queue: queue)
    let interval = max(0.01, 1.0 / max(0.1, frequencyHz))
    timer.schedule(deadline: .now(), repeating: interval)
    timer.setEventHandler { [performer] in
      performer.perform(.generic, performanceTime: .now)
    }
    timer.resume()
    return HapticPlayback { timer.cancel() }
  }

  func startSuperpositionIndefinite(freqA: Double, freqB: Double) throws -> HapticPlayback {
    let queue = DispatchQueue(label: "trackpad.super.indef", qos: .userInitiated)
    let timerA = DispatchSource.makeTimerSource(queue: queue)
    let timerB = DispatchSource.makeTimerSource(queue: queue)
    let intervalA = max(0.01, 1.0 / max(0.1, freqA))
    let intervalB = max(0.01, 1.0 / max(0.1, freqB))
    timerA.schedule(deadline: .now(), repeating: intervalA)
    timerB.schedule(deadline: .now(), repeating: intervalB)
    timerA.setEventHandler { [performer] in performer.perform(.generic, performanceTime: .now) }
    timerB.setEventHandler { [performer] in performer.perform(.generic, performanceTime: .now) }
    timerA.resume(); timerB.resume()
    return HapticPlayback { timerA.cancel(); timerB.cancel() }
  }
}
#endif


