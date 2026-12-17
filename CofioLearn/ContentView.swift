import SwiftUI
import SwiftData

/// Root tab bar. The Admin tab only appears for approved admin accounts.
struct ContentView: View {
    @Environment(ContentStore.self) private var content
    @Environment(StoreManager.self) private var store
    @Environment(AdminService.self) private var admin

    var body: some View {
        TabView {
            Tab("Discover", systemImage: "square.grid.2x2.fill") {
                DiscoverView()
            }
            Tab("Library", systemImage: "books.vertical.fill") {
                LibraryView()
            }
            Tab("Tools", systemImage: store.hasAllAccess ? "wand.and.stars" : "lock.fill") {
                ToolsView()
            }
            Tab("Progress", systemImage: "chart.line.uptrend.xyaxis") {
                StatsView()
            }
            Tab("Account", systemImage: "person.crop.circle.fill") {
                AccountView()
            }
            if admin.isApproved {
                Tab("Admin", systemImage: "shield.lefthalf.filled") {
                    AdminView()
                }
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .tint(Theme.brand)
        .overlay {
            if content.isLoading && content.subjects.isEmpty {
                ProgressView().controlSize(.large)
            }
        }
    }
}

#Preview {
    ContentView()
        .environment(ContentStore.preview)
        .environment(StoreManager())
        .environment(StudyProfile())
        .environment(AdminService())
        .modelContainer(for: [SetProgress.self, MockExamRecord.self], inMemory: true)
}
