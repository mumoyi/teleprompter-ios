import AVKit
import SwiftUI

struct VideoReviewView: View {
    let file: RecordingFile
    @Environment(RecordingStore.self) private var recordings
    @Environment(\.dismiss) private var dismiss
    @State private var player: AVPlayer?
    @State private var metadata = "读取视频信息…"
    @State private var isSaving = false
    @State private var saved = false
    @State private var saveMessage = ""
    @State private var showDelete = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                VideoPlayer(player: player).background(.black).clipShape(RoundedRectangle(cornerRadius: 12))
                Text(metadata).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                if let error { Text(error).font(.callout).foregroundStyle(.red) }
                HStack(spacing: 12) {
                    ShareLink(item: file.url) { Label("分享", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity, minHeight: 44) }
                        .buttonStyle(.bordered).disabled(isSaving || saved)
                    Button {
                        player?.pause()
                        Task {
                            isSaving = true
                            defer { isSaving = false }
                            do {
                                saveMessage = try await recordings.saveToPhotos(file.url) ?? ""
                                saved = true
                            }
                            catch { self.error = error.localizedDescription }
                        }
                    } label: {
                        HStack { if isSaving { ProgressView().tint(.white) }; Label("保存相册", systemImage: "square.and.arrow.down") }.frame(maxWidth: .infinity, minHeight: 44)
                    }.buttonStyle(.borderedProminent).buttonBorderShape(.roundedRectangle(radius: 12)).disabled(isSaving || saved)
                }
            }.padding(16)
                .preferredColorScheme(.light)
                .navigationTitle("拍摄预览").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() }.disabled(isSaving) }
                    ToolbarItem(placement: .topBarTrailing) { Button(role: .destructive) { showDelete = true } label: { Image(systemName: "trash").frame(width: 44, height: 44) }.accessibilityLabel("删除视频").disabled(isSaving || saved) }
                }
                .interactiveDismissDisabled(isSaving)
                .confirmationDialog("放弃这段视频？", isPresented: $showDelete, titleVisibility: .visible) {
                    Button("删除本地视频", role: .destructive) {
                        player?.pause()
                        do { try recordings.discard(file.url); dismiss() } catch { self.error = error.localizedDescription }
                    }
                }
                .alert("已保存到相册", isPresented: $saved) { Button("完成") { dismiss() } } message: { Text(saveMessage) }
                .task {
                    player = AVPlayer(url: file.url)
                    let asset = AVURLAsset(url: file.url)
                    do {
                        let duration = try await asset.load(.duration)
                        let tracks = try await asset.loadTracks(withMediaType: .video)
                        if let track = tracks.first {
                            let (size, transform, rate) = try await track.load(.naturalSize, .preferredTransform, .nominalFrameRate)
                            let display = size.applying(transform)
                            metadata = "\(Int(abs(display.width))) × \(Int(abs(display.height))) · \(Int(rate.rounded())) 帧/秒 · \(Int(duration.seconds.rounded())) 秒"
                        } else { metadata = "未找到视频画面" }
                    } catch { metadata = "无法读取视频信息，文件已保留" }
                }
                .onDisappear { player?.pause(); player = nil }
        }
    }
}
