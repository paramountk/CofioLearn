import SwiftUI
import SwiftData
import StoreKit

/// Settings, language, purchases and data (replaces Account.jsx / Subscription.jsx).
struct AccountView: View {
    @Environment(StoreManager.self) private var store
    @Environment(StudyProfile.self) private var profile
    @Environment(AdminService.self) private var admin
    @Environment(ContentStore.self) private var content
    @Environment(\.modelContext) private var modelContext
    @AppStorage("contentLanguage") private var language: AppLanguage = .english

    @State private var showManageSubscription = false
    @State private var showAllAccess = false
    @State private var confirmReset = false
    @State private var adminError: String?
    @AppStorage("useDemoContent") private var useDemoContent = false

    var body: some View {
        @Bindable var profile = profile
        @Bindable var store = store
        NavigationStack {
            Form {
                Section {
                    Picker("Card language", selection: $language) {
                        ForEach(AppLanguage.allCases) { Text("\($0.flag) \($0.displayName)").tag($0) }
                    }
                    Stepper(value: $profile.studyGoal, in: 1...500, step: 5) {
                        LabeledContent("Daily goal", value: "\(profile.studyGoal) cards")
                    }
                } header: {
                    Text("Study")
                } footer: {
                    Text("Welsh cards fall back to English where a translation isn't available yet.")
                }

                Section("Membership") {
                    if store.hasAllAccess {
                        Label("All-Access is active", systemImage: "crown.fill")
                            .foregroundStyle(Theme.brand)
                        Button("Manage subscription") { showManageSubscription = true }
                    } else {
                        Button {
                            showAllAccess = true
                        } label: {
                            Label("Get All-Access", systemImage: "crown")
                        }
                    }
                    LabeledContent("Unlocked items", value: "\(store.ownedProductIDs.count)")
                    Button("Restore purchases") { Task { await store.restore() } }
                }

                adminSection

                #if DEBUG
                Section {
                    Toggle("Unlock everything (testing)", isOn: $store.debugUnlockAll)
                    Toggle("Use demo content instead of CloudKit", isOn: $useDemoContent)
                    if admin.status == .notApproved {
                        Button("Make this account the first admin") {
                            Task {
                                do { try await admin.bootstrapSelfAsAdmin() } catch { adminError = error.localizedDescription }
                            }
                        }
                    }
                } header: {
                    Text("Developer")
                } footer: {
                    Text("Debug builds only. Demo content takes effect after relaunching. “First admin” only works in the CloudKit development environment before security roles are locked down.")
                }
                #endif

                Section {
                    Button("Reset all study progress", role: .destructive) { confirmReset = true }
                }

                Section("About") {
                    LabeledContent("App", value: "CofioLearn")
                    LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")
                    Text("“Cofio” means “remember” in Welsh. Made for GCSE students in Wales and beyond.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            .errorAlert($adminError)
            .navigationTitle("Account")
            .manageSubscriptionsSheet(isPresented: $showManageSubscription)
            .sheet(isPresented: $showAllAccess) { AllAccessView() }
            .confirmationDialog("Reset all progress?", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("Reset", role: .destructive, action: resetProgress)
            } message: {
                Text("This clears studied, starred and mastered cards, your streak and mock exam history. Purchases are not affected.")
            }
        }
    }

    @ViewBuilder
    private var adminSection: some View {
        Section {
            switch admin.status {
            case .checking:
                LabeledContent("iCloud") { ProgressView() }
            case .noICloudAccount:
                Label("Sign in to iCloud in Settings to sync content and request admin access.", systemImage: "icloud.slash")
                    .foregroundStyle(.secondary)
            case .approved:
                Label("You're an approved admin", systemImage: "checkmark.shield.fill")
                    .foregroundStyle(Theme.success)
            case .notApproved:
                Text("Admins manage subjects, sets and cards. To request access, send your Account ID to an existing admin.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            case .error(let message):
                Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(.secondary)
            }
            if let id = admin.userRecordName {
                LabeledContent("Account ID") {
                    Text(id).font(.caption.monospaced()).textSelection(.enabled).lineLimit(1).truncationMode(.middle)
                }
                if admin.status == .notApproved {
                    ShareLink("Send Account ID", item: "Please approve my CofioLearn admin access. Account ID: \(id)")
                }
            }
            Button("Check again") { Task { await admin.refresh() } }
        } header: {
            Text("Admin access")
        }
    }

    private func resetProgress() {
        try? modelContext.delete(model: SetProgress.self)
        try? modelContext.delete(model: MockExamRecord.self)
        profile.reset()
    }
}
