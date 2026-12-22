import SwiftUI
import SwiftData

@main
struct TeleprompterApp: App {
    @State private var settings: AppSettings
    @State private var recordings = RecordingStore()
    private let container: ModelContainer?
    private let storageError: String?

    init() {
        let testing = ProcessInfo.processInfo.arguments.contains("--ui-testing")
        _settings = State(initialValue: AppSettings(testing: testing))
        do {
            let config = ModelConfiguration(isStoredInMemoryOnly: testing)
            container = try ModelContainer(for: Script.self, configurations: config)
            storageError = nil
        } catch {
            container = nil
            storageError = error.localizedDescription
        }
    }

    var body: some Scene {
        WindowGroup {
            if let container {
                HomeView()
                    .modelContainer(container)
                    .environment(settings)
                    .environment(recordings)
                    .tint(Palette.blue)
                    .buttonBorderShape(.roundedRectangle(radius: 12))
            } else {
                ContentUnavailableView("无法打开台本库", systemImage: "externaldrive.badge.exclamationmark", description: Text("请重新打开 App。已有数据未被删除。\n\(storageError ?? "")"))
            }
        }
    }
}

enum Palette {
    static let blue = Color(red: 0.22, green: 0.32, blue: 0.92)
    static let green = Color(red: 0.03, green: 0.48, blue: 0.36)
    static let background = Color.white
    static let surface = Color(red: 0.96, green: 0.97, blue: 0.98)
}
