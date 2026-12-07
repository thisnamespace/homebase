import HomebaseCore
import SwiftUI

struct SkillsView: View {
    @Environment(AppModel.self) private var model

    private func skills(_ status: Skill.Status) -> [Skill] {
        model.vault.skills.filter { $0.status == status }
    }

    var body: some View {
        NavigationStack {
            List {
                if model.vault.skills.isEmpty {
                    ContentUnavailableView(
                        "No skills yet",
                        systemImage: "list.bullet.rectangle",
                        description: Text("Ask the brain to set one up, for example: \"Every Sunday at 6pm, check next week for clashes.\" It will appear here for you to approve."))
                }
                section("Waiting for approval", skills(.proposed))
                section("Running", skills(.approved))
                section("Paused", skills(.paused))
            }
            .navigationTitle("Skills")
        }
    }

    @ViewBuilder
    private func section(_ title: String, _ list: [Skill]) -> some View {
        if !list.isEmpty {
            Section(title) {
                ForEach(list) { skill in
                    SkillRow(skill: skill)
                        .swipeActions {
                            Button("Delete", role: .destructive) { model.deleteSkill(skill.id) }
                        }
                }
            }
        }
    }
}

struct SkillRow: View {
    @Environment(AppModel.self) private var model
    let skill: Skill
    @State private var output: String?

    private var problems: [String] { SkillBook.problems(with: skill.draft, policy: model.vault.policy) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(skill.draft.name).font(.headline)
            Text(skill.draft.instruction)
            Text(scheduleText).font(.footnote).foregroundStyle(.secondary)
            if !skill.draft.tools.isEmpty {
                Text("May propose: " + skill.draft.tools.map { ToolDescriptor.descriptor($0)?.summary ?? $0 }.joined(separator: ", "))
                    .font(.footnote).foregroundStyle(.secondary)
            }
            ForEach(problems, id: \.self) { problem in
                Label(problem, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(.orange)
            }
            HStack {
                switch skill.status {
                case .proposed, .paused:
                    Button("Approve") { model.setSkillStatus(skill.id, .approved) }
                        .buttonStyle(.borderedProminent)
                        .disabled(!problems.isEmpty)
                case .approved:
                    Button("Run now") { Task { output = await model.runNow(skill) } }
                        .buttonStyle(.bordered)
                    Button("Pause") { model.setSkillStatus(skill.id, .paused) }
                        .buttonStyle(.bordered)
                }
            }
            if let output {
                Text(output).font(.callout)
            }
        }
        .padding(.vertical, 4)
    }

    private var scheduleText: String {
        let s = skill.draft.schedule
        let time = String(format: "%02d:%02d", s.hour ?? 0, s.minute ?? 0)
        switch s.kind {
        case .manual: return "Runs when you tap Run now"
        case .daily: return "Every day at \(time)"
        case .weekly:
            let names = Calendar.current.weekdaySymbols
            let day = (1...7).contains(s.weekday ?? 0) ? names[(s.weekday ?? 1) - 1] : "?"
            return "Every \(day) at \(time)"
        }
    }
}
