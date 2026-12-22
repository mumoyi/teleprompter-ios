import AVFoundation
import Foundation
import Observation
import Photos

struct RecordingFile: Identifiable, Equatable {
    let url: URL
    let createdAt: Date
    var id: String { url.lastPathComponent }
}

enum RecordingFiles {
    static func directory() throws -> URL {
        let base = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        var folder = base.appendingPathComponent("Recordings", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        return folder
    }

    static func newURL() throws -> URL {
        let folder = try directory()
        let values = try folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        if let available = values.volumeAvailableCapacityForImportantUsage, available < 1_000_000_000 {
            throw CaptureError.message("可用空间不足 1 GB，请先清理空间再拍摄。")
        }
        return folder.appendingPathComponent(UUID().uuidString).appendingPathExtension("mov")
    }
}

@MainActor @Observable
final class RecordingStore {
    private(set) var files: [RecordingFile] = []
    var error: String?
    private var refreshing = false
    @ObservationIgnored private let importVideo: (URL) async throws -> Void

    init(importVideo: ((URL) async throws -> Void)? = nil) {
        self.importVideo = importVideo ?? { url in try await Self.importToPhotos(url) }
    }

    func refresh() async {
        guard !refreshing else { return }
        refreshing = true
        defer { refreshing = false }
        do {
            let urls = try FileManager.default.contentsOfDirectory(at: RecordingFiles.directory(), includingPropertiesForKeys: [.creationDateKey])
            var result: [RecordingFile] = []
            var unreadable = false
            for url in urls where url.pathExtension.lowercased() == "mov" {
                let asset = AVURLAsset(url: url)
                guard (try? await asset.load(.isPlayable)) == true else { unreadable = true; continue }
                guard let tracks = try? await asset.loadTracks(withMediaType: .video), !tracks.isEmpty else { unreadable = true; continue }
                let date = (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .now
                result.append(RecordingFile(url: url, createdAt: date))
            }
            files = result.sorted { $0.createdAt > $1.createdAt }
            error = unreadable ? "有录制中断的文件暂时无法播放，文件已保留，未自动删除。" : nil
        } catch { self.error = "读取本地录像失败：\(error.localizedDescription)" }
    }

    func discard(_ url: URL) throws {
        try FileManager.default.removeItem(at: url)
        files.removeAll { $0.url == url }
    }

    func saveToPhotos(_ url: URL) async throws -> String? {
        try await importVideo(url)
        // Photos succeeded. A local cleanup error must not invite another import.
        do {
            try discard(url)
            return nil
        } catch {
            return "视频已保存到相册，但清理本地副本失败。请勿重复保存；可回首页删除本地副本。"
        }
    }

    private static func importToPhotos(_ url: URL) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            throw CaptureError.message("未允许添加到相册。你可以在系统设置中开启权限，或使用分享导出；视频已保留。")
        }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
        }
    }
}
