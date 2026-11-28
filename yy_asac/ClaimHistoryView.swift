import SwiftUI

struct ClaimHistoryView: View {
    @EnvironmentObject private var store: FoundItStore

    private var historicalItems: [FoundItem] {
        store.items.sorted { $0.createdAt > $1.createdAt }
    }

    var body: some View {
        List {
            if historicalItems.isEmpty {
                ContentUnavailableView(
                    "No previous records",
                    systemImage: "clock.arrow.circlepath"
                )
            } else {
                ForEach(historicalItems) { item in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(item.name)
                            .font(.headline)
                        Text("\(item.kind.rawValue) • \(item.status.rawValue) • \(item.createdAt.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        if let claims = item.claimSubmissions, !claims.isEmpty {
                            ForEach(claims) { claim in
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack {
                                        Text(claim.claimantName)
                                            .font(.subheadline.weight(.semibold))
                                        Spacer()
                                        StatusBadge(title: claim.status.rawValue, color: claim.status.badgeColor)
                                    }
                                    Text("Answer: \(claim.answer)")
                                    Text("Submitted \(claim.submittedAt.formatted(date: .abbreviated, time: .shortened))")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.top, 4)
                            }
                        } else {
                            Text("No claim submissions")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .navigationTitle("Previous records")
    }
}
