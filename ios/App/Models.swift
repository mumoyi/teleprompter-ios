import Foundation
import SwiftData

@Model
final class Script {
    @Attribute(.unique) var id: UUID
    var title: String
    var body: String
    var createdAt: Date
    var updatedAt: Date

    init(title: String, body: String) {
        id = UUID()
        self.title = title
        self.body = body
        createdAt = .now
        updatedAt = .now
    }
}

struct ScriptDraft {
    var title: String
    var body: String
    private let originalTitle: String
    private let originalBody: String

    init(script: Script? = nil, title: String = "", body: String = "") {
        self.title = script?.title ?? title
        self.body = script?.body ?? body
        originalTitle = script?.title ?? ""
        originalBody = script?.body ?? ""
    }

    var hasChanges: Bool { title != originalTitle || body != originalBody }
    var canRecord: Bool { !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    var estimatedSeconds: Int { max(1, Int(ceil(Double(body.filter { !$0.isWhitespace }.count) / 4))) }
}

struct ScrollClock {
    private(set) var offset: Double = 0
    private(set) var isRunning = false
    private var previousTimestamp: Double?

    mutating func resume() { isRunning = true; previousTimestamp = nil }
    mutating func pause() { isRunning = false; previousTimestamp = nil }
    mutating func reset() { offset = 0; pause() }
    mutating func seek(to value: Double, maximum: Double) {
        offset = min(max(0, value), max(0, maximum))
        pause()
    }

    mutating func advance(timestamp: Double, speed: Double, maximum: Double) -> Double {
        guard isRunning else { return offset }
        defer { if isRunning { previousTimestamp = timestamp } }
        guard let previousTimestamp else { return offset }
        offset = min(max(0, maximum), offset + max(0, timestamp - previousTimestamp) * max(0, speed))
        if offset >= maximum { pause() }
        return offset
    }
}

enum RecordingState: Equatable {
    case preparing, ready, countdown(Int), starting, recording, stopping, preview, failed
    var locksControls: Bool {
        switch self {
        case .countdown, .starting, .recording, .stopping: return true
        default: return false
        }
    }
}

struct RecordingFlow {
    var state: RecordingState = .preparing
    mutating func beginCountdown() -> Bool {
        guard state == .ready else { return false }
        state = .countdown(3)
        return true
    }
    mutating func cancelCountdown() { if case .countdown = state { state = .ready } }
    mutating func startCapture() { if case .countdown = state { state = .starting } }
    mutating func didStart() { if state == .starting { state = .recording } }
    mutating func requestStop() { if state == .recording || state == .starting { state = .stopping } }
    mutating func didFinish() {
        if [.starting, .recording, .stopping].contains(state) { state = .preview }
    }
}

enum CaptureQuality: String, CaseIterable, Identifiable {
    case ultra = "4K / 30 帧"
    case ultra60 = "4K / 60 帧"
    case fullHD = "1080p / 30 帧"
    case fullHD60 = "1080p / 60 帧"
    var id: String { rawValue }
    var width: Int32 { self == .ultra || self == .ultra60 ? 3840 : 1920 }
    var height: Int32 { width == 3840 ? 2160 : 1080 }
    var framesPerSecond: Int32 { self == .ultra60 || self == .fullHD60 ? 60 : 30 }

    func supportedChoice(in available: [CaptureQuality]) -> CaptureQuality? {
        let fallback: [CaptureQuality]
        switch self {
        case .ultra60: fallback = [.ultra60, .ultra, .fullHD60, .fullHD]
        case .ultra: fallback = [.ultra, .fullHD]
        case .fullHD60: fallback = [.fullHD60, .fullHD]
        case .fullHD: fallback = [.fullHD]
        }
        return fallback.first { available.contains($0) }
    }
}
