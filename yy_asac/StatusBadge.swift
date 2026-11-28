import SwiftUI

struct StatusBadge: View {
    let title: String
    let color: Color

    var body: some View {
        Label(title, systemImage: "circle.fill")
            .font(.caption.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(color.opacity(0.12), in: Capsule())
            .accessibilityElement(children: .combine)
    }
}

extension ClaimSubmissionStatus {
    var badgeColor: Color {
        switch self {
        case .pending: .orange
        case .approved: .green
        case .rejected: .red
        }
    }
}

extension ItemStatus {
    var badgeColor: Color {
        switch self {
        case .open: .blue
        case .claimPending: .orange
        case .claimApproved, .moderatorVerified: .green
        case .returned: .mint
        case .archived: .gray
        }
    }
}
