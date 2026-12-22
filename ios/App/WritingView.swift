import SwiftUI

struct WritingView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @State private var model: WritingViewModel
    let onUse: (String, String) -> Void

    init(source: String = "", onUse: @escaping (String, String) -> Void) {
        let model = WritingViewModel()
        model.input = source
        model.operation = source.isEmpty ? "generate" : "rewrite"
        _model = State(initialValue: model)
        self.onUse = onUse
    }

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Picker("操作", selection: $model.operation) {
                        Text("主题起稿").tag("generate")
                        Text("原稿润色").tag("rewrite")
                    }.pickerStyle(.segmented).disabled(model.isLoading)
                    VStack(alignment: .leading, spacing: 8) {
                        Text(model.operation == "generate" ? "主题" : "原稿").font(.headline)
                        TextEditor(text: $model.input).frame(minHeight: 150).padding(8)
                            .scrollContentBackground(.hidden).background(Palette.surface, in: RoundedRectangle(cornerRadius: 12))
                            .disabled(model.isLoading).accessibilityIdentifier("writing-input")
                        Text("\(model.input.count) / 10000 字").font(.caption).foregroundStyle(model.input.count > 10000 ? .red : .secondary)
                    }
                    VStack(spacing: 0) {
                        HStack {
                            Text("时长")
                            Spacer()
                            Picker("时长", selection: $model.duration) {
                                Text("30 秒").tag(30)
                                ForEach([1, 2, 3, 5], id: \.self) { Text("\($0) 分钟").tag($0 * 60) }
                            }.labelsHidden().frame(minHeight: 44)
                        }
                        Divider()
                        HStack {
                            Text("风格")
                            Spacer()
                            Picker("风格", selection: $model.tone) {
                                Text("自然口语").tag("natural")
                                Text("专业清晰").tag("professional")
                                Text("活泼表达").tag("lively")
                            }.labelsHidden().frame(minHeight: 44)
                        }
                    }.pickerStyle(.menu).frame(minHeight: 44).disabled(model.isLoading)
                    if model.isLoading {
                        HStack {
                            ProgressView()
                            Text("生成中").font(.subheadline)
                            Spacer()
                            Button("取消") { model.cancel() }.frame(minWidth: 44, minHeight: 44)
                        }.padding().background(Palette.surface, in: RoundedRectangle(cornerRadius: 12))
                    } else {
                        Button { Task { await model.generate(connection: settings.connection) } } label: {
                            Text(model.result.isEmpty ? "生成文案" : "重新生成")
                                .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 10)
                        }.buttonStyle(.borderedProminent).buttonBorderShape(.roundedRectangle(radius: 12)).disabled(!model.canGenerate).accessibilityIdentifier("generate-writing")
                    }
                    if let error = model.error { Text(error).font(.callout).foregroundStyle(.red) }
                    if !model.result.isEmpty {
                        Divider()
                        Text("候选文案").font(.headline)
                        TextEditor(text: $model.result).frame(minHeight: 240).padding(8)
                            .scrollContentBackground(.hidden).background(Palette.surface, in: RoundedRectangle(cornerRadius: 12))
                        Button {
                            onUse(model.result, model.operation == "generate" ? model.input : "")
                        } label: {
                            Label("使用", systemImage: "checkmark").frame(maxWidth: .infinity).padding(.vertical, 9)
                        }.buttonStyle(.borderedProminent).buttonBorderShape(.roundedRectangle(radius: 12))
                            .disabled(model.isLoading || model.result.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }.padding(16)
            }
            .background(Palette.background)
            .scrollDismissesKeyboard(.interactively)
            .preferredColorScheme(.light)
            .navigationTitle("智能文案").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { model.cancel(); dismiss() } }
                ToolbarItemGroup(placement: .keyboard) { Spacer(); Button("收起键盘") { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) } }
            }
            .onDisappear { model.cancel() }
        }
    }
}

struct SettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var settings = settings
        NavigationStack {
            Form {
                Section("拍摄") {
                    Picker("画质", selection: $settings.quality) {
                        ForEach(CaptureQuality.allCases) { Text($0.rawValue).tag($0) }
                    }.accessibilityIdentifier("capture-quality")
                }
            }.scrollContentBackground(.hidden).background(Palette.background)
                .preferredColorScheme(.light)
                .navigationTitle("设置").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }.accessibilityIdentifier("settings-done")
                } }
        }
    }
}
