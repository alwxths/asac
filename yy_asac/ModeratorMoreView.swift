import SwiftUI

enum ModeratorMoreDestination: Hashable {
    case history
    case handover
}

struct ModeratorMoreView: View {
    @EnvironmentObject private var store: FoundItStore
    @Binding var path: [ModeratorMoreDestination]

    private var pendingClaimCount: Int {
        store.items.reduce(0) { count, item in
            count + (item.claimSubmissions ?? []).filter { $0.status == .pending }.count
        }
    }

    private var verifiedHandoverCount: Int {
        store.items.filter { $0.status == .moderatorVerified }.count
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    VStack(alignment: .leading, spacing: 8) {
                        Image(systemName: "person.badge.key.fill")
                            .font(.system(size: 30, weight: .semibold))
                            .foregroundStyle(.white)
                        Text("Moderator workspace")
                            .font(.title2.bold())
                            .foregroundStyle(.white)
                        Text("Records and handover tools")
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.82))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(22)
                    .background(
                        LinearGradient(
                            colors: [.indigo, .purple],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        in: RoundedRectangle(cornerRadius: 22)
                    )

                    HStack(spacing: 12) {
                        summaryCard(title: "Pending claims", value: pendingClaimCount, color: .orange, icon: "clock")
                        summaryCard(title: "Ready for handover", value: verifiedHandoverCount, color: .green, icon: "checkmark.seal")
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        Text("Tools")
                            .font(.headline)
                        NavigationLink(value: ModeratorMoreDestination.history) {
                            moreCard(
                                title: "Previous records",
                                subtitle: "Review past reports and claim decisions.",
                                icon: "clock.arrow.circlepath",
                                color: .purple
                            )
                        }
                        .buttonStyle(.plain)

                        NavigationLink(value: ModeratorMoreDestination.handover) {
                            moreCard(
                                title: "Handover",
                                subtitle: "Generate or scan a QR after identity verification.",
                                icon: "qrcode",
                                color: .teal
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding()
            }
            .background(Color(uiColor: .secondarySystemGroupedBackground))
            .navigationTitle("More")
            .navigationDestination(for: ModeratorMoreDestination.self) { destination in
                switch destination {
                case .history:
                    ClaimHistoryView()
                case .handover:
                    HandoverView()
                }
            }
        }
    }

    private func summaryCard(title: String, value: Int, color: Color, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(color)
            Text("\(value)")
                .font(.title.bold())
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.background, in: RoundedRectangle(cornerRadius: 18))
    }

    private func moreCard(title: String, subtitle: String, icon: String, color: Color) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundStyle(color)
                .frame(width: 48, height: 48)
                .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline).foregroundStyle(.primary)
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption.bold())
                .foregroundStyle(.tertiary)
        }
        .padding(16)
        .background(.background, in: RoundedRectangle(cornerRadius: 18))
        .overlay {
            RoundedRectangle(cornerRadius: 18)
                .stroke(.quaternary, lineWidth: 1)
        }
    }
}
