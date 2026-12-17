import SwiftUI

enum AdminRoute: Hashable {
    case subject(String)
    case set(String)
    case admins
}

/// Admin home. Only reachable when `AdminService.isApproved`.
struct AdminView: View {
    @Environment(ContentStore.self) private var content
    @Environment(AdminService.self) private var admin

    @State private var newSubject: Subject?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if content.subjects.isEmpty {
                        Text("No subjects yet. Add your first subject to get started.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(content.sortedSubjects) { subject in
                        NavigationLink(value: AdminRoute.subject(subject.id)) {
                            HStack(spacing: 12) {
                                CardThumbnail(card: content.coverCard(for: subject), accent: subject.color)
                                    .frame(width: 72)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(subject.name.en).font(.headline)
                                    Text("\(subject.examBoard) · \(content.sets(in: subject, includeUnpublished: true).count) sets · \(formatGBP(subject.price))")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                } header: {
                    Text("Subjects")
                }

                Section {
                    NavigationLink(value: AdminRoute.admins) {
                        Label("Admin accounts", systemImage: "person.badge.shield.checkmark")
                    }
                    if let updated = content.lastUpdated {
                        LabeledContent("Last synced", value: updated.formatted(date: .omitted, time: .shortened))
                    }
                }
            }
            .navigationTitle("Admin")
            .refreshable { await content.load() }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("New subject", systemImage: "plus") {
                        newSubject = Subject(id: AdminService.newID("subj"), name: "", examBoard: "WJEC",
                                             order: content.subjects.count)
                    }
                }
            }
            .sheet(item: $newSubject) { SubjectEditor(subject: $0, isNew: true) }
            .navigationDestination(for: AdminRoute.self) { route in
                switch route {
                case .subject(let id): AdminSubjectView(subjectID: id)
                case .set(let id): AdminSetView(setID: id)
                case .admins: AdminAccountsView()
                }
            }
        }
    }
}

// MARK: - Subject

struct AdminSubjectView: View {
    @Environment(ContentStore.self) private var content
    @Environment(AdminService.self) private var admin
    @Environment(\.dismiss) private var dismiss
    var subjectID: String

    @State private var editingSubject: Subject?
    @State private var editingFolder: (folder: Folder, isNew: Bool)?
    @State private var editingSet: (set: FlashcardSet, isNew: Bool)?
    @State private var confirmDeleteSubject = false
    @State private var folderToDelete: Folder?
    @State private var setToDelete: FlashcardSet?
    @State private var working = false
    @State private var error: String?

    var body: some View {
        if let subject = content.subject(subjectID) {
            list(subject)
        } else {
            ContentUnavailableView("Subject deleted", systemImage: "trash")
        }
    }

    private func list(_ subject: Subject) -> some View {
        List {
            Section {
                HStack(spacing: 14) {
                    CardThumbnail(card: content.coverCard(for: subject), accent: subject.color).frame(width: 110)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(subject.name.en).font(.title3.bold())
                        Text("\(subject.examBoard) · \(subject.level)").foregroundStyle(.secondary)
                        Text("Subject price: \(formatGBP(subject.price))").font(.subheadline)
                    }
                }
                Button("Edit subject", systemImage: "pencil") { editingSubject = subject }
            }

            Section {
                ForEach(content.folders(in: subject)) { folder in
                    HStack {
                        Label(folder.name.en, systemImage: folder.symbol)
                        Spacer()
                        Text("\(content.sets(in: subject, folder: folder, includeUnpublished: true).count) sets · \(formatGBP(folder.price))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .contentShape(.rect)
                    .onTapGesture { editingFolder = (folder, false) }
                    .contextMenu {
                        Button("Edit", systemImage: "pencil") { editingFolder = (folder, false) }
                        Button("Delete folder", systemImage: "trash", role: .destructive) { folderToDelete = folder }
                    }
                    .swipeActions {
                        Button("Delete", systemImage: "trash", role: .destructive) { folderToDelete = folder }
                    }
                }
                Button("New folder", systemImage: "folder.badge.plus") {
                    editingFolder = (Folder(id: AdminService.newID("fold"), subjectID: subject.id, name: "",
                                            order: content.folders(in: subject).count), true)
                }
            } header: {
                Text("Folders")
            } footer: {
                Text("Optional. Folders group sets and can be bought as a bundle.")
            }

            ForEach(setGroups(subject), id: \.title) { group in
                Section(group.title) {
                    ForEach(group.sets) { set in
                        NavigationLink(value: AdminRoute.set(set.id)) {
                            HStack(spacing: 12) {
                                CardThumbnail(card: content.coverCard(for: set), accent: subject.color).frame(width: 64)
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack {
                                        Text(set.name.en).font(.headline)
                                        if !set.published { Chip(text: "Hidden", tint: .orange) }
                                    }
                                    Text("\(content.cardCount(for: set)) cards · \(formatGBP(set.price))")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .swipeActions {
                            Button("Delete", systemImage: "trash", role: .destructive) { setToDelete = set }
                        }
                    }
                }
            }

            Section {
                Button("New set", systemImage: "rectangle.stack.badge.plus") {
                    editingSet = (FlashcardSet(id: AdminService.newID("set"), subjectID: subject.id, folderID: nil, name: "",
                                               order: content.sets(in: subject, includeUnpublished: true).count), true)
                }
                Button("Delete subject", systemImage: "trash", role: .destructive) { confirmDeleteSubject = true }
            }
        }
        .navigationTitle(subject.name.en)
        .disabled(working)
        .overlay { if working { ProgressView().controlSize(.large) } }
        .sheet(item: $editingSubject) { SubjectEditor(subject: $0, isNew: false) }
        .sheet(isPresented: Binding(get: { editingFolder != nil }, set: { if !$0 { editingFolder = nil } })) {
            if let editingFolder { FolderEditor(folder: editingFolder.folder, isNew: editingFolder.isNew) }
        }
        .sheet(isPresented: Binding(get: { editingSet != nil }, set: { if !$0 { editingSet = nil } })) {
            if let editingSet { SetEditor(set: editingSet.set, isNew: editingSet.isNew) }
        }
        .confirmationDialog("Delete \(subject.name.en)?", isPresented: $confirmDeleteSubject, titleVisibility: .visible) {
            Button("Delete subject and all its cards", role: .destructive) {
                run { try await admin.delete(subject, in: content); dismiss() }
            }
        } message: {
            Text("This permanently deletes every folder, set and card in this subject for all students.")
        }
        .confirmationDialog("Delete folder?", isPresented: Binding(get: { folderToDelete != nil }, set: { if !$0 { folderToDelete = nil } }),
                            titleVisibility: .visible, presenting: folderToDelete) { folder in
            Button("Delete \(folder.name.en)", role: .destructive) { run { try await admin.delete(folder, in: content) } }
        } message: { _ in
            Text("Its sets are kept and moved to the top level of the subject.")
        }
        .confirmationDialog("Delete set?", isPresented: Binding(get: { setToDelete != nil }, set: { if !$0 { setToDelete = nil } }),
                            titleVisibility: .visible, presenting: setToDelete) { set in
            Button("Delete \(set.name.en) and its cards", role: .destructive) { run { try await admin.delete(set, in: content) } }
        }
        .errorAlert($error)
    }

    private struct SetGroup { var title: String; var sets: [FlashcardSet] }

    private func setGroups(_ subject: Subject) -> [SetGroup] {
        var groups = content.folders(in: subject).map {
            SetGroup(title: "Sets in \($0.name.en)", sets: content.sets(in: subject, folder: $0, includeUnpublished: true))
        }
        let loose = content.looseSets(in: subject, includeUnpublished: true)
        if !loose.isEmpty || groups.isEmpty { groups.append(SetGroup(title: "Sets", sets: loose)) }
        return groups.filter { !$0.sets.isEmpty || $0.title == "Sets" }
    }

    private func run(_ work: @escaping () async throws -> Void) {
        Task {
            working = true
            defer { working = false }
            do { try await work() } catch { self.error = error.localizedDescription }
        }
    }
}
