import SwiftUI
import SwiftData

/// Everything stored for one mock exam.
struct MockExamPayload: Codable {
    var paper: MockPaper
    var answers: [String]
    var grades: [QuestionGrade?]
    var minutes: Int?

    static func decode(_ data: Data) -> MockExamPayload? {
        try? JSONDecoder().decode(MockExamPayload.self, from: data)
    }

    func encoded() -> Data { (try? JSONEncoder().encode(self)) ?? Data() }
}

// MARK: - Setup

struct MockExamSetupView: View {
    @Environment(ContentStore.self) private var content
    @Environment(\.modelContext) private var modelContext
    @Environment(\.contentLanguage) private var language
    @Query(sort: \MockExamRecord.createdAt, order: .reverse) private var exams: [MockExamRecord]

    @State private var subjectID: String?
    @State private var selectedSets: Set<String> = []
    @State private var tier = "Higher"
    @State private var timed = true
    @State private var minutes = 45
    @State private var isGenerating = false
    @State private var error: String?
    @State private var activeExam: MockExamRecord?

    private var subject: Subject? { subjectID.flatMap { content.subject($0) } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Cofio writes a fresh exam-style paper from your flashcards, times you, then marks every answer.")
                    .foregroundStyle(.secondary)

                VStack(alignment: .leading, spacing: 12) {
                    Picker("Subject", selection: $subjectID) {
                        Text("Choose a subject").tag(String?.none)
                        ForEach(content.subjects) { Text($0.name(language)).tag(Optional($0.id)) }
                    }
                    .onChange(of: subjectID) {
                        selectedSets = Set(subject.map { content.sets(in: $0).map(\.id) } ?? [])
                    }

                    if let subject {
                        Text("Topics").font(.subheadline.weight(.semibold))
                        ForEach(content.sets(in: subject)) { set in
                            Toggle(isOn: Binding(
                                get: { selectedSets.contains(set.id) },
                                set: { on in if on { selectedSets.insert(set.id) } else { selectedSets.remove(set.id) } }
                            )) {
                                Text(set.name(language))
                            }
                        }
                    }
                }
                .surface()

                VStack(alignment: .leading, spacing: 12) {
                    Picker("Tier", selection: $tier) {
                        Text("Higher").tag("Higher")
                        Text("Foundation").tag("Foundation")
                    }
                    .pickerStyle(.segmented)
                    Toggle("Timed exam", isOn: $timed.animation())
                    if timed {
                        Picker("Duration", selection: $minutes) {
                            ForEach([15, 30, 45, 60, 90], id: \.self) { Text("\($0) min").tag($0) }
                        }
                        .pickerStyle(.segmented)
                    }
                }
                .surface()

                Button {
                    Task { await generate() }
                } label: {
                    Group {
                        if isGenerating {
                            HStack { ProgressView(); Text("Writing your paper…") }
                        } else {
                            Label("Start exam", systemImage: "graduationcap.fill")
                        }
                    }
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 36)
                }
                .buttonStyle(.glassProminent)
                .disabled(isGenerating || selectedSets.isEmpty)

                if let error {
                    Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Theme.danger)
                }

                if !exams.isEmpty {
                    SectionHeader(title: "Past papers")
                    ForEach(exams) { exam in
                        Button { activeExam = exam } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(exam.title).font(.headline)
                                    Text("\(exam.tier) · \(exam.createdAt.formatted(date: .abbreviated, time: .shortened))")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if exam.completed {
                                    Text("\(exam.scoreAwarded)/\(exam.scoreTotal)").font(.headline).monospacedDigit()
                                } else {
                                    Chip(text: "Resume", tint: Theme.brand)
                                }
                            }
                            .padding(14)
                            .background(.background.secondary, in: .rect(cornerRadius: 16))
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button("Delete", systemImage: "trash", role: .destructive) { modelContext.delete(exam) }
                        }
                    }
                }
            }
            .padding()
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .navigationDestination(item: $activeExam) { MockExamRoomView(record: $0) }
    }

    private func generate() async {
        guard let subject else { return }
        isGenerating = true
        error = nil
        defer { isGenerating = false }
        let cards = content.sets(in: subject)
            .filter { selectedSets.contains($0.id) }
            .flatMap { content.cards(in: $0) }
            .shuffled()
        do {
            let grounding = await AIService.grounding(from: cards, language: language, limit: 24)
            let paper = try await AIService.generatePaper(subjectName: subject.name.en, tier: tier,
                                                          minutes: timed ? minutes : nil, flashcards: grounding)
            let payload = MockExamPayload(paper: paper, answers: Array(repeating: "", count: paper.questions.count),
                                          grades: Array(repeating: nil, count: paper.questions.count),
                                          minutes: timed ? minutes : nil)
            let record = MockExamRecord(subjectID: subject.id, title: paper.title, tier: tier,
                                        scoreTotal: paper.totalMarks, payload: payload.encoded())
            modelContext.insert(record)
            activeExam = record
        } catch {
            self.error = "Couldn't create the paper. \(error.localizedDescription)"
        }
    }
}

// MARK: - Exam room

struct MockExamRoomView: View {
    @Bindable var record: MockExamRecord

    @State private var payload: MockExamPayload?
    @State private var isMarking = false
    @State private var markingIndex = 0
    @State private var confirmSubmit = false
    @FocusState private var focusedQuestion: Int?

    var body: some View {
        ScrollView {
            if let payload {
                VStack(alignment: .leading, spacing: 18) {
                    header(payload)
                    ForEach(payload.paper.questions.indices, id: \.self) { i in
                        questionCard(i, payload)
                    }
                    if !record.completed {
                        Button {
                            confirmSubmit = true
                        } label: {
                            Group {
                                if isMarking {
                                    HStack { ProgressView(); Text("Marking question \(markingIndex + 1) of \(payload.paper.questions.count)…") }
                                } else {
                                    Label("Submit for marking", systemImage: "paperplane.fill")
                                }
                            }
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 36)
                        }
                        .buttonStyle(.glassProminent)
                        .disabled(isMarking)
                    }
                }
                .padding()
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
            } else {
                ContentUnavailableView("Couldn't open this paper", systemImage: "doc.questionmark")
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(record.title)
        .inlineNavigationTitle()
        .toolbar {
            if let minutes = payload?.minutes, !record.completed {
                ToolbarItem(placement: .primaryAction) { timer(minutes: minutes) }
            }
        }
        .confirmationDialog("Submit your paper?", isPresented: $confirmSubmit) {
            Button("Submit") { Task { await submit() } }
        } message: {
            Text("You won't be able to change your answers after submitting.")
        }
        .onAppear { payload = MockExamPayload.decode(record.payload) }
        .onDisappear(perform: save)
    }

    private func header(_ payload: MockExamPayload) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(record.title).font(.title2.bold())
            HStack {
                Chip(text: "\(record.tier) tier", tint: Theme.brand)
                Chip(text: "\(payload.paper.totalMarks) marks", tint: .secondary)
                if let m = payload.minutes { Chip(text: "\(m) minutes", systemImage: "timer", tint: .secondary) }
            }
            if record.completed {
                HStack(spacing: 16) {
                    ProgressRing(progress: record.percentage, lineWidth: 9, tint: Theme.success) {
                        Text(record.percentage, format: .percent.precision(.fractionLength(0))).font(.headline)
                    }
                    .frame(width: 72, height: 72)
                    VStack(alignment: .leading) {
                        Text("\(record.scoreAwarded) / \(record.scoreTotal)").font(.title.bold()).monospacedDigit()
                        Text("Review the model answers below to close the gaps.").font(.callout).foregroundStyle(.secondary)
                    }
                }
                .padding(.top, 6)
            }
        }
    }

    private func questionCard(_ i: Int, _ payload: MockExamPayload) -> some View {
        let q = payload.paper.questions[i]
        let grade = payload.grades.indices.contains(i) ? payload.grades[i] : nil
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(i + 1).").font(.headline).foregroundStyle(Theme.brand)
                Text(q.question).font(.body.weight(.medium))
                Spacer()
                Text("[\(q.marks)]").font(.subheadline.bold()).foregroundStyle(.secondary)
            }
            if record.completed {
                Text(payload.answers[i].isEmpty ? "No answer" : payload.answers[i])
                    .foregroundStyle(.secondary)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.background, in: .rect(cornerRadius: 10))
                if let grade {
                    Label("\(grade.marksAwarded)/\(q.marks) — \(grade.feedback)",
                          systemImage: grade.marksAwarded == q.marks ? "checkmark.circle.fill" : "info.circle.fill")
                        .font(.callout)
                        .foregroundStyle(grade.marksAwarded == q.marks ? Theme.success : Theme.streak)
                }
                DisclosureGroup("Model answer & mark scheme") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(q.modelAnswer)
                        Text(q.markScheme).font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(.top, 6)
                }
                .font(.callout)
            } else {
                TextField("Your answer", text: Binding(
                    get: { self.payload?.answers[i] ?? "" },
                    set: { self.payload?.answers[i] = $0 }
                ), axis: .vertical)
                .lineLimit(q.marks > 2 ? 4...12 : 2...6)
                .textFieldStyle(.roundedBorder)
                .focused($focusedQuestion, equals: i)
            }
        }
        .surface()
    }

    private func timer(minutes: Int) -> some View {
        let end = record.createdAt.addingTimeInterval(TimeInterval(minutes * 60))
        return TimelineView(.periodic(from: .now, by: 1)) { context in
            let remaining = max(0, Int(end.timeIntervalSince(context.date)))
            Label("\(remaining / 60):\(String(format: "%02d", remaining % 60))", systemImage: "timer")
                .monospacedDigit()
                .foregroundStyle(remaining < 300 ? Theme.danger : .primary)
                .onChange(of: remaining == 0) { _, expired in
                    if expired && !record.completed && !isMarking { Task { await submit() } }
                }
        }
    }

    private func save() {
        if let payload { record.payload = payload.encoded() }
    }

    private func submit() async {
        guard var current = payload, !isMarking else { return }
        focusedQuestion = nil
        isMarking = true
        defer { isMarking = false }
        var total = 0
        for (i, question) in current.paper.questions.enumerated() {
            markingIndex = i
            let grade = (try? await AIService.grade(question: question, answer: current.answers[i]))
                ?? QuestionGrade(marksAwarded: 0, feedback: "Couldn't mark this answer automatically — compare it with the model answer.")
            current.grades[i] = grade
            total += grade.marksAwarded
        }
        withAnimation {
            payload = current
            record.scoreAwarded = total
            record.completed = true
        }
        save()
    }
}
