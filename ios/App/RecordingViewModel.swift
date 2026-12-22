import AVFoundation
import Observation
import UIKit

@MainActor @Observable
final class RecordingViewModel {
    let camera = CameraService()
    let prompter = TeleprompterEngine()
    private(set) var flow = RecordingFlow()
    var qualityLabel = "准备相机"
    private(set) var actualQuality = CaptureQuality.ultra
    private(set) var supportedQualities: [CaptureQuality] = []
    private(set) var zoom: CameraZoom?
    private(set) var zoomValue = 1.0
    var isFront = true
    var error: String?
    var recordedURL: URL?
    var recordingStartedAt: Date?
    private var quality = CaptureQuality.ultra
    @ObservationIgnored private var countdownTask: Task<Void, Never>?
    @ObservationIgnored private var backgroundTask = UIBackgroundTaskIdentifier.invalid
    @ObservationIgnored private var stopped = false
    @ObservationIgnored private var previousIdleDisabled = false
    @ObservationIgnored private var capturedIdleSetting = false

    init() {
        camera.setHandler { [weak self] event in self?.handle(event) }
    }

    func prepare(quality: CaptureQuality) async {
        self.quality = quality
        stopped = false
        if !capturedIdleSetting {
            previousIdleDisabled = UIApplication.shared.isIdleTimerDisabled
            capturedIdleSetting = true
        }
        UIApplication.shared.isIdleTimerDisabled = true
        flow.state = .preparing
        let cameraGranted = await AVCaptureDevice.requestAccess(for: .video)
        let microphoneGranted = await AVCaptureDevice.requestAccess(for: .audio)
        guard !stopped else { return }
        guard cameraGranted, microphoneGranted else {
            flow.state = .failed
            error = "拍摄需要相机和麦克风权限，请前往系统设置开启。"
            return
        }
        camera.prepare(quality: quality)
    }

    func start() {
        guard flow.beginCountdown() else { return }
        error = nil
        prompter.reset()
        countdownTask = Task { [weak self] in
            guard let self else { return }
            for number in (1...3).reversed() {
                guard !Task.isCancelled, case .countdown = flow.state else { return }
                flow.state = .countdown(number)
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
            }
            guard !Task.isCancelled, case .countdown = flow.state else { return }
            do {
                let url = try RecordingFiles.newURL()
                flow.startCapture()
                camera.startRecording(to: url)
            } catch {
                flow.state = .ready
                self.error = error.localizedDescription
            }
        }
    }

    func stop() {
        prompter.pause()
        if case .countdown = flow.state {
            countdownTask?.cancel()
            flow.cancelCountdown()
        } else {
            flow.requestStop()
            camera.stopRecording()
        }
    }

    func switchCamera() {
        guard flow.state == .ready else { return }
        flow.state = .preparing
        camera.switchCamera()
    }

    func changeQuality(_ value: CaptureQuality) {
        guard flow.state == .ready, supportedQualities.contains(value) else { return }
        quality = value
        error = nil
        flow.state = .preparing
        camera.prepare(quality: value)
    }

    func setZoom(_ value: Double) {
        guard flow.state == .ready, let zoom else { return }
        zoomValue = zoom.clamped(value)
        camera.setZoom(zoomValue)
    }

    func sceneInactive() {
        prompter.pause()
        if flow.state.locksControls {
            if backgroundTask == .invalid {
                backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "完成视频文件") { [weak self] in
                    Task { @MainActor in self?.endBackgroundTask() }
                }
            }
            stop()
        }
        camera.suspend()
        if flow.state == .ready || flow.state == .preparing { flow.state = .preparing; endBackgroundTask() }
    }

    func sceneActive() {
        guard !stopped, !flow.state.locksControls, recordedURL == nil, flow.state != .failed else { return }
        flow.state = .preparing
        camera.prepare(quality: quality)
    }

    func returnFromPreview() {
        stopped = false
        UIApplication.shared.isIdleTimerDisabled = true
        recordedURL = nil
        recordingStartedAt = nil
        prompter.reset()
        flow.state = .preparing
        camera.prepare(quality: quality)
    }

    func shutdown() {
        stopped = true
        countdownTask?.cancel()
        prompter.pause()
        camera.suspend()
        if capturedIdleSetting { UIApplication.shared.isIdleTimerDisabled = previousIdleDisabled }
    }

    private func handle(_ event: CameraEvent) {
        switch event {
        case let .ready(configuration):
            guard !stopped, !flow.state.locksControls, recordedURL == nil else { return }
            actualQuality = configuration.quality
            qualityLabel = configuration.quality.rawValue
            supportedQualities = configuration.supportedQualities
            zoom = configuration.zoom
            zoomValue = configuration.zoomValue
            isFront = configuration.front
            error = configuration.quality == quality ? nil : "当前镜头已切换为 \(configuration.quality.rawValue)。"
            flow.state = .ready
        case let .zoomChanged(value):
            zoomValue = value
        case .started:
            flow.didStart()
            if flow.state == .recording {
                recordingStartedAt = .now
                prompter.resume()
            }
        case let .finished(url, warning):
            prompter.pause()
            camera.suspend()
            endBackgroundTask()
            if let url {
                flow.didFinish()
                recordedURL = url
                if let warning { error = warning }
            } else {
                flow.state = .failed
                error = warning ?? "视频未能完整写入。文件已保留，请重试拍摄。"
            }
        case let .interrupted(message):
            stop()
            error = message
            if !flow.state.locksControls { flow.state = .failed }
        case .interruptionEnded:
            if !flow.state.locksControls, recordedURL == nil, !stopped {
                flow.state = .preparing
                camera.prepare(quality: quality)
            }
        case let .failed(message):
            flow.state = .failed
            prompter.pause()
            error = message
            endBackgroundTask()
        }
    }

    private func endBackgroundTask() {
        if backgroundTask != .invalid {
            UIApplication.shared.endBackgroundTask(backgroundTask)
            backgroundTask = .invalid
        }
    }
}
