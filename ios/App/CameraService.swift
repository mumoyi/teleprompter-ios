import AVFoundation
import Foundation
import UIKit

enum CaptureError: LocalizedError {
    case message(String)
    var errorDescription: String? { if case let .message(text) = self { return text }; return nil }
}

enum CameraEvent {
    case ready(CameraConfiguration)
    case zoomChanged(Double)
    case started
    case finished(URL?, warning: String?)
    case interrupted(String)
    case interruptionEnded
    case failed(String)
}

// All session/input/output mutation stays on captureQueue. Preview layer attachment
// and layout happen on the main thread, as required by UIKit.
final class CameraService: NSObject, @unchecked Sendable {
    let session = AVCaptureSession()
    private let captureQueue = DispatchQueue(label: "teleprompter.camera", qos: .userInitiated)
    private let movieOutput = AVCaptureMovieFileOutput()
    private var videoInput: AVCaptureDeviceInput?
    private var configured = false
    private var front = true
    private var desiredQuality = CaptureQuality.ultra
    private var actualQuality = CaptureQuality.ultra
    private var displayZoom = 1.0
    private var inFlight = false
    private var stopRequested = false
    private var stopSessionAfterRecording = false
    private var observers: [NSObjectProtocol] = []
    private var handler: (@MainActor (CameraEvent) -> Void)?

    @MainActor
    func setHandler(_ handler: @escaping @MainActor (CameraEvent) -> Void) { self.handler = handler }

    private func emit(_ event: CameraEvent) {
        DispatchQueue.main.async { [weak self] in self?.handler?(event) }
    }

    func prepare(quality: CaptureQuality) {
        captureQueue.async { [self] in
            guard !inFlight else { return }
            do {
                desiredQuality = quality
                stopSessionAfterRecording = false
                try configureAudio()
                if !configured { try configureSession() }
                else { try applyQuality() }
                if !session.isRunning { session.startRunning() }
                emitReady()
            } catch { emit(.failed(error.localizedDescription)) }
        }
    }

    private func configureAudio() throws {
        let audio = AVAudioSession.sharedInstance()
        try audio.setCategory(.playAndRecord, mode: .videoRecording, options: [.defaultToSpeaker, .allowBluetoothHFP])
        try audio.setActive(true)
    }

    private func configureSession() throws {
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        guard let device = camera(front: front) else { throw CaptureError.message("当前设备没有可用相机，请在真实 iPhone 上拍摄。") }
        let video = try AVCaptureDeviceInput(device: device)
        guard let microphone = AVCaptureDevice.default(for: .audio) else { throw CaptureError.message("无法使用麦克风。") }
        let audio = try AVCaptureDeviceInput(device: microphone)
        guard session.canAddInput(video), session.canAddInput(audio), session.canAddOutput(movieOutput) else {
            throw CaptureError.message("无法配置相机和麦克风，请关闭其他相机应用后重试。")
        }
        session.addInput(video)
        session.addInput(audio)
        session.addOutput(movieOutput)
        videoInput = video
        movieOutput.minFreeDiskSpaceLimit = 200_000_000
        do { try selectFormat(device) }
        catch {
            session.removeInput(video); session.removeInput(audio); session.removeOutput(movieOutput)
            videoInput = nil
            throw error
        }
        configureOutputConnection()
        configured = true
        observeSession()
    }

    private func camera(front: Bool) -> AVCaptureDevice? {
        if front { return AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front) }
        for type: AVCaptureDevice.DeviceType in [.builtInTripleCamera, .builtInDualWideCamera, .builtInDualCamera, .builtInWideAngleCamera] {
            if let device = AVCaptureDevice.default(type, for: .video, position: .back) { return device }
        }
        return nil
    }

    private func format(_ quality: CaptureQuality, on device: AVCaptureDevice) -> AVCaptureDevice.Format? {
        let matches = device.formats.filter {
            let size = CMVideoFormatDescriptionGetDimensions($0.formatDescription)
            let fps = Double(quality.framesPerSecond)
            return size.width == quality.width && size.height == quality.height &&
                $0.videoSupportedFrameRateRanges.contains { $0.minFrameRate <= fps && $0.maxFrameRate >= fps }
        }
        return matches.first { !$0.isVideoBinned && $0.supportedColorSpaces.contains(.sRGB) }
            ?? matches.first { $0.supportedColorSpaces.contains(.sRGB) } ?? matches.first
    }

    private func supportedQualities(_ device: AVCaptureDevice) -> [CaptureQuality] {
        CaptureQuality.allCases.filter { format($0, on: device) != nil }
    }

    private func zoomConfiguration(_ device: AVCaptureDevice) -> CameraZoom {
        let multiplier: Double
        if #available(iOS 18.0, *) {
            multiplier = Double(device.displayVideoZoomFactorMultiplier)
        } else if device.constituentDevices.contains(where: { $0.deviceType == .builtInUltraWideCamera }),
                  let wideFactor = device.virtualDeviceSwitchOverVideoZoomFactors.first {
            multiplier = 1 / wideFactor.doubleValue
        } else { multiplier = 1 }
        return CameraZoom(multiplier: multiplier,
                          minimum: Double(device.minAvailableVideoZoomFactor),
                          maximum: Double(min(device.maxAvailableVideoZoomFactor, device.activeFormat.videoMaxZoomFactor)),
                          switchFactors: device.virtualDeviceSwitchOverVideoZoomFactors.map(\.doubleValue),
                          front: device.position == .front)
    }

    private func emitReady() {
        guard let device = videoInput?.device else { return }
        let zoom = zoomConfiguration(device)
        displayZoom = Double(device.videoZoomFactor) * zoom.multiplier
        emit(.ready(CameraConfiguration(quality: actualQuality, supportedQualities: supportedQualities(device),
                                        front: front, zoom: zoom, zoomValue: displayZoom)))
    }

    private func selectFormat(_ device: AVCaptureDevice) throws {
        guard let quality = desiredQuality.supportedChoice(in: supportedQualities(device)),
              let selected = format(quality, on: device) else {
            throw CaptureError.message("当前镜头不支持所选画质。")
        }
        session.sessionPreset = .inputPriority
        try device.lockForConfiguration()
        defer { device.unlockForConfiguration() }
        device.activeFormat = selected
        device.activeVideoMinFrameDuration = CMTime(value: 1, timescale: quality.framesPerSecond)
        device.activeVideoMaxFrameDuration = CMTime(value: 1, timescale: quality.framesPerSecond)
        device.automaticallyAdjustsVideoHDREnabled = false
        if device.isVideoHDREnabled { device.isVideoHDREnabled = false }
        if selected.supportedColorSpaces.contains(.sRGB) { device.activeColorSpace = .sRGB }
        if device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
        if device.isExposureModeSupported(.continuousAutoExposure) { device.exposureMode = .continuousAutoExposure }
        if device.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) { device.whiteBalanceMode = .continuousAutoWhiteBalance }
        let zoom = zoomConfiguration(device)
        displayZoom = zoom.clamped(displayZoom)
        device.videoZoomFactor = CGFloat(zoom.deviceFactor(for: displayZoom))
        actualQuality = quality
    }

    func setZoom(_ value: Double) {
        captureQueue.async { [self] in
            guard !inFlight, let device = videoInput?.device else { return }
            do {
                try device.lockForConfiguration()
                defer { device.unlockForConfiguration() }
                let zoom = zoomConfiguration(device)
                displayZoom = zoom.clamped(value)
                device.videoZoomFactor = CGFloat(zoom.deviceFactor(for: displayZoom))
                emit(.zoomChanged(Double(device.videoZoomFactor) * zoom.multiplier))
            } catch { emit(.failed(error.localizedDescription)) }
        }
    }

    private func applyQuality() throws {
        guard let device = videoInput?.device, !inFlight else { return }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        try selectFormat(device)
        configureOutputConnection()
    }

    private func configureOutputConnection() {
        guard let connection = movieOutput.connection(with: .video) else { return }
        if connection.isVideoRotationAngleSupported(90) { connection.videoRotationAngle = 90 }
        if connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = false
        }
        if connection.isVideoStabilizationSupported, videoInput?.device.activeFormat.isVideoStabilizationModeSupported(.standard) == true {
            connection.preferredVideoStabilizationMode = .standard
        } else { connection.preferredVideoStabilizationMode = .off }
        let codec: AVVideoCodecType = movieOutput.availableVideoCodecTypes.contains(.hevc) ? .hevc : .h264
        if movieOutput.availableVideoCodecTypes.contains(codec) {
            movieOutput.setOutputSettings([AVVideoCodecKey: codec], for: connection)
        }
    }

    func switchCamera() {
        captureQueue.async { [self] in
            guard !inFlight, let old = videoInput else { return }
            guard let device = camera(front: !front) else {
                emit(.failed("当前设备没有另一侧的可用镜头。")); return
            }
            do {
                let replacement = try AVCaptureDeviceInput(device: device)
                session.beginConfiguration()
                session.removeInput(old)
                guard session.canAddInput(replacement) else {
                    session.addInput(old); session.commitConfiguration()
                    throw CaptureError.message("无法切换到这个镜头。")
                }
                session.addInput(replacement)
                videoInput = replacement
                let previousZoom = displayZoom
                displayZoom = 1
                do { try selectFormat(device) }
                catch {
                    session.removeInput(replacement); session.addInput(old); videoInput = old
                    displayZoom = previousZoom
                    try? selectFormat(old.device)
                    session.commitConfiguration()
                    throw error
                }
                front.toggle()
                configureOutputConnection()
                session.commitConfiguration()
                emitReady()
            } catch { emit(.failed(error.localizedDescription)) }
        }
    }

    func startRecording(to url: URL) {
        captureQueue.async { [self] in
            guard configured, session.isRunning, !inFlight else {
                emit(.failed("相机尚未就绪，请稍后重试。")); return
            }
            inFlight = true
            stopRequested = false
            movieOutput.startRecording(to: url, recordingDelegate: self)
        }
    }

    func stopRecording() {
        captureQueue.async { [self] in
            guard inFlight else { return }
            stopRequested = true
            if movieOutput.isRecording { movieOutput.stopRecording() }
        }
    }

    func suspend() {
        captureQueue.async { [self] in
            stopSessionAfterRecording = true
            if inFlight {
                stopRequested = true
                if movieOutput.isRecording { movieOutput.stopRecording() }
            } else {
                if session.isRunning { session.stopRunning() }
                try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            }
        }
    }

    private func observeSession() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: AVCaptureSession.wasInterruptedNotification, object: session, queue: nil) { [weak self] _ in
            self?.stopRecording()
            self?.emit(.interrupted("拍摄被系统中断，已尝试保留当前录像。"))
        })
        observers.append(center.addObserver(forName: AVCaptureSession.interruptionEndedNotification, object: session, queue: nil) { [weak self] _ in
            self?.emit(.interruptionEnded)
        })
        observers.append(center.addObserver(forName: AVCaptureSession.runtimeErrorNotification, object: session, queue: nil) { [weak self] _ in
            self?.stopRecording()
            self?.emit(.interrupted("相机发生运行错误，请返回后重新打开拍摄。"))
        })
        observers.append(center.addObserver(forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: nil) { [weak self] _ in
            if ProcessInfo.processInfo.thermalState == .critical {
                self?.stopRecording()
                self?.emit(.interrupted("手机温度过高，已停止录制。请等待降温后再拍摄。"))
            }
        })
    }

    deinit { observers.forEach(NotificationCenter.default.removeObserver) }
}

extension CameraService: AVCaptureFileOutputRecordingDelegate {
    func fileOutput(_ output: AVCaptureFileOutput, didStartRecordingTo fileURL: URL, from connections: [AVCaptureConnection]) {
        captureQueue.async { [self] in
            emit(.started)
            if stopRequested { movieOutput.stopRecording() }
        }
    }

    func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL, from connections: [AVCaptureConnection], error: Error?) {
        captureQueue.async { [self] in
            inFlight = false
            stopRequested = false
            if stopSessionAfterRecording {
                if session.isRunning { session.stopRunning() }
                try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            }
            let nsError = error as NSError?
            let successful = error == nil || (nsError?.userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool == true)
            emit(.finished(successful ? outputFileURL : nil, warning: error == nil ? nil : "录制已中断。可用视频会保留；请检查播放是否完整。"))
        }
    }
}
