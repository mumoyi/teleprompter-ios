import SwiftData
import SwiftUI

private struct EditorRoute: Identifiable {
    let id = UUID()
    var script: Script?
    var title = ""
    var body = ""
}

private struct CaptureRoute: Identifiable {
    let id = UUID()
    let text: String
}

struct HomeView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Environment(RecordingStore.self) private var recordings
    @Query(sort: \Script.updatedAt, order: .reverse) private var scripts: [Script]
    @State private var editor: EditorRoute?
    @State private var showWriting = false
    @State private var showSettings = false
    @State private var showPicker = false
    @State private var capture: CaptureRoute?
    @State private var review: RecordingFile?
    @State private var deletion: Script?
    @State private var error: String?
    @State private var search = ""

    private var filteredScripts: [Script] {
        search.isEmpty ? scripts : scripts.filter { $0.title.localizedCaseInsensitiveContains(search) || $0.body.localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    header
                    HStack(spacing: 12) {
                        Button {
                            if scripts.isEmpty { editor = EditorRoute() } else { showPicker = true }
                        } label: {
                            feature("提词拍摄", icon: "video", color: Palette.blue)
                        }.accessibilityIdentifier("start-shooting")
                        Button { showWriting = true } label: {
                            feature("智能文案", icon: "square.and.pencil", color: Palette.green)
                        }.accessibilityIdentifier("ai-writing")
                    }.buttonStyle(.plain)
                    if !recordings.files.isEmpty { pendingRecordings }
                    HStack {
                        Text("我的台本").font(.title3.bold())
                        Text("\(scripts.count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        Spacer()
                        Button { editor = EditorRoute() } label: {
                            Label("新建", systemImage: "plus").frame(minHeight: 44)
                        }.font(.subheadline.weight(.medium)).accessibilityIdentifier("new-script")
                    }.padding(.top, 12)
                    if scripts.isEmpty {
                        Button("新建台本") { editor = EditorRoute() }
                            .buttonStyle(.bordered).controlSize(.large)
                            .frame(maxWidth: .infinity).padding(.vertical, 32)
                    } else {
                        HStack {
                            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                            TextField("搜索台本", text: $search).frame(minHeight: 44)
                        }.padding(.horizontal, 12).background(Palette.surface, in: RoundedRectangle(cornerRadius: 12))
                        LazyVStack(spacing: 0) {
                            ForEach(filteredScripts) { script in
                                scriptRow(script)
                                Divider()
                            }
                        }
                    }
                    if let message = recordings.error { Text(message).font(.footnote).foregroundStyle(.secondary) }
                }.padding(16)
            }
            .background(Palette.background)
            .preferredColorScheme(.light)
            .toolbar(.hidden, for: .navigationBar)
            .sheet(item: $editor) { route in ScriptEditorView(script: route.script, title: route.title, body: route.body) }
            .sheet(isPresented: $showWriting) {
                WritingView { text, topic in
                    showWriting = false
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(350))
                        editor = EditorRoute(title: String(topic.prefix(24)), body: text)
                    }
                }
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .sheet(isPresented: $showPicker) {
                NavigationStack {
                    List(scripts.filter { !$0.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) { script in
                        Button(script.title) {
                            showPicker = false
                            Task { @MainActor in
                                try? await Task.sleep(for: .milliseconds(350))
                                capture = CaptureRoute(text: script.body)
                            }
                        }
                    }.navigationTitle("选择拍摄台本").navigationBarTitleDisplayMode(.inline)
                        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { showPicker = false } } }
                }
            }
            .fullScreenCover(item: $capture, onDismiss: { Task { await recordings.refresh() } }) { route in RecordingView(text: route.text) }
            .sheet(item: $review, onDismiss: { Task { await recordings.refresh() } }) { file in VideoReviewView(file: file) }
            .confirmationDialog("删除这份台本？", isPresented: Binding(get: { deletion != nil }, set: { if !$0 { deletion = nil } }), titleVisibility: .visible) {
                Button("删除台本", role: .destructive) {
                    guard let script = deletion else { return }
                    context.delete(script)
                    do { try context.save() } catch { context.rollback(); self.error = error.localizedDescription }
                    deletion = nil
                }
            }
            .alert("操作未完成", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("知道了") { error = nil } } message: { Text(error ?? "") }
            .task { await recordings.refresh() }
            .onChange(of: scenePhase) { _, phase in if phase == .active, capture == nil { Task { await recordings.refresh() } } }
        }
    }

    private var header: some View {
        HStack {
            Text("提词拍摄").font(.title2.bold())
            Spacer()
            Button { showSettings = true } label: {
                Image(systemName: "slider.horizontal.3").font(.title3).frame(width: 44, height: 44)
            }.foregroundStyle(.primary).accessibilityLabel("设置").accessibilityIdentifier("settings")
        }
    }

    private func feature(_ title: String, icon: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: icon).font(.title2)
            Text(title).font(.headline).fixedSize(horizontal: false, vertical: true)
        }.frame(maxWidth: .infinity, minHeight: 80, alignment: .leading).padding(16)
            .foregroundStyle(.white)
            .background(color, in: RoundedRectangle(cornerRadius: 12))
    }

    private var pendingRecordings: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("待保存录像").font(.headline)
            ForEach(recordings.files) { file in
                Button { review = file } label: {
                    HStack {
                        Text(file.createdAt.formatted(date: .abbreviated, time: .shortened))
                        Spacer()
                        Image(systemName: "play.circle")
                    }.frame(minHeight: 44)
                }
            }
        }.padding(12).background(Palette.surface, in: RoundedRectangle(cornerRadius: 12))
    }

    private func scriptRow(_ script: Script) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Button { editor = EditorRoute(script: script) } label: {
                VStack(alignment: .leading, spacing: 6) {
                    Text(script.title).font(.headline).foregroundStyle(.primary).lineLimit(1)
                    Text(script.body).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .multilineTextAlignment(.leading).contentShape(Rectangle())
            }.buttonStyle(.plain)
            HStack(spacing: 12) {
                Text("\(script.body.count) 字 · 约 \(ScriptDraft(script: script).estimatedSeconds) 秒")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Button { capture = CaptureRoute(text: script.body) } label: {
                    Label("拍摄", systemImage: "video").frame(minWidth: 44, minHeight: 44)
                }.font(.subheadline.weight(.medium))
                    .disabled(script.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Menu {
                    Button("编辑") { editor = EditorRoute(script: script) }
                    Button("删除", role: .destructive) { deletion = script }
                } label: { Image(systemName: "ellipsis").frame(width: 44, height: 44) }
                    .accessibilityLabel("台本操作")
            }
        }.padding(.vertical, 12)
    }

}

struct ScriptEditorView: View {
    let script: Script?
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(RecordingStore.self) private var recordings
    @State private var draft: ScriptDraft
    @State private var savedScript: Script?
    @State private var showDiscard = false
    @State private var showWriting = false
    @State private var showCapture = false
    @State private var error: String?

    init(script: Script? = nil, title: String = "", body: String = "") {
        self.script = script
        _draft = State(initialValue: ScriptDraft(script: script, title: title, body: body))
        _savedScript = State(initialValue: script)
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                TextField("标题", text: $draft.title).font(.title2.bold()).accessibilityIdentifier("script-title")
                HStack {
                    Text("\(draft.body.count) 字 · 约 \(draft.estimatedSeconds) 秒").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button { showWriting = true } label: { Label("润色", systemImage: "square.and.pencil").frame(minHeight: 44) }
                        .font(.subheadline).disabled(!draft.canRecord)
                }
                ZStack(alignment: .topLeading) {
                    if draft.body.isEmpty { Text("正文").foregroundStyle(.tertiary).padding(.top, 8).padding(.leading, 5).allowsHitTesting(false) }
                    TextEditor(text: $draft.body).scrollContentBackground(.hidden).font(.body).lineSpacing(7)
                        .accessibilityIdentifier("script-body")
                }
                Button {
                    if save() { showCapture = true }
                } label: {
                    Label("拍摄", systemImage: "video").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 10)
                }.buttonStyle(.borderedProminent).buttonBorderShape(.roundedRectangle(radius: 12)).disabled(!draft.canRecord).accessibilityIdentifier("record-script")
            }.padding(16)
                .navigationTitle(savedScript == nil ? "新建台本" : "编辑台本").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("关闭") { if draft.hasChanges { showDiscard = true } else { dismiss() } } }
                    ToolbarItem(placement: .confirmationAction) { Button("保存") { if save() { dismiss() } }.disabled(!draft.canRecord).accessibilityIdentifier("save-script") }
                    ToolbarItemGroup(placement: .keyboard) { Spacer(); Button("收起键盘") { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) } }
                }
                .interactiveDismissDisabled(draft.hasChanges)
                .confirmationDialog("有未保存的修改", isPresented: $showDiscard, titleVisibility: .visible) {
                    Button("保存并关闭") { if save() { dismiss() } }.disabled(!draft.canRecord)
                    Button("放弃修改", role: .destructive) { dismiss() }
                    Button("继续编辑", role: .cancel) { }
                }
                .sheet(isPresented: $showWriting) {
                    WritingView(source: draft.body) { text, _ in draft.body = text; showWriting = false }
                }
                .fullScreenCover(isPresented: $showCapture, onDismiss: { Task { await recordings.refresh() } }) { RecordingView(text: draft.body) }
                .alert("保存失败", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("知道了") { error = nil } } message: { Text(error ?? "") }
        }
    }

    private func save() -> Bool {
        guard draft.canRecord else { return false }
        let title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let item = savedScript ?? Script(title: "", body: "")
        if savedScript == nil { context.insert(item) }
        item.title = title.isEmpty ? String(draft.body.trimmingCharacters(in: .whitespacesAndNewlines).prefix(20)) : title
        item.body = draft.body
        item.updatedAt = .now
        do {
            try context.save()
            savedScript = item
            draft = ScriptDraft(script: item)
            return true
        } catch {
            context.rollback()
            self.error = error.localizedDescription
            return false
        }
    }
}
