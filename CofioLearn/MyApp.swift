import SwiftUI
import SwiftData

@main struct MyApp: App {
    @State private var content = ContentStore()
    @State private var store = StoreManager()
    @State private var profile = StudyProfile()
    @State private var admin = AdminService()
    @AppStorage("contentLanguage") private var language: AppLanguage = .english

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(content)
                .environment(store)
                .environment(profile)
                .environment(admin)
                .environment(\.contentLanguage, language)
                .task {
                    async let account: Void = admin.refresh()
                    await content.load()
                    await store.loadProducts(for: content)
                    await account
                }
        }
        .modelContainer(for: [SetProgress.self, MockExamRecord.self])
    }
}
