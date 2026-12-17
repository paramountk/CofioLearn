import SwiftUI

/// AI study tools (All-Access perk): Answer Builder and Mock Exams.
struct ToolsView: View {
    @Environment(StoreManager.self) private var store
    @AppStorage("aiDisclaimerAccepted") private var accepted = false

    enum Tool: String, CaseIterable, Identifiable {
        case answerBuilder = "Answer Builder"
        case mockExams = "Mock Exams"
        var id: String { rawValue }
        var icon: String { self == .answerBuilder ? "wand.and.stars" : "graduationcap.fill" }
    }

    @State private var tool: Tool = .answerBuilder
    @State private var showAllAccess = false

    var body: some View {
        NavigationStack {
            Group {
                if !store.hasAllAccess {
                    locked
                } else if case .unavailable(let message) = AIStatus.current {
                    AIUnavailableView(message: message)
                } else if !accepted {
                    disclaimer
                } else {
                    switch tool {
                    case .answerBuilder: AnswerBuilderView()
                    case .mockExams: MockExamSetupView()
                    }
                }
            }
            .navigationTitle("Tools")
            .toolbar {
                if store.hasAllAccess && accepted {
                    ToolbarItem(placement: .principal) {
                        Picker("Tool", selection: $tool) {
                            ForEach(Tool.allCases) { Label($0.rawValue, systemImage: $0.icon).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .frame(maxWidth: 320)
                    }
                }
            }
        }
        .sheet(isPresented: $showAllAccess) { AllAccessView() }
    }

    private var locked: some View {
        ContentUnavailableView {
            Label("AI study tools", systemImage: "wand.and.stars")
        } description: {
            Text("Get your answers marked like a real examiner, and sit unlimited mock exams built from your flashcards. Included with All-Access.")
        } actions: {
            Button("See All-Access") { showAllAccess = true }
                .buttonStyle(.glassProminent)
        }
    }

    private var disclaimer: some View {
        VStack(spacing: 18) {
            Image(systemName: "exclamationmark.shield.fill")
                .font(.system(size: 48))
                .foregroundStyle(Theme.streak)
            Text("Before you start").font(.title2.bold())
            Text("These tools use Apple Intelligence on your device. AI marking is a revision aid, not an official grade — it can make mistakes. Always check feedback against your mark schemes and ask your teacher if unsure.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Button("I understand") { withAnimation { accepted = true } }
                .buttonStyle(.glassProminent)
        }
        .padding(32)
        .frame(maxWidth: 520)
    }
}

// MARK: - Answer Builder

struct AnswerBuilderView: View {
    @Environment(ContentStore.self) private var content
    @Environment(\.contentLanguage) private var language

    @State private var subjectID: String?
    @State private var setID: String?
    @State private var question = ""
    @State private var answer = ""
    @State private var marks: Int = 0
    @State private var isWorking = false
    @State private var result: MarkResult?
    @State private var error: String?

    private var groundingCards: [Flashcard] {
        if let setID, let set = content.set(setID) { return content.cards(in: set) }
        if let subjectID, let subject = content.subject(subjectID) {
            return content.sets(in: subject).flatMap { content.cards(in: $0) }
        }
        return []
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Paste an exam question and your answer. Cofio marks it like an examiner — grounded in your flashcards — then shows exactly what to change.")
                    .foregroundStyle(.secondary)

                groundingPicker

                VStack(alignment: .leading, spacing: 8) {
                    Text("Question").font(.headline)
                    TextField("e.g. Explain why the rate of photosynthesis falls at high temperatures.", text: $question, axis: .vertical)
                        .lineLimit(2...6)
                        .textFieldStyle(.roundedBorder)
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("Your answer").font(.headline)
                    TextField("Write your answer here…", text: $answer, axis: .vertical)
                        .lineLimit(5...14)
                        .textFieldStyle(.roundedBorder)
                }
                Stepper(value: $marks, in: 0...20) {
                    Text(marks == 0 ? "Marks: let Cofio estimate" : "Marks available: \(marks)")
                }

                Button {
                    Task { await build() }
                } label: {
                    Group {
                        if isWorking {
                            HStack { ProgressView(); Text("Marking…") }
                        } else {
                            Label("Mark my answer", systemImage: "wand.and.stars")
                        }
                    }
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 36)
                }
                .buttonStyle(.glassProminent)
                .disabled(isWorking || question.isEmpty || answer.isEmpty)

                if let error {
                    Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Theme.danger)
                }
                if let result {
                    MarkResultView(result: result, grounded: !groundingCards.isEmpty)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .padding()
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private var groundingPicker: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Ground the marking in your flashcards", systemImage: "books.vertical.fill")
                .font(.subheadline.weight(.semibold))
            Picker("Subject", selection: $subjectID) {
                Text("No flashcards (general knowledge)").tag(String?.none)
                ForEach(content.subjects) { Text($0.name(language)).tag(Optional($0.id)) }
            }
            .onChange(of: subjectID) { setID = nil }
            if let subjectID, let subject = content.subject(subjectID) {
                Picker("Set", selection: $setID) {
                    Text("All sets in \(subject.name(language))").tag(String?.none)
                    ForEach(content.sets(in: subject)) { Text($0.name(language)).tag(Optional($0.id)) }
                }
            }
            if groundingCards.isEmpty {
                Label("Without flashcards the marking may be less reliable.", systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(Theme.streak)
            } else {
                Label("Using \(min(groundingCards.count, 14)) flashcards as the mark scheme.", systemImage: "checkmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(Theme.success)
            }
        }
        .surface()
    }

    private func build() async {
        isWorking = true
        error = nil
        defer { isWorking = false }
        do {
            let grounding = await AIService.grounding(from: groundingCards, language: language)
            let marked = try await AIService.markAnswer(question: question, answer: answer,
                                                        marks: marks > 0 ? marks : nil, flashcards: grounding)
            withAnimation(.spring) { result = marked }
        } catch {
            self.error = "Couldn't mark your answer. \(error.localizedDescription)"
        }
    }
}

/// Score, feedback and tracked-changes corrected answer.
struct MarkResultView: View {
    var result: MarkResult
    var grounded: Bool

    private var fraction: Double {
        result.marksTotal > 0 ? Double(result.marksAwarded) / Double(result.marksTotal) : 0
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 18) {
                ProgressRing(progress: fraction, lineWidth: 10, tint: .white) {
                    Text("\(result.marksAwarded)/\(result.marksTotal)")
                        .font(.title3.bold())
                        .monospacedDigit()
                }
                .frame(width: 84, height: 84)
                VStack(alignment: .leading, spacing: 6) {
                    Chip(text: grounded ? "Grounded in your flashcards" : "General knowledge",
                         systemImage: grounded ? "checkmark.seal.fill" : "exclamationmark.triangle.fill", tint: .white)
                    Text(result.markNotes).font(.callout)
                }
            }
            .foregroundStyle(.white)
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.heroGradient, in: .rect(cornerRadius: Theme.cardRadius))

            feedbackList("What went well", result.whatWentWell, "hand.thumbsup.fill", Theme.success)
            feedbackList("Even better if", result.evenBetterIf, "arrow.up.forward.circle.fill", Theme.streak)

            VStack(alignment: .leading, spacing: 10) {
                Label("Corrected answer", systemImage: "pencil.and.list.clipboard").font(.headline)
                Text(correctedText).font(.body).lineSpacing(4)
                HStack(spacing: 16) {
                    Text("**Red**: add this").foregroundStyle(Theme.danger)
                    Text("~~Strikethrough~~: remove").foregroundStyle(.secondary)
                }
                .font(.caption)
            }
            .surface()
        }
    }

    private var correctedText: AttributedString {
        var output = AttributedString()
        for segment in result.correctedAnswer {
            var piece = AttributedString(segment.text)
            switch segment.kind {
            case .add:
                piece.foregroundColor = Theme.danger
                piece.font = .body.weight(.semibold)
            case .remove:
                piece.strikethroughStyle = .single
                piece.foregroundColor = .secondary
            case .keep:
                break
            }
            if !output.characters.isEmpty, output.characters.last != " ", segment.text.first != " " {
                output += AttributedString(" ")
            }
            output += piece
        }
        return output
    }

    private func feedbackList(_ title: LocalizedStringKey, _ items: [String], _ icon: String, _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: icon).font(.headline).foregroundStyle(tint)
            ForEach(items, id: \.self) { item in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Circle().fill(tint).frame(width: 6, height: 6)
                    Text(item)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(tint.opacity(0.08), in: .rect(cornerRadius: Theme.cardRadius))
    }
}
