import SwiftUI

struct RecordingView: View {
    let text: String
    @Environment(AppSettings.self) private var settings
    @Environment(RecordingStore.self) private var recordings
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var model = RecordingViewModel()
    @State private var showPrompter = true
    @State private var showControls = false
    @State private var showCaptureControls = false
    @State private var preview: RecordingFile?

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color.black.ignoresSafeArea()
                CameraPreview(session: model.camera.session, front: model.isFront).ignoresSafeArea()
                VStack(spacing: 12) {
                    topBar
                    VStack(spacing: 0) {
                        HStack {
                            Spacer()
                            Button { model.prompter.reset() } label: {
                                Image(systemName: "arrow.counterclockwise").font(.system(size: 20)).frame(width: 44, height: 44)
                            }.accessibilityLabel("重置台词")
                        }.padding(.horizontal, 4)
                        TeleprompterText(text: text, fontSize: settings.fontSize, engine: model.prompter)
                    }
                    .frame(height: max(72 + settings.fontSize * 1.6, geometry.size.height * settings.panelHeight))
                    .background(.black.opacity(settings.panelOpacity), in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(.white.opacity(0.15)))
                    .opacity(showPrompter ? 1 : 0)
                    .allowsHitTesting(showPrompter)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16).padding(.top, 12)
                if case let .countdown(number) = model.flow.state {
                    Text("\(number)").font(.system(size: 100, weight: .bold, design: .rounded))
                        .shadow(radius: 16).allowsHitTesting(false)
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 12) {
                if let error = model.error {
                    ScrollView {
                        VStack(spacing: 8) {
                            Text(error).font(.callout).multilineTextAlignment(.center)
                            if model.flow.state == .failed {
                                HStack {
                                    Button("系统设置") { if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) } }
                                        .frame(minHeight: 44)
                                    Button("重新准备") { Task { await model.prepare(quality: settings.quality) } }
                                        .frame(minHeight: 44)
                                }.buttonStyle(.bordered)
                            }
                        }
                    }.frame(maxHeight: 120).clipped()
                }
                zoomBar
                controlBar
                recordButton
                if model.flow.state == .stopping { Text("处理中").font(.caption) }
            }.padding(16).frame(maxWidth: .infinity).background(.black)
        }
        .foregroundStyle(.white)
        .preferredColorScheme(.dark)
        .task { model.prompter.speed = settings.speed; await model.prepare(quality: settings.quality) }
        .onDisappear { if preview == nil { model.shutdown() } }
        .onChange(of: settings.speed) { _, speed in model.prompter.speed = speed }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { model.sceneActive() }
            else if phase == .background { model.sceneInactive() }
        }
        .onChange(of: model.recordedURL) { _, url in
            if let url { preview = RecordingFile(url: url, createdAt: .now) }
        }
        .sheet(isPresented: $showCaptureControls) {
            CaptureControls(model: model).presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showControls) { PrompterControls().presentationDetents([.medium, .large]) }
        .fullScreenCover(item: $preview, onDismiss: {
            Task { await recordings.refresh() }
            model.returnFromPreview()
        }) { file in VideoReviewView(file: file) }
        .interactiveDismissDisabled(model.flow.state.locksControls)
    }

    private var topBar: some View {
        HStack {
            Button { dismiss() } label: { Image(systemName: "xmark").font(.system(size: 22)).frame(width: 44, height: 44).background(.black.opacity(0.4), in: Circle()) }
                .disabled(model.flow.state.locksControls).accessibilityLabel("关闭拍摄")
            Spacer()
            VStack(spacing: 4) {
                Button { showCaptureControls = true } label: {
                    HStack(spacing: 4) {
                        Text(model.qualityLabel)
                        Image(systemName: "chevron.down")
                    }.font(.caption.weight(.semibold)).frame(minHeight: 44)
                }.disabled(model.flow.state != .ready)
                    .accessibilityLabel("拍摄设置").accessibilityValue(model.qualityLabel)
                    .accessibilityIdentifier("recording-quality")
                if let start = model.recordingStartedAt, model.flow.state == .recording || model.flow.state == .stopping {
                    HStack(spacing: 6) {
                        Circle().fill(.red).frame(width: 7, height: 7)
                        Text(start, style: .timer).monospacedDigit()
                    }.font(.caption)
                }
            }
            Spacer()
            Button { showPrompter.toggle() } label: { Image(systemName: showPrompter ? "eye" : "eye.slash").font(.system(size: 22)).frame(width: 44, height: 44).background(.black.opacity(0.4), in: Circle()) }
                .accessibilityLabel(showPrompter ? "隐藏台词" : "显示台词")
        }
    }

    @ViewBuilder
    private var zoomBar: some View {
        if let zoom = model.zoom, zoom.range.upperBound > zoom.range.lowerBound {
            HStack(spacing: 8) {
                ForEach(zoom.presets, id: \.self) { value in
                    Button { model.setZoom(value) } label: {
                        Text(CameraZoom.label(value)).font(.callout.weight(.semibold))
                            .foregroundStyle(abs(model.zoomValue - value) < 0.05 ? .black : .white)
                            .frame(minWidth: 44, minHeight: 44)
                            .background(abs(model.zoomValue - value) < 0.05 ? Color.white : Color.white.opacity(0.15), in: Capsule())
                    }.accessibilityLabel("倍率 " + CameraZoom.label(value))
                }
            }.buttonStyle(.plain).disabled(model.flow.state != .ready)
        }
    }

    private var controlBar: some View {
        HStack(alignment: .top, spacing: 12) {
            Button { showControls = true } label: {
                toolLabel("提词设置", icon: "slider.horizontal.3")
            }
            Button { model.prompter.toggle() } label: {
                toolLabel(model.prompter.isRunning ? "暂停" : "继续", icon: model.prompter.isRunning ? "pause" : "play")
            }.accessibilityLabel(model.prompter.isRunning ? "暂停提词" : "继续提词")
                .disabled(model.flow.state == .preparing || model.flow.state == .starting || model.flow.state == .stopping)
            Button { model.switchCamera() } label: {
                toolLabel("切换镜头", icon: "arrow.triangle.2.circlepath.camera")
            }.disabled(model.flow.state != .ready)
        }.buttonStyle(.plain)
    }

    private func toolLabel(_ title: String, icon: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon).font(.system(size: 22)).frame(height: 28)
            Text(title).font(.caption).fixedSize(horizontal: false, vertical: true)
        }.frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
    }

    private var recordButton: some View {
        Button {
            if model.flow.state.locksControls { model.stop() } else { model.start() }
        } label: {
            ZStack {
                Circle().stroke(.white, lineWidth: 4).frame(width: 82, height: 82)
                if model.flow.state == .recording || model.flow.state == .starting {
                    RoundedRectangle(cornerRadius: 8).fill(.red).frame(width: 32, height: 32)
                } else if model.flow.state == .preparing || model.flow.state == .stopping {
                    ProgressView().tint(.white)
                } else {
                    Circle().fill(.white).frame(width: 66, height: 66)
                }
            }
        }
        .disabled([.preparing, .stopping, .failed, .preview].contains(model.flow.state))
        .accessibilityLabel(model.flow.state.locksControls ? "停止或取消录制" : "开始录制")
    }

}

private struct PrompterControls: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        @Bindable var settings = settings
        NavigationStack {
            Form {
                slider("字号", value: $settings.fontSize, range: 20...60, suffix: "点")
                slider("滚动速度", value: $settings.speed, range: 10...100, suffix: "点/秒")
                VStack(alignment: .leading) {
                    Text("提词板高度 \(Int(settings.panelHeight * 100))%")
                    Slider(value: $settings.panelHeight, in: 0.2...0.6)
                }
                VStack(alignment: .leading) {
                    Text("背景不透明度 \(Int(settings.panelOpacity * 100))%")
                    Slider(value: $settings.panelOpacity, in: 0.1...1)
                }
            }.navigationTitle("提词设置").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
        }
    }
    private func slider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, suffix: String) -> some View {
        VStack(alignment: .leading) { Text("\(title) \(Int(value.wrappedValue)) \(suffix)"); Slider(value: value, in: range, step: 1) }
    }
}

private struct CaptureControls: View {
    let model: RecordingViewModel
    @Environment(AppSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Picker("画质", selection: Binding(get: { model.actualQuality }, set: {
                    guard model.flow.state == .ready else { return }
                    settings.quality = $0
                    model.changeQuality($0)
                })) {
                    ForEach(model.supportedQualities) { Text($0.rawValue).tag($0) }
                }.accessibilityIdentifier("recording-quality-picker")
                if let zoom = model.zoom, zoom.range.upperBound > zoom.range.lowerBound {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("倍率 " + CameraZoom.label(model.zoomValue)).monospacedDigit()
                        Slider(value: Binding(get: { model.zoomValue }, set: { model.setZoom($0) }),
                               in: zoom.range, step: 0.1)
                            .accessibilityLabel("镜头倍率").accessibilityIdentifier("camera-zoom")
                    }
                }
            }.disabled(model.flow.state != .ready)
                .navigationTitle("拍摄设置").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
        }
    }
}
