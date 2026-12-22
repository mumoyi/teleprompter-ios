import XCTest
import SwiftData
@testable import Teleprompter

final class ScrollClockTests: XCTestCase {
    func testFrameRateIndependentDistance() {
        func distance(fps: Int) -> Double {
            var clock = ScrollClock()
            clock.resume()
            _ = clock.advance(timestamp: 0, speed: 35, maximum: 10000)
            for frame in 1...(fps * 10) {
                _ = clock.advance(timestamp: Double(frame) / Double(fps), speed: 35, maximum: 10000)
            }
            return clock.offset
        }
        XCTAssertEqual(distance(fps: 60), 350, accuracy: 0.001)
        XCTAssertEqual(distance(fps: 120), 350, accuracy: 0.001)
    }

    func testPauseResumeAndDragDoNotJump() {
        var clock = ScrollClock()
        clock.resume()
        _ = clock.advance(timestamp: 0, speed: 35, maximum: 1000)
        _ = clock.advance(timestamp: 1, speed: 35, maximum: 1000)
        clock.pause()
        _ = clock.advance(timestamp: 100, speed: 35, maximum: 1000)
        XCTAssertEqual(clock.offset, 35)
        clock.seek(to: 200, maximum: 1000)
        clock.resume()
        _ = clock.advance(timestamp: 101, speed: 35, maximum: 1000)
        XCTAssertEqual(clock.offset, 200)
        _ = clock.advance(timestamp: 102, speed: 35, maximum: 1000)
        XCTAssertEqual(clock.offset, 235)
    }

    func testEndStopsScrollingAndClampsSeek() {
        var clock = ScrollClock()
        clock.resume()
        _ = clock.advance(timestamp: 0, speed: 100, maximum: 50)
        _ = clock.advance(timestamp: 1, speed: 100, maximum: 50)
        XCTAssertEqual(clock.offset, 50)
        XCTAssertFalse(clock.isRunning)
        clock.seek(to: -10, maximum: 50)
        XCTAssertEqual(clock.offset, 0)
    }
}

final class RecordingFlowTests: XCTestCase {
    func testDoubleStartAndFinishGate() {
        var flow = RecordingFlow()
        flow.state = .ready
        XCTAssertTrue(flow.beginCountdown())
        XCTAssertFalse(flow.beginCountdown())
        flow.startCapture()
        XCTAssertEqual(flow.state, .starting)
        flow.didStart()
        XCTAssertEqual(flow.state, .recording)
        flow.requestStop()
        XCTAssertEqual(flow.state, .stopping)
        XCTAssertFalse(flow.beginCountdown())
        flow.didFinish()
        XCTAssertEqual(flow.state, .preview)
    }

    func testCountdownCancellationAndLateStart() {
        var flow = RecordingFlow()
        flow.state = .ready
        _ = flow.beginCountdown()
        flow.cancelCountdown()
        flow.startCapture()
        XCTAssertEqual(flow.state, .ready)
        _ = flow.beginCountdown()
        flow.startCapture()
        flow.requestStop()
        flow.didStart()
        XCTAssertEqual(flow.state, .stopping)
    }
}

@MainActor
final class ScriptTests: XCTestCase {
    func testPersistentSaveUpdateDelete() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // SwiftData may retain SQLite connections beyond this scope. Leave this
        // isolated temporary store to the simulator's normal temporary cleanup.
        let config = ModelConfiguration(url: directory.appendingPathComponent("scripts.store"))
        let id: UUID
        do {
            let container = try ModelContainer(for: Script.self, configurations: config)
            let script = Script(title: "测试", body: "原稿")
            id = script.id
            container.mainContext.insert(script)
            try container.mainContext.save()
        }
        let reloaded = try ModelContainer(for: Script.self, configurations: config)
        let script = try XCTUnwrap(reloaded.mainContext.fetch(FetchDescriptor<Script>()).first)
        XCTAssertEqual(script.id, id)
        XCTAssertEqual(script.body, "原稿")
        script.body = "已修改"
        try reloaded.mainContext.save()
        XCTAssertEqual(try reloaded.mainContext.fetch(FetchDescriptor<Script>()).first?.body, "已修改")
        reloaded.mainContext.delete(script)
        try reloaded.mainContext.save()
        XCTAssertTrue(try reloaded.mainContext.fetch(FetchDescriptor<Script>()).isEmpty)
    }

    func testDraftDoesNotModifyOriginalUntilSaved() {
        let script = Script(title: "标题", body: "原稿")
        var draft = ScriptDraft(script: script)
        draft.body = "AI 候选结果"
        XCTAssertEqual(script.body, "原稿")
        XCTAssertTrue(draft.hasChanges)
        draft.body = "  \n "
        XCTAssertFalse(draft.canRecord)
    }
}

@MainActor
final class WritingTests: XCTestCase {
    func testFailedGenerationPreservesCandidateAndSource() async {
        let model = WritingViewModel(client: FakeWriter(fails: true))
        model.input = "原始台本"
        model.result = "之前的候选稿"
        await model.generate(connection: .init(baseURL: "https://example.com", accessCode: "test"))
        XCTAssertEqual(model.input, "原始台本")
        XCTAssertEqual(model.result, "之前的候选稿")
        XCTAssertNotNil(model.error)
        XCTAssertFalse(model.isLoading)
    }

    func testCancellationDoesNotApplyLateResult() async {
        let model = WritingViewModel(client: FakeWriter(fails: false))
        model.input = "原始台本"
        let task = Task { await model.generate(connection: .init(baseURL: "https://example.com", accessCode: "test")) }
        await Task.yield()
        model.cancel()
        await task.value
        XCTAssertEqual(model.result, "")
        XCTAssertEqual(model.input, "原始台本")
    }
}

private struct FakeWriter: WritingProviding {
    let fails: Bool
    func generate(_ request: WritingRequest, connection: BackendConnection) async throws -> String {
        if fails { throw APIError.serviceUnavailable }
        try? await Task.sleep(for: .milliseconds(100))
        return "延迟结果"
    }
}

final class ServiceConfigurationTests: XCTestCase {
    func testInvalidAddressIsRejected() {
        let data = Data(#"{"baseURL":"http://example.com","accessCode":"test-internal-access-code-00000001"}"#.utf8)
        XCTAssertThrowsError(try ServiceConfiguration.decode(data))
    }

    func testEmptyAccessCodeIsRejected() {
        let data = Data(#"{"baseURL":"https://example.com","accessCode":" "}"#.utf8)
        XCTAssertThrowsError(try ServiceConfiguration.decode(data))
    }

    func testConfiguredServiceNeedsNoUserInput() throws {
        let data = Data(#"{"baseURL":"https://example.com/teleprompter","accessCode":"test-internal-access-code-00000001"}"#.utf8)
        let service = try ServiceConfiguration.decode(data)
        let connection = BackendConnection(baseURL: service.baseURL, accessCode: service.accessCode)
        XCTAssertEqual(try connection.url(path: "api/v1/writing").absoluteString, "https://example.com/teleprompter/api/v1/writing")
        XCTAssertFalse(connection.accessCode.isEmpty)
    }

    @MainActor
    func testProductionSettingsUseBundledServiceWithoutSetup() throws {
        guard let service = ServiceConfiguration.bundled() else {
            throw XCTSkip("公开源码不包含团队访问配置；导入配置后执行此项测试")
        }
        let settings = AppSettings()
        XCTAssertTrue(settings.connection.baseURL == service.baseURL)
        XCTAssertTrue(settings.connection.accessCode == service.accessCode)
    }

    @MainActor
    func testUITestingDoesNotLoadBundledCredentials() {
        XCTAssertTrue(AppSettings(testing: true).connection.accessCode.isEmpty)
    }
}

@MainActor
final class PhotoSaveTests: XCTestCase {
    func testImportFailureKeepsLocalVideo() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mov")
        try Data("test video".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let store = RecordingStore(importVideo: { _ in throw CaptureError.message("模拟相册拒绝") })
        do {
            _ = try await store.saveToPhotos(url)
            XCTFail("相册导入失败应允许用户重试")
        } catch {
            XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        }
    }

    func testCleanupFailureStillReportsSuccessfulImport() async throws {
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mov")
        var imports = 0
        let store = RecordingStore(importVideo: { _ in imports += 1 })
        let warning = try await store.saveToPhotos(missing)
        XCTAssertEqual(imports, 1)
        XCTAssertTrue(warning?.contains("已保存到相册") == true)
    }
}

final class CaptureConfigurationTests: XCTestCase {
    func testAllFourModesAndExistingPreferenceRemainAvailable() {
        XCTAssertEqual(Set(CaptureQuality.allCases.map(\.rawValue)), [
            "1080p / 30 帧", "1080p / 60 帧", "4K / 30 帧", "4K / 60 帧"
        ])
        XCTAssertEqual(CaptureQuality(rawValue: "4K / 30 帧"), .ultra)
        XCTAssertEqual(CaptureQuality(rawValue: "1080p / 30 帧"), .fullHD)
    }
}

final class CameraZoomTests: XCTestCase {
    func testTripleCameraUsesUserFacingMultipliers() {
        let zoom = CameraZoom(multiplier: 0.5, minimum: 1, maximum: 30, switchFactors: [2, 10], front: false)
        XCTAssertEqual(zoom.presets, [0.5, 1, 2, 5])
        XCTAssertEqual(zoom.deviceFactor(for: 0.5), 1)
        XCTAssertEqual(zoom.deviceFactor(for: 1), 2)
        XCTAssertEqual(zoom.deviceFactor(for: 5), 10)
        XCTAssertEqual(zoom.range, 0.5...15)
    }

    func testSingleAndDualCameraDoNotInventUltraWideOrFiveTimesLens() {
        let wide = CameraZoom(multiplier: 1, minimum: 1, maximum: 8, switchFactors: [], front: false)
        XCTAssertEqual(wide.presets, [1, 2])
        let dual = CameraZoom(multiplier: 1, minimum: 1, maximum: 15, switchFactors: [3], front: false)
        XCTAssertEqual(dual.presets, [1, 2, 3])
    }

    func testZoomClampsToActiveFormatAndHandlesInvalidValues() {
        let zoom = CameraZoom(multiplier: 0.5, minimum: 2, maximum: 6, switchFactors: [2, 10], front: false)
        XCTAssertEqual(zoom.presets, [1, 2])
        XCTAssertEqual(zoom.deviceFactor(for: -10), 2)
        XCTAssertEqual(zoom.deviceFactor(for: 100), 6)
        XCTAssertEqual(zoom.deviceFactor(for: .nan), 2)
        let front = CameraZoom(multiplier: 1, minimum: 1, maximum: 10, switchFactors: [], front: true)
        XCTAssertEqual(front.range, 1...3)
    }

    func testUnsupportedModesFallBackWithoutInventingSupport() {
        XCTAssertEqual(CaptureQuality.ultra60.supportedChoice(in: [.ultra, .fullHD60, .fullHD]), .ultra)
        XCTAssertEqual(CaptureQuality.ultra60.supportedChoice(in: [.fullHD60, .fullHD]), .fullHD60)
        XCTAssertEqual(CaptureQuality.fullHD60.supportedChoice(in: [.ultra, .fullHD]), .fullHD)
        XCTAssertEqual(CaptureQuality.ultra.supportedChoice(in: [.fullHD]), .fullHD)
        XCTAssertNil(CaptureQuality.ultra60.supportedChoice(in: []))
        XCTAssertEqual(CaptureQuality.ultra60.framesPerSecond, 60)
        XCTAssertEqual(CaptureQuality.fullHD60.width, 1920)
    }
}
