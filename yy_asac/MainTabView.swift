import SwiftUI
import Combine

enum AppTab: Hashable {
    case home
    case noticeboard
    case report
    case matches
    case manage
    case more
    case history
    case handover
}

private struct ClaimUpdate: Identifiable {
    let item: FoundItem
    let claim: ClaimSubmission
    var id: UUID { claim.id }

    var message: String {
        switch claim.status {
        case .pending:
            return "Waiting for moderator review"
        case .rejected:
            return "Not approved — contact a moderator if you need more information"
        case .approved:
            switch item.status {
            case .moderatorVerified:
                return "Identity checked — follow the handover steps below"
            case .returned:
                return "Handover complete"
            default:
                return "Approved — in-person identity verification is still required"
            }
        }
    }
}

private struct ClaimAppealView: View {
    @EnvironmentObject private var store: FoundItStore
    let itemID: UUID
    let claimID: UUID
    let itemName: String

    @State private var message = ""
    @State private var submitted = false

    var body: some View {
        Form {
            Section("Request a second review") {
                Text("If you believe the rightful owner was not selected, explain what the moderator should check. Do not include passwords or sensitive personal information.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                TextEditor(text: $message)
                    .frame(minHeight: 120)
                    .accessibilityLabel("Reason for review")
            }

            Section {
                Button(submitted ? "Review request sent" : "Send review request") {
                    submitted = store.submitClaimAppeal(
                        itemID: itemID,
                        claimID: claimID,
                        message: message
                    )
                }
                .disabled(submitted || message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .navigationTitle("Review \(itemName)")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct OwnerHandoverPassView: View {
    @EnvironmentObject private var store: FoundItStore
    let itemID: UUID

    private var item: FoundItem? {
        store.items.first { $0.id == itemID }
    }

    private var passToken: String? {
        store.handoverPassToken(for: itemID)
    }

    private var qrPayload: String? {
        guard let item,
              let token = passToken else {
            return nil
        }
        let payload = HandoverPayload(
            type: "foundit-handover",
            itemID: itemID.uuidString,
            token: token,
            version: 1
        )
        guard let data = try? JSONEncoder().encode(payload) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    var body: some View {
        VStack(spacing: 18) {
            Text(item?.name ?? "Verified item")
                .font(.title2.bold())

            if let qrPayload, let image = QRCodeGenerator.generate(from: qrPayload) {
                Image(uiImage: image)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 260, height: 260)
                    .padding()
                    .background(.white, in: RoundedRectangle(cornerRadius: 16))

                Label("Moderator verified", systemImage: "checkmark.seal.fill")
                    .font(.headline)
                    .foregroundStyle(.green)
                if let passToken {
                    Text(passToken)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .foregroundStyle(.secondary)
                }
            } else {
                ContentUnavailableView(
                    "Handover pass unavailable",
                    systemImage: "qrcode",
                    description: Text("Ask a moderator to verify your claim again.")
                )
            }

            Text("Bring your school ID and the physical item to the moderator. The moderator scans this one-time pass only after handing the item to you.")
                .font(.subheadline)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)

            Text("Keep this code private. It confirms the local handover record; it is not a substitute for an in-person identity check.")
                .font(.footnote)
                .multilineTextAlignment(.center)
                .foregroundStyle(.orange)
        }
        .padding()
        .navigationTitle("Owner handover pass")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct MainTabView: View {
    @EnvironmentObject private var store: FoundItStore
    @State private var selection: AppTab = .home
    @State private var morePath: [ModeratorMoreDestination] = []

    var body: some View {
        TabView(selection: $selection) {
            HomeView(onNavigate: { navigate(to: $0) })
                .tabItem { Label("Home", systemImage: "house") }
                .tag(AppTab.home)

            NoticeboardView()
                .tabItem { Label("Noticeboard", systemImage: "list.bullet.rectangle") }
                .tag(AppTab.noticeboard)

            if store.role == .regularUser {
                ReportView()
                    .tabItem { Label("Report", systemImage: "plus.circle") }
                    .tag(AppTab.report)
            }

            if store.role == .moderator {
                MatchesView()
                    .tabItem { Label("Matches", systemImage: "sparkles") }
                    .tag(AppTab.matches)

                AdminView()
                    .tabItem { Label("Manage", systemImage: "person.badge.key") }
                    .tag(AppTab.manage)

                ModeratorMoreView(path: $morePath)
                    .tabItem { Label("More", systemImage: "ellipsis.circle") }
                    .tag(AppTab.more)
            }
        }
        .tint(.indigo)
    }

    private func navigate(to tab: AppTab) {
        switch tab {
        case .history:
            morePath = [.history]
            selection = .more
        case .handover:
            morePath = [.handover]
            selection = .more
        default:
            selection = tab
        }
    }
}

struct HomeView: View {
    @EnvironmentObject private var store: FoundItStore
    let onNavigate: (AppTab) -> Void

    private var activeFoundCount: Int {
        store.visibleItems.filter {
            $0.kind == .found &&
            $0.status != .returned &&
            $0.status != .archived
        }.count
    }

    private var returnedCount: Int {
        store.visibleItems.filter { $0.status == .returned }.count
    }

    private var claimUpdates: [ClaimUpdate] {
        guard let username = store.currentUsername else { return [] }
        return store.items
            .flatMap { item in
                (item.claimSubmissions ?? [])
                    .filter { $0.claimantName == username }
                    .map { ClaimUpdate(item: item, claim: $0) }
            }
            .sorted { $0.claim.submittedAt > $1.claim.submittedAt }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Found It!")
                            .font(.largeTitle.bold())
                        Text(store.role == .moderator
                             ? "Moderator workspace for returning found items safely."
                             : "A smarter way to reunite people with their belongings.")
                            .foregroundStyle(.secondary)
                    }

                    HStack(spacing: 12) {
                        MetricCard(title: "Active found items", value: "\(activeFoundCount)", icon: "shippingbox")
                        MetricCard(title: "Returned", value: "\(returnedCount)", icon: "checkmark.circle")
                    }

                    if store.role == .regularUser && !claimUpdates.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Claim updates")
                                .font(.headline)
                            ForEach(claimUpdates) { update in
                                VStack(alignment: .leading, spacing: 10) {
                                    HStack(spacing: 12) {
                                        Image(systemName: update.claim.status == .approved
                                              ? "checkmark.circle.fill"
                                              : update.claim.status == .rejected
                                                ? "xmark.circle.fill"
                                                : "clock.fill")
                                            .font(.title3)
                                            .foregroundStyle(update.claim.status.badgeColor)
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(update.item.name).font(.subheadline.weight(.semibold))
                                            Text(update.message)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                        Spacer(minLength: 0)
                                        StatusBadge(title: update.claim.status.rawValue, color: update.claim.status.badgeColor)
                                    }

                                    if update.claim.status == .approved && update.item.status == .moderatorVerified {
                                        NavigationLink {
                                            OwnerHandoverPassView(itemID: update.item.id)
                                        } label: {
                                            Label("Show my verified-owner QR", systemImage: "qrcode")
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                        }
                                        Text("Bring your school ID and the physical item. A moderator scans this one-time pass after the handover.")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }

                                    if update.claim.status == .rejected {
                                        if update.claim.appealSubmittedAt == nil {
                                            NavigationLink {
                                                ClaimAppealView(itemID: update.item.id, claimID: update.claim.id, itemName: update.item.name)
                                            } label: {
                                                Label("Ask a moderator to review this decision", systemImage: "exclamationmark.bubble")
                                                    .font(.subheadline.weight(.medium))
                                            }
                                        } else {
                                            Label(
                                                update.claim.appealReviewedAt == nil
                                                    ? "Review request sent to moderators"
                                                    : "Moderator reviewed your request",
                                                systemImage: update.claim.appealReviewedAt == nil ? "clock" : "checkmark.circle"
                                            )
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                        }
                                    }
                                }
                                .padding(12)
                                .background(.background, in: RoundedRectangle(cornerRadius: 14))
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text(store.role == .moderator ? "Moderator tools" : "What would you like to do?")
                            .font(.headline)

                        if store.role == .regularUser {
                            homeAction("Browse the noticeboard", subtitle: "Search found items and answer the finder's question.", icon: "list.bullet.rectangle", color: .indigo) {
                                onNavigate(.noticeboard)
                            }
                            homeAction("Report an item", subtitle: "Add a lost or found item to the board.", icon: "plus.circle", color: .teal) {
                                onNavigate(.report)
                            }
                        } else {
                            homeAction("Browse the noticeboard", subtitle: "View active found-item reports.", icon: "list.bullet.rectangle", color: .indigo) {
                                onNavigate(.noticeboard)
                            }
                            homeAction("Review smart matches", subtitle: "Check possible matches between reports.", icon: "sparkles", color: .indigo) {
                                onNavigate(.matches)
                            }
                            homeAction("Review claims and items", subtitle: "Approve or reject ownership claims.", icon: "person.badge.key", color: .orange) {
                                onNavigate(.manage)
                            }
                            homeAction("Previous records", subtitle: "Inspect earlier reports and claim decisions.", icon: "clock.arrow.circlepath", color: .purple) {
                                onNavigate(.history)
                            }
                            homeAction("Confirm a handover", subtitle: "Generate or scan a one-time handover code.", icon: "qrcode", color: .teal) {
                                onNavigate(.handover)
                            }
                        }
                    }
                }
                .padding()
            }
            .navigationTitle("Home")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Text(store.currentUsername ?? "")
                        Button("Sign out", role: .destructive) {
                            store.signOut()
                        }
                    } label: {
                        Label("Account", systemImage: "person.crop.circle")
                            .labelStyle(.iconOnly)
                    }
                }
            }
        }
    }

    private func homeAction(
        _ title: String,
        subtitle: String,
        icon: String,
        color: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            ActionCard(title: title, subtitle: subtitle, icon: icon, color: color)
        }
        .buttonStyle(.plain)
    }
}

struct MetricCard: View {
    // VARIABLE title: Text heading for a reusable card or row.
    let title: String
    // VARIABLE value: Text/value displayed in a card, or scanned QR string depending on the function.
    let value: String
    // VARIABLE icon: SF Symbols icon name displayed beside a card or action.
    let icon: String

    // VARIABLE body: SwiftUI description of the screen or app scene; SwiftUI renders this property.
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundStyle(.indigo)

            Text(value)
                .font(.title.bold())

            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.indigo.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
    }
}

struct ActionCard: View {
    // VARIABLE title: Text heading for a reusable card or row.
    let title: String
    // VARIABLE subtitle: Supporting text displayed below a heading.
    let subtitle: String
    // VARIABLE icon: SF Symbols icon name displayed beside a card or action.
    let icon: String
    // VARIABLE color: Tint/background colour for the reusable card.
    let color: Color

    // VARIABLE body: SwiftUI description of the screen or app scene; SwiftUI renders this property.
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundStyle(color)
                .frame(width: 48, height: 48)
                .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(.primary)

                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Image(systemName: "chevron.right")
                .foregroundStyle(.secondary)
        }
        .padding()
        .background(.background, in: RoundedRectangle(cornerRadius: 16))
        .overlay {
            RoundedRectangle(cornerRadius: 16)
                .stroke(.quaternary)
        }
    }
}

// ============================================================