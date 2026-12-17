import SwiftUI

/// Approve or revoke admin accounts.
struct AdminAccountsView: View {
    @Environment(AdminService.self) private var admin

    @State private var newID = ""
    @State private var newName = ""
    @State private var working = false
    @State private var error: String?
    @State private var toRevoke: AdminAccount?

    var body: some View {
        Form {
            Section {
                ForEach(admin.admins) { account in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(account.displayName.isEmpty ? "Admin" : account.displayName).font(.headline)
                            if account.userRecordName == admin.userRecordName { Chip(text: "You", tint: Theme.brand) }
                        }
                        Text(account.userRecordName).font(.caption.monospaced()).foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                    .swipeActions {
                        if account.userRecordName != admin.userRecordName {
                            Button("Revoke", systemImage: "person.badge.minus", role: .destructive) { toRevoke = account }
                        }
                    }
                    .contextMenu {
                        if account.userRecordName != admin.userRecordName {
                            Button("Revoke admin access", systemImage: "person.badge.minus", role: .destructive) { toRevoke = account }
                        }
                    }
                }
            } header: {
                Text("Approved admins")
            }

            Section {
                TextField("Account ID (from their Account tab)", text: $newID)
                    .font(.body.monospaced())
                    .autocorrectionDisabled()
                TextField("Name (for your reference)", text: $newName)
                Button("Approve as admin", systemImage: "person.badge.shield.checkmark") {
                    run {
                        try await admin.approve(userRecordName: newID, displayName: newName)
                        newID = ""
                        newName = ""
                    }
                }
                .disabled(newID.trimmingCharacters(in: .whitespaces).isEmpty || working)
            } header: {
                Text("Approve a new admin")
            } footer: {
                Text("The person finds their Account ID in Account › Admin access. After approving here, also add that ID to the “Admin” security role in the CloudKit Console, which is what lets them save changes.")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Admin accounts")
        .disabled(working)
        .task { run { try await admin.loadAdmins() } }
        .refreshable { try? await admin.loadAdmins() }
        .confirmationDialog("Revoke admin access?", isPresented: Binding(get: { toRevoke != nil }, set: { if !$0 { toRevoke = nil } }),
                            titleVisibility: .visible, presenting: toRevoke) { account in
            Button("Revoke \(account.displayName.isEmpty ? "this admin" : account.displayName)", role: .destructive) {
                run { try await admin.revoke(account) }
            }
        } message: { _ in
            Text("Also remove them from the “Admin” security role in the CloudKit Console.")
        }
        .errorAlert($error)
    }

    private func run(_ work: @escaping () async throws -> Void) {
        Task {
            working = true
            defer { working = false }
            do { try await work() } catch { self.error = error.localizedDescription }
        }
    }
}
