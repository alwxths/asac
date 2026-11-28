import SwiftUI
import Combine

// 4. MAIN TAB NAVIGATION
// ============================================================

struct MainTabView: View {
    // VARIABLE body: SwiftUI description of the screen or app scene; SwiftUI renders this property.
    var body: some View {
        TabView {
            HomeView()
                .tabItem { Label("Home", systemImage: "house") }

            NoticeboardView()
                .tabItem { Label("Noticeboard", systemImage: "list.bullet.rectangle") }

            ReportView()
                .tabItem { Label("Report", systemImage: "plus.circle") }

            MatchesView()
                .tabItem { Label("Matches", systemImage: "sparkles") }

            AdminView()
                .tabItem { Label("Manage", systemImage: "person.badge.key") }
        }
        .tint(.indigo)
    }
}

// ============================================================
// 5. HOME SCREEN
// ============================================================

struct HomeView: View {
    // VARIABLE store: Shared FoundItStore instance that screens use to read and change item records.
    @EnvironmentObject private var store: FoundItStore

    // VARIABLE activeFoundCount: Number of found records currently available and not returned/archived.
    private var activeFoundCount: Int {
        store.items.filter {
            $0.kind == .found &&
            $0.status != .returned &&
            $0.status != .archived
        }.count
    }

    // VARIABLE returnedCount: Number of records whose status is returned; displayed in the dashboard.
    private var returnedCount: Int {
        store.items.filter { $0.status == .returned }.count
    }

    // VARIABLE body: SwiftUI description of the screen or app scene; SwiftUI renders this property.
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Found It!")
                            .font(.largeTitle.bold())

                        Text("A smarter way to reunite people with their belongings.")
                            .foregroundStyle(.secondary)
                    }

                    HStack(spacing: 12) {
                        MetricCard(
                            title: "Active found items",
                            value: "\(activeFoundCount)",
                            icon: "shippingbox"
                        )

                        MetricCard(
                            title: "Returned",
                            value: "\(returnedCount)",
                            icon: "checkmark.circle"
                        )
                    }

                    NavigationLink {
                        ReportFormView(initialKind: .lost)
                    } label: {
                        ActionCard(
                            title: "I lost something",
                            subtitle: "Report an item and look for potential matches.",
                            icon: "magnifyingglass",
                            color: .indigo
                        )
                    }

                    NavigationLink {
                        ReportFormView(initialKind: .found)
                    } label: {
                        ActionCard(
                            title: "I found something",
                            subtitle: "Record an item so its owner can find it.",
                            icon: "hand.raised",
                            color: .teal
                        )
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text("How it works")
                            .font(.headline)

                        Label("Report a lost or found item", systemImage: "square.and.pencil")
                        Label("Review suggested matches", systemImage: "sparkles")
                        Label("Submit a claim for staff verification", systemImage: "checkmark.shield")
                        Label("Confirm the handover with a QR code", systemImage: "qrcode")
                    }
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16))
                }
                .padding()
            }
            .navigationTitle("Home")
            .navigationBarTitleDisplayMode(.inline)
        }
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