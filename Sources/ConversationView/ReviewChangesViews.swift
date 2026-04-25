import SwiftUI

public struct ReviewChangesSheet: View {
    private let changes: [ConversationFileChange]
    private let actions: ConversationViewActions

    public init(changes: [ConversationFileChange], actions: ConversationViewActions = ConversationViewActions()) {
        self.changes = changes
        self.actions = actions
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Review Changes")
                .font(.title3.weight(.semibold))

            if changes.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "doc.text.magnifyingglass")
                        .font(.system(size: 32))
                        .foregroundStyle(.secondary)
                    Text("No changes to review")
                        .font(.headline)
                    Text("Run a turn that produces file changes, then review here.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ChangesList(changes: changes, lineLimit: nil)
            }

            HStack {
                Button("Revert", action: actions.revertReviewChanges)
                    .buttonStyle(.bordered)
                    .disabled(changes.isEmpty)
                Button("Accept", action: actions.acceptReviewChanges)
                    .buttonStyle(.borderedProminent)
                    .disabled(changes.isEmpty)
                Spacer()
                Button("Close", action: actions.closeReviewChanges)
                    .buttonStyle(.bordered)
            }
        }
        .padding(18)
        .frame(minWidth: 760, minHeight: 480)
    }
}

public struct ModChangesReviewSheet: View {
    private let review: ConversationModReview
    private let isDecisionInProgress: Bool
    private let actions: ConversationViewActions

    public init(
        review: ConversationModReview,
        isDecisionInProgress: Bool = false,
        actions: ConversationViewActions = ConversationViewActions()
    ) {
        self.review = review
        self.isDecisionInProgress = isDecisionInProgress
        self.actions = actions
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Review Mod Changes")
                .font(.title3.weight(.semibold))
            Text(review.reason)
                .font(.subheadline)
                .foregroundStyle(.secondary)

            Text("Changed files")
                .font(.headline)

            ChangesList(changes: review.changes, lineLimit: 12)

            if !review.canRevert {
                Text("Revert is unavailable because a snapshot could not be captured for this turn.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack {
                Button("Revert Mod Changes") {
                    actions.revertModReview(review)
                }
                .buttonStyle(.bordered)
                .disabled(!review.canRevert || isDecisionInProgress)

                Button("Accept Changes") {
                    actions.acceptModReview(review)
                }
                .buttonStyle(.borderedProminent)
                .disabled(isDecisionInProgress)

                Spacer()

                Button("Open Skills & Extensions", action: actions.openSkillsAndExtensions)
                    .buttonStyle(.bordered)
            }
        }
        .padding(18)
        .frame(minWidth: 760, minHeight: 560)
    }
}

private struct ChangesList: View {
    let changes: [ConversationFileChange]
    let lineLimit: Int?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                ForEach(changes) { change in
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(change.kind): \(change.path)")
                            .font(.callout.weight(.semibold))
                            .textSelection(.enabled)

                        if let diff = change.diff?.trimmingCharacters(in: .whitespacesAndNewlines), !diff.isEmpty {
                            Text(diff)
                                .font(.system(.caption, design: .monospaced))
                                .textSelection(.enabled)
                                .lineLimit(lineLimit)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(8)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(Color.primary.opacity(0.035))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .strokeBorder(Color.primary.opacity(0.06))
                                )
                        } else {
                            Text("No diff available.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.primary.opacity(0.025))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.06))
                    )
                }
            }
        }
    }
}
