import AVFoundation
import XCTest
@testable import Teleprompter

@MainActor
final class CameraHardwareTests: XCTestCase {
    func testFourModesAndZoomOnIPhone15ProMax() async throws {
        #if targetEnvironment(simulator)
        throw XCTSkip("真实相机配置需要连接 iPhone 验证")
        #else
        guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized,
              AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
            throw XCTSkip("请先在 App 授予相机和麦克风权限")
        }
        let camera = CameraService()
        defer { camera.suspend() }
        var config = try await ready(camera) { camera.prepare(quality: .ultra) }
        XCTAssertTrue(config.front)
        for front in [true, false] {
            if !front { config = try await ready(camera) { camera.switchCamera() } }
            XCTAssertEqual(config.front, front)
            XCTAssertEqual(Set(config.supportedQualities), Set(CaptureQuality.allCases))
            for quality in CaptureQuality.allCases {
                config = try await ready(camera) { camera.prepare(quality: quality) }
                XCTAssertEqual(config.quality, quality)
                let device = try XCTUnwrap(camera.session.inputs.compactMap { $0 as? AVCaptureDeviceInput }
                    .first { $0.device.hasMediaType(.video) }?.device)
                let size = CMVideoFormatDescriptionGetDimensions(device.activeFormat.formatDescription)
                XCTAssertEqual(size.width, quality.width)
                XCTAssertEqual(size.height, quality.height)
                XCTAssertEqual(CMTimeGetSeconds(device.activeVideoMinFrameDuration), 1 / Double(quality.framesPerSecond), accuracy: 0.00001)
                XCTAssertEqual(CMTimeGetSeconds(device.activeVideoMaxFrameDuration), 1 / Double(quality.framesPerSecond), accuracy: 0.00001)
                XCTAssertFalse(device.isVideoHDREnabled)
                if !front { XCTAssertEqual(config.zoom.presets, [0.5, 1, 2, 5]) }
                for value in config.zoom.presets + [config.zoom.range.upperBound] {
                    let changed = expectation(description: "倍率设置完成")
                    camera.setHandler { event in
                        if case let .zoomChanged(actual) = event {
                            XCTAssertEqual(actual, value, accuracy: 0.01)
                            changed.fulfill()
                        } else if case let .failed(message) = event {
                            XCTFail(message); changed.fulfill()
                        }
                    }
                    camera.setZoom(value)
                    await fulfillment(of: [changed], timeout: 10)
                    XCTAssertEqual(Double(device.videoZoomFactor), config.zoom.deviceFactor(for: value), accuracy: 0.01)
                }
                print("Camera verified: \(front ? "front" : "back"), \(quality.rawValue), presets=\(config.zoom.presets)")
            }
        }
        #endif
    }

    private func ready(_ camera: CameraService, action: () -> Void) async throws -> CameraConfiguration {
        let completed = expectation(description: "相机配置完成")
        var result: CameraConfiguration?
        camera.setHandler { event in
            if case let .ready(configuration) = event {
                result = configuration
                completed.fulfill()
            } else if case let .failed(message) = event {
                XCTFail(message); completed.fulfill()
            }
        }
        action()
        await fulfillment(of: [completed], timeout: 20)
        return try XCTUnwrap(result)
    }
}
