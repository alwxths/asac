import SwiftUI
import Combine
import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit

// ============================================================
// 1. DATA MODELS
// ============================================================

// Describes whether a report is for something the user lost or found.
enum ItemKind: String, CaseIterable, Codable, Identifiable {
    case lost = "Lost"
    case found = "Found"

    // VARIABLE id: Unique identifier for this item/option; UUID prevents two records from accidentally sharing the same identity.
    var id: String { rawValue }
}

// Tracks an item's progress through the lost-and-found process.
enum ItemStatus: String, CaseIterable, Codable, Identifiable {
    case open = "Open"
    case claimPending = "Claim Pending"
    case claimApproved = "Claim Approved"
    case returned = "Returned"
    case archived = "Archived"

    // VARIABLE id: Unique identifier for this item/option; UUID prevents two records from accidentally sharing the same identity.
    var id: String { rawValue }
}

// One record in the local lost-and-found register.
// Public fields are shown on the noticeboard. privateAnswer must never be shown publicly.
struct FoundItem: Identifiable, Codable {
    // VARIABLE id: Unique identifier for this item/option; UUID prevents two records from accidentally sharing the same identity.
    var id: UUID = UUID()
    // VARIABLE kind: Selected Lost/Found report type in the report form.
    var kind: ItemKind
    // VARIABLE name: Text entered for the item's name in the report form.
    var name: String
    // VARIABLE category: Selected category in the report form.
    var category: String
    // VARIABLE colour: Colour entered for the item in the report form.
    var colour: String
    // VARIABLE location: Location entered for where the item was lost/found.
    var location: String
    // VARIABLE date: Date selected for when the item was lost/found.
    var date: Date
    // VARIABLE details: Description entered by the person submitting the report.
    var details: String

    // Only administrators should see this answer.
    // VARIABLE privateAnswer: Private detail entered for later ownership verification; never shown publicly.
    var privateAnswer: String

    // VARIABLE status: Current workflow state: open, claim pending, approved, returned or archived.
    var status: ItemStatus = .open
    // VARIABLE claimantAnswer: Answer submitted by the person claiming the item; checked against privateAnswer.
    var claimantAnswer: String = ""
    // VARIABLE claimAnswerMatches: Optional result of the answer comparison; nil means not checked, true/false means match/no match.
    var claimAnswerMatches: Bool? = nil

    // VARIABLE createdAt: Date this record was created; used to calculate the 30-day unclaimed period.
    var createdAt: Date = Date()
    // VARIABLE returnedAt: Date the item was marked returned; nil until handover is confirmed.
    var returnedAt: Date? = nil

    // The token is generated for an approved handover and checked when scanned.
    // VARIABLE handoverToken: Temporary one-time token required to confirm an approved handover QR scan.
    var handoverToken: String? = nil

    // Feature 9: flag found items that have been open for at least 30 days.
    // Pending or approved claims are not treated as unclaimed items.
    // VARIABLE isExpired: Calculated flag: true when a found item is still open for at least 30 days.
    var isExpired: Bool {
        guard kind == .found, status == .open else { return false }

        let days = Calendar.current.dateComponents(
            [.day],
            from: createdAt,
            to: Date()
        ).day ?? 0

        return days >= 30
    }
}

// This is the small payload encoded into a handover QR code.
// It deliberately contains no name, contact details or private item information.
struct HandoverPayload: Codable {
    // VARIABLE type: Payload type label, used to reject QR codes that are not handover codes.
    let type: String
    // VARIABLE itemID: UUID of the record this claim or QR screen is operating on.
    let itemID: String
    // VARIABLE token: New UUID-based handover token generated for this approved item's QR code.
    let token: String
    // VARIABLE version: Payload format version, allowing the app to distinguish QR format revisions.
    let version: Int
}

enum ClaimSubmissionResult {
    case submitted(answerMatches: Bool)
    case itemUnavailable
    case missingPrivateAnswer
    case emptyAnswer
}

// ============================================================
// 2. LOCAL DATA STORE
// ============================================================

// Owns the app's records and all operations that change them.
// @MainActor keeps UI-facing data changes on the main thread.
@MainActor
final class FoundItStore: ObservableObject {
    @Published private(set) var items: [FoundItem] = [] {
        didSet {
            if !isLoading {
                save()
            }
        }
    }

    // VARIABLE isLoading: Prevents loading records from immediately triggering a save while the JSON file is being read.
    private var isLoading = false

    // VARIABLE storageURL: File URL for foundit_items.json in this app's private Documents folder.
    private let storageURL: URL = {
        // VARIABLE documents: The app's Documents directory URL; used as the folder in which the JSON file is stored.
        let documents = FileManager.default.urls(
            for: .documentDirectory,
            in: .userDomainMask
        )[0]

        return documents.appendingPathComponent("foundit_items.json")
    }()

    init() {
        load()

        // Seed example data only when no database file exists.
        // Deleting all records later will therefore not recreate the examples.
        if !FileManager.default.fileExists(atPath: storageURL.path) {
            items = Self.demoItems
        }
    }

    // VARIABLE demoItems: Sample lost/found records shown on first launch to make the demonstration easier.
    private static var demoItems: [FoundItem] {
        [
            FoundItem(
                kind: .found,
                name: "Black leather wallet",
                category: "Wallets",
                colour: "Black",
                location: "School Library",
                date: Date(),
                details: "Small leather wallet with a silver logo.",
                privateAnswer: "Blue keychain"
            ),
            FoundItem(
                kind: .lost,
                name: "Black wallet",
                category: "Wallets",
                colour: "Black",
                location: "School Library",
                date: Date(),
                details: "Small black leather wallet.",
                privateAnswer: ""
            )
        ]
    }

    // MARK: Saving and loading

    private func save() {
        do {
            // VARIABLE data: Encoded or loaded JSON bytes; used to save or reconstruct the item array.
            let data = try JSONEncoder().encode(items)
            try data.write(to: storageURL, options: .atomic)
        } catch {
            print("Found It! could not save records: \(error.localizedDescription)")
        }
    }

    private func load() {
        // On a first launch there is no file yet. Leave the array empty so
        // init() can insert the demonstration records and save them once.
        guard FileManager.default.fileExists(atPath: storageURL.path) else {
            return
        }

        isLoading = true
        defer { isLoading = false }

        do {
            // VARIABLE data: Encoded or loaded JSON bytes; used to save or reconstruct the item array.
            let data = try Data(contentsOf: storageURL)
            items = try JSONDecoder().decode([FoundItem].self, from: data)
        } catch {
            print("Found It! could not load records: \(error.localizedDescription)")
            items = []
        }
    }

    // MARK: Item operations

    func add(_ item: FoundItem) {
        items.insert(item, at: 0)
    }

    func update(_ updatedItem: FoundItem) {
        guard let index = items.firstIndex(where: { $0.id == updatedItem.id }) else {
            return
        }

        items[index] = updatedItem
    }

    func delete(_ item: FoundItem) {
        items.removeAll { $0.id == item.id }
    }

    // MARK: Smart matching

    func matches(for lostItem: FoundItem) -> [(item: FoundItem, score: Int)] {
        guard lostItem.kind == .lost else { return [] }

        return items
            .filter {
                $0.kind == .found &&
                $0.status != .returned &&
                $0.status != .archived
            }
            .map { foundItem in
                (item: foundItem, score: matchScore(lost: lostItem, found: foundItem))
            }
            .filter { $0.score >= 35 }
            .sorted { $0.score > $1.score }
    }

    private func normalised(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private func matchScore(lost: FoundItem, found: FoundItem) -> Int {
        // VARIABLE score: Running matching score; points are added when fields agree.
        var score = 0

        // Category contributes up to 25 points.
        if normalised(lost.category) == normalised(found.category) {
            score += 25
        }

        // Colour contributes up to 20 points.
        if !normalised(lost.colour).isEmpty &&
            normalised(lost.colour) == normalised(found.colour) {
            score += 20
        }

        // Location contributes up to 20 points.
        // VARIABLE lostLocation: Normalised location text from the lost report, prepared for case-insensitive comparison.
        let lostLocation = normalised(lost.location)
        // VARIABLE foundLocation: Normalised location text from the found report, prepared for comparison.
        let foundLocation = normalised(found.location)

        if !lostLocation.isEmpty &&
            (lostLocation.contains(foundLocation) || foundLocation.contains(lostLocation)) {
            score += 20
        }

        // Date proximity contributes up to 15 points.
        // VARIABLE dayDifference: Absolute number of days between the lost date and found date.
        let dayDifference = abs(
            Calendar.current.dateComponents(
                [.day],
                from: lost.date,
                to: found.date
            ).day ?? 999
        )

        if dayDifference == 0 {
            score += 15
        } else if dayDifference <= 2 {
            score += 10
        } else if dayDifference <= 7 {
            score += 5
        }

        // Shared meaningful description words contribute up to 20 points.
        // VARIABLE lostWords: Set of meaningful words from the lost description, with duplicates removed.
        let lostWords = Set(
            lost.details.lowercased()
                .split { !$0.isLetter && !$0.isNumber }
                .map(String.init)
                .filter { $0.count > 2 }
        )

        // VARIABLE foundWords: Set of meaningful words from the found description, with duplicates removed.
        let foundWords = Set(
            found.details.lowercased()
                .split { !$0.isLetter && !$0.isNumber }
                .map(String.init)
                .filter { $0.count > 2 }
        )

        if !lostWords.isEmpty {
            // VARIABLE sharedWords: Words present in both descriptions; used to award description-match points.
            let sharedWords = lostWords.intersection(foundWords)
            score += min(
                20,
                Int(Double(sharedWords.count) / Double(lostWords.count) * 20)
            )
        }

        return min(score, 100)
    }

    // MARK: Claim and ownership verification

    private func normalisedAnswer(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
    }

    func submitClaim(itemID: UUID, answer: String) -> ClaimSubmissionResult {
        guard let item = items.first(where: { $0.id == itemID }),
              item.kind == .found,
              item.status == .open else {
            return .itemUnavailable
        }

        // VARIABLE cleanedAnswer: Claimant's answer after trimming surrounding whitespace and normalising case.
        let cleanedAnswer = answer.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !cleanedAnswer.isEmpty else {
            return .emptyAnswer
        }

        guard !item.privateAnswer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .missingPrivateAnswer
        }

        // VARIABLE answerMatches: Boolean result indicating whether the claimant's answer matches the stored private answer.
        let answerMatches =
            normalisedAnswer(cleanedAnswer) == normalisedAnswer(item.privateAnswer)

        // VARIABLE updated: Working copy of an item; fields are changed and then saved back through update().
        var updated = item
        updated.claimantAnswer = cleanedAnswer
        updated.claimAnswerMatches = answerMatches
        updated.status = .claimPending
        updated.handoverToken = nil
        update(updated)

        return .submitted(answerMatches: answerMatches)
    }

    func approveClaim(_ item: FoundItem) {
        guard item.status == .claimPending else { return }

        // VARIABLE updated: Working copy of an item; fields are changed and then saved back through update().
        var updated = item
        updated.status = .claimApproved
        update(updated)
    }

    func rejectClaim(_ item: FoundItem) {
        guard item.status == .claimPending else { return }

        // VARIABLE updated: Working copy of an item; fields are changed and then saved back through update().
        var updated = item
        updated.status = .open
        updated.claimantAnswer = ""
        updated.claimAnswerMatches = nil
        updated.handoverToken = nil
        update(updated)
    }

    // MARK: Feature 9 — unclaimed item management

    func archive(_ item: FoundItem) {
        guard item.isExpired else { return }

        // VARIABLE updated: Working copy of an item; fields are changed and then saved back through update().
        var updated = item
        updated.status = .archived
        update(updated)
    }

    // MARK: Feature 11 — QR handover

    func prepareHandover(for itemID: UUID) -> String? {
        guard let item = items.first(where: { $0.id == itemID }),
              item.status == .claimApproved else {
            return nil
        }

        // VARIABLE token: New UUID-based handover token generated for this approved item's QR code.
        let token = UUID().uuidString

        // VARIABLE updated: Working copy of an item; fields are changed and then saved back through update().
        var updated = item
        updated.handoverToken = token
        update(updated)

        return token
    }

    func confirmHandover(itemID: UUID, token: String) -> Bool {
        guard let item = items.first(where: { $0.id == itemID }),
              item.status == .claimApproved,
              // VARIABLE savedToken: The one-time token currently stored on the item; compared with the scanned token.
              let savedToken = item.handoverToken,
              savedToken == token else {
            return false
        }

        // VARIABLE updated: Working copy of an item; fields are changed and then saved back through update().
        var updated = item
        updated.status = .returned
        updated.returnedAt = Date()
        updated.handoverToken = nil
        update(updated)

        return true
    }
}

// ============================================================
// 3. APP ENTRY POINT
// ============================================================

@main
struct FoundItApp: App {
    // VARIABLE store: Shared FoundItStore instance that screens use to read and change item records.
    @StateObject private var store = FoundItStore()

    // VARIABLE body: SwiftUI description of the screen or app scene; SwiftUI renders this property.
    var body: some Scene {
        WindowGroup {
            MainTabView()
                .environmentObject(store)
        }
    }
}

// ============================================================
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
// 6. REPORTING SCREENS
// ============================================================

struct ReportView: View {
    // VARIABLE body: SwiftUI description of the screen or app scene; SwiftUI renders this property.
    var body: some View {
        NavigationStack {
            List {
                NavigationLink {
                    ReportFormView(initialKind: .lost)
                } label: {
                    Label("Report a lost item", systemImage: "magnifyingglass")
                }

                NavigationLink {
                    ReportFormView(initialKind: .found)
                } label: {
                    Label("Report a found item", systemImage: "hand.raised")
                }
            }
            .navigationTitle("Report an Item")
        }
    }
}

struct ReportFormView: View {
    // VARIABLE store: Shared FoundItStore instance that screens use to read and change item records.
    @EnvironmentObject private var store: FoundItStore
    @Environment(\.dismiss) private var dismiss

    // VARIABLE kind: Selected Lost/Found report type in the report form.
    @State private var kind: ItemKind
    // VARIABLE name: Text entered for the item's name in the report form.
    @State private var name = ""
    // VARIABLE category: Selected category in the report form.
    @State private var category = "Other"
    // VARIABLE colour: Colour entered for the item in the report form.
    @State private var colour = ""
    // VARIABLE location: Location entered for where the item was lost/found.
    @State private var location = ""
    // VARIABLE date: Date selected for when the item was lost/found.
    @State private var date = Date()
    // VARIABLE details: Description entered by the person submitting the report.
    @State private var details = ""
    // VARIABLE privateAnswer: Private detail entered for later ownership verification; never shown publicly.
    @State private var privateAnswer = ""

    // VARIABLE categories: Allowed category choices shown in the form/filter picker.
    private let categories = [
        "Electronics", "Wallets", "Bags", "Water bottles",
        "Clothing", "Stationery", "Keys", "ID cards", "Other"
    ]

    init(initialKind: ItemKind) {
        _kind = State(initialValue: initialKind)
    }

    // VARIABLE body: SwiftUI description of the screen or app scene; SwiftUI renders this property.
    var body: some View {
        Form {
            Section("Report type") {
                Picker("Type", selection: $kind) {
                    ForEach(ItemKind.allCases) { option in
                        Text(option.rawValue).tag(option)
                    }
                }
                .pickerStyle(.segmented)
            }

            Section("Item information") {
                TextField("Item name (e.g. black wallet)", text: $name)

                Picker("Category", selection: $category) {
                    ForEach(categories, id: \.self) { option in
                        Text(option)
                    }
                }

                TextField("Colour", text: $colour)

                TextField(
                    kind == .lost ? "Last seen location" : "Found location",
                    text: $location
                )

                DatePicker(
                    kind == .lost ? "Date last seen" : "Date found",
                    selection: $date,
                    displayedComponents: .date
                )

                TextField("Description", text: $details, axis: .vertical)
                    .lineLimit(3...6)
            }

            if kind == .found {
                Section {
                    SecureField("Private verification detail", text: $privateAnswer)

                    Text("Example: a distinctive keychain or mark. Do not enter passwords, full ID numbers or other highly sensitive information.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("Private ownership check")
                } footer: {
                    Text("This detail is hidden from the public noticeboard and is used when reviewing an ownership claim.")
                }
            }

            Section {
                Button("Save report") {
                    // VARIABLE item: A found/lost record being read, updated, or displayed in the current operation.
                    let item = FoundItem(
                        kind: kind,
                        name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                        category: category,
                        colour: colour.trimmingCharacters(in: .whitespacesAndNewlines),
                        location: location.trimmingCharacters(in: .whitespacesAndNewlines),
                        date: date,
                        details: details,
                        privateAnswer: privateAnswer.trimmingCharacters(in: .whitespacesAndNewlines)
                    )

                    store.add(item)
                    dismiss()
                }
                .disabled(
                    name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                    location.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                    (kind == .found && privateAnswer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                )
            }
        }
        .navigationTitle(kind == .lost ? "Report Lost Item" : "Report Found Item")
    }
}

// ============================================================
// 7. FEATURE 10 — DIGITAL LOST-AND-FOUND NOTICEBOARD
// ============================================================

struct NoticeboardView: View {
    // VARIABLE store: Shared FoundItStore instance that screens use to read and change item records.
    @EnvironmentObject private var store: FoundItStore

    // VARIABLE searchText: Text typed into the noticeboard search field.
    @State private var searchText = ""
    // VARIABLE categoryFilter: Currently selected noticeboard category; “All” disables category filtering.
    @State private var categoryFilter = "All"

    // VARIABLE categories: Allowed category choices shown in the form/filter picker.
    private let categories = [
        "Electronics", "Wallets", "Bags", "Water bottles",
        "Clothing", "Stationery", "Keys", "ID cards", "Other"
    ]

    // VARIABLE visibleItems: Computed list of found/open items that pass the search and category filters.
    private var visibleItems: [FoundItem] {
        store.items.filter { item in
            // VARIABLE isActiveFoundItem: True only when the record is a found item that is still eligible for the noticeboard.
            let isActiveFoundItem =
                item.kind == .found &&
                item.status != .returned &&
                item.status != .archived

            // VARIABLE matchesSearch: True when the search text occurs in the item's searchable public fields.
            let matchesSearch =
                searchText.isEmpty ||
                item.name.localizedCaseInsensitiveContains(searchText) ||
                item.location.localizedCaseInsensitiveContains(searchText) ||
                item.details.localizedCaseInsensitiveContains(searchText)

            // VARIABLE matchesCategory: True when the item matches the selected category or the filter is “All”.
            let matchesCategory =
                categoryFilter == "All" || item.category == categoryFilter

            return isActiveFoundItem && matchesSearch && matchesCategory
        }
    }

    // VARIABLE body: SwiftUI description of the screen or app scene; SwiftUI renders this property.
    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Category", selection: $categoryFilter) {
                        Text("All").tag("All")

                        ForEach(categories, id: \.self) { category in
                            Text(category).tag(category)
                        }
                    }
                    .pickerStyle(.menu)
                }

                Section("Recently found") {
                    if visibleItems.isEmpty {
                        ContentUnavailableView(
                            "No found items",
                            systemImage: "tray",
                            description: Text("Found item reports will appear here.")
                        )
                    } else {
                        ForEach(visibleItems) { item in
                            NavigationLink {
                                ItemDetailView(itemID: item.id)
                            } label: {
                                ItemRow(item: item)
                            }
                        }
                    }
                }
            }
            .searchable(text: $searchText, prompt: "Search items or locations")
            .navigationTitle("Noticeboard")
        }
    }
}

struct ItemRow: View {
    // VARIABLE item: A found/lost record being read, updated, or displayed in the current operation.
    let item: FoundItem

    // VARIABLE body: SwiftUI description of the screen or app scene; SwiftUI renders this property.
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: iconForCategory(item.category))
                .font(.title2)
                .foregroundStyle(.indigo)
                .frame(width: 44, height: 44)
                .background(.indigo.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))

            VStack(alignment: .leading, spacing: 4) {
                Text(item.name)
                    .font(.headline)

                Text("\(item.category) • \(item.colour.isEmpty ? "Colour not specified" : item.colour)")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Label(item.location, systemImage: "mappin.and.ellipse")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 3)
    }
}

func iconForCategory(_ category: String) -> String {
    switch category {
    case "Electronics": return "headphones"
    case "Wallets": return "wallet.pass"
    case "Bags": return "bag"
    case "Water bottles": return "waterbottle"
    case "Clothing": return "tshirt"
    case "Keys": return "key"
    case "ID cards": return "person.text.rectangle"
    default: return "shippingbox"
    }
}

// ============================================================
// 8. ITEM DETAILS AND CLAIM SUBMISSION
// ============================================================

struct ItemDetailView: View {
    // VARIABLE store: Shared FoundItStore instance that screens use to read and change item records.
    @EnvironmentObject private var store: FoundItStore

    // VARIABLE itemID: UUID of the record this claim or QR screen is operating on.
    let itemID: UUID

    // VARIABLE answer: Text entered by the claimant as the answer to the private ownership question.
    @State private var answer = ""
    // VARIABLE alertMessage: Message text shown in the alert after claim submission or an error.
    @State private var alertMessage = ""
    // VARIABLE showingAlert: Controls whether the claim-result alert is visible.
    @State private var showingAlert = false

    // VARIABLE item: A found/lost record being read, updated, or displayed in the current operation.
    private var item: FoundItem? {
        store.items.first { $0.id == itemID }
    }

    // VARIABLE body: SwiftUI description of the screen or app scene; SwiftUI renders this property.
    var body: some View {
        Group {
            if let item {
                Form {
                    Section("Item details") {
                        LabeledContent("Name", value: item.name)
                        LabeledContent("Category", value: item.category)
                        LabeledContent(
                            "Colour",
                            value: item.colour.isEmpty ? "Not provided" : item.colour
                        )
                        LabeledContent("Location", value: item.location)
                        LabeledContent(
                            "Date",
                            value: item.date.formatted(date: .abbreviated, time: .omitted)
                        )

                        Text(item.details)
                    }

                    if item.kind == .found {
                        Section("Claim this item") {
                            Text("Describe a distinguishing feature that only the owner is likely to know.")
                                .font(.caption)
                                .foregroundStyle(.secondary)

                            TextField("Your answer", text: $answer)

                            Button("Submit claim") {
                                switch store.submitClaim(itemID: item.id, answer: answer) {
                                case .submitted(let answerMatches):
                                    alertMessage = answerMatches
                                        ? "Your answer matches the private detail. The administrator must still review and approve your claim."
                                        : "Your claim has been submitted, but the answer does not match the private detail. An administrator will review it."
                                case .itemUnavailable:
                                    alertMessage = "This item is no longer available for a claim."
                                case .missingPrivateAnswer:
                                    alertMessage = "This item has no private verification detail. Please contact an administrator."
                                case .emptyAnswer:
                                    alertMessage = "Please enter an answer before submitting."
                                }

                                showingAlert = true
                            }
                            .disabled(
                                answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                                item.status != .open
                            )
                        }
                    }

                    Section("Status") {
                        Text(item.status.rawValue)
                    }
                }
                .navigationTitle("Item Details")
                .alert("Found It!", isPresented: $showingAlert) {
                    Button("OK", role: .cancel) { }
                } message: {
                    Text(alertMessage)
                }
            } else {
                ContentUnavailableView(
                    "Item unavailable",
                    systemImage: "questionmark.folder"
                )
            }
        }
    }
}

// ============================================================
// 9. SMART ITEM MATCHING
// ============================================================

struct MatchesView: View {
    // VARIABLE store: Shared FoundItStore instance that screens use to read and change item records.
    @EnvironmentObject private var store: FoundItStore

    // VARIABLE lostItems: Computed list of all records reported as lost.
    private var lostItems: [FoundItem] {
        store.items.filter { $0.kind == .lost && $0.status != .archived }
    }

    // VARIABLE body: SwiftUI description of the screen or app scene; SwiftUI renders this property.
    var body: some View {
        NavigationStack {
            List {
                if lostItems.isEmpty {
                    ContentUnavailableView(
                        "No lost reports yet",
                        systemImage: "sparkles",
                        description: Text("Report a lost item to see potential matches.")
                    )
                } else {
                    ForEach(lostItems) { lost in
                        Section {
                            // VARIABLE results: Ranked possible matches for one lost report, each with an item and score.
                            let results = store.matches(for: lost)

                            if results.isEmpty {
                                Text("No potential matches yet.")
                                    .foregroundStyle(.secondary)
                            } else {
                                ForEach(results, id: \.item.id) { result in
                                    NavigationLink {
                                        ItemDetailView(itemID: result.item.id)
                                    } label: {
                                        VStack(alignment: .leading, spacing: 5) {
                                            HStack {
                                                Text(result.item.name)
                                                    .font(.headline)

                                                Spacer()

                                                Text("\(result.score)%")
                                                    .font(.subheadline.bold())
                                                    .foregroundStyle(
                                                        result.score >= 75 ? .green : .orange
                                                    )
                                            }

                                            Text("Found at \(result.item.location)")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)

                                            ProgressView(
                                                value: Double(result.score),
                                                total: 100
                                            )
                                        }
                                        .padding(.vertical, 4)
                                    }
                                }
                            }
                        } header: {
                            Text("Matches for: \(lost.name)")
                        }
                    }
                }
            }
            .navigationTitle("Smart Matches")
        }
    }
}

// ============================================================
// 10. ADMINISTRATION
//     Includes claim review and Feature 9 unclaimed-item review.
// ============================================================

struct AdminView: View {
    // VARIABLE store: Shared FoundItStore instance that screens use to read and change item records.
    @EnvironmentObject private var store: FoundItStore

    // VARIABLE showingScanner: Controls whether the QR scanner sheet is displayed.
    @State private var showingScanner = false
    // VARIABLE scanMessage: Result or error text produced after a QR code is scanned.
    @State private var scanMessage = ""
    // VARIABLE showingScanAlert: Controls whether the scan-result alert is visible.
    @State private var showingScanAlert = false

    // VARIABLE pendingClaims: Computed list of records whose claims are awaiting administrator review.
    private var pendingClaims: [FoundItem] {
        store.items.filter { $0.status == .claimPending }
    }

    // VARIABLE expiredItems: Computed list of found/open records that have reached the 30-day review threshold.
    private var expiredItems: [FoundItem] {
        store.items.filter { $0.isExpired }
    }

    // VARIABLE body: SwiftUI description of the screen or app scene; SwiftUI renders this property.
    var body: some View {
        NavigationStack {
            List {
                Section("Pending claims") {
                    if pendingClaims.isEmpty {
                        Text("No claims awaiting review.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(pendingClaims) { item in
                            VStack(alignment: .leading, spacing: 8) {
                                Text(item.name)
                                    .font(.headline)

                                Text("Claimant's answer: \(item.claimantAnswer)")
                                    .font(.subheadline)

                                Text(
                                    item.claimAnswerMatches == true
                                        ? "Answer comparison: Matches"
                                        : "Answer comparison: Does not match"
                                )
                                .font(.caption.bold())
                                .foregroundStyle(
                                    item.claimAnswerMatches == true ? .green : .orange
                                )

                                Text("Private detail: \(item.privateAnswer)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)

                                Text("The answer comparison is only an aid. Check the claimant and item before approving.")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)

                                HStack {
                                    Button("Approve") {
                                        store.approveClaim(item)
                                    }
                                    .buttonStyle(.borderedProminent)

                                    Button("Reject", role: .destructive) {
                                        store.rejectClaim(item)
                                    }
                                    .buttonStyle(.bordered)
                                }
                            }
                            .padding(.vertical, 5)
                        }
                    }
                }

                // Feature 9: review old, unclaimed found items.
                Section("Unclaimed items • 30-day review") {
                    if expiredItems.isEmpty {
                        Text("No open found items have reached the 30-day review period.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(expiredItems) { item in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(item.name)
                                    .font(.headline)

                                Text(
                                    "Reported \(item.createdAt.formatted(date: .abbreviated, time: .omitted)) • \(item.location)"
                                )
                                .font(.caption)
                                .foregroundStyle(.secondary)

                                Button("Archive item", role: .destructive) {
                                    store.archive(item)
                                }
                                .buttonStyle(.bordered)
                            }
                            .padding(.vertical, 4)
                        }
                    }

                    Text("Items are flagged for staff review after 30 days. They are not automatically deleted or marked as returned.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                // Feature 11: QR handover.
                Section("QR handover confirmation") {
                    Text("After approving a claim, generate a one-time handover QR code. Scan it after checking the claimant and physically returning the item.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    ForEach(store.items.filter { $0.status == .claimApproved }) { item in
                        NavigationLink {
                            HandoverQRView(itemID: item.id, itemName: item.name)
                        } label: {
                            Label(
                                "Generate code – \(item.name)",
                                systemImage: "qrcode"
                            )
                        }
                    }

                    Button {
                        showingScanner = true
                    } label: {
                        Label("Scan handover QR", systemImage: "viewfinder")
                    }
                }

                Section("All reports") {
                    if store.items.isEmpty {
                        Text("No reports have been created.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(store.items) { item in
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.name)
                                        .font(.subheadline.bold())

                                    Text("\(item.kind.rawValue) • \(item.status.rawValue)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }

                                Spacer()

                                if item.isExpired {
                                    Text("Review")
                                        .font(.caption.bold())
                                        .foregroundStyle(.orange)
                                }
                            }
                        }
                        .onDelete { offsets in
                            // VARIABLE selectedItems: Records selected for deletion from the list using the selected row offsets.
                            let selectedItems = offsets.map { store.items[$0] }
                            selectedItems.forEach { store.delete($0) }
                        }
                    }
                }
            }
            .navigationTitle("Manage")
            .toolbar {
                EditButton()
            }
            .sheet(isPresented: $showingScanner) {
                QRScannerView { scannedValue in
                    handleScannedCode(scannedValue)
                    showingScanner = false
                }
            }
            .alert("Handover", isPresented: $showingScanAlert) {
                Button("OK", role: .cancel) { }
            } message: {
                Text(scanMessage)
            }
        }
    }

    private func handleScannedCode(_ value: String) {
        guard let data = value.data(using: .utf8),
              // VARIABLE payload: Structured handover information that will be JSON-encoded into the QR code.
              let payload = try? JSONDecoder().decode(
                HandoverPayload.self,
                from: data
              ),
              payload.type == "foundit-handover",
              payload.version == 1,
              // VARIABLE itemID: UUID of the record this claim or QR screen is operating on.
              let itemID = UUID(uuidString: payload.itemID) else {
            scanMessage = "This QR code is not a valid Found It! handover code."
            showingScanAlert = true
            return
        }

        let success = store.confirmHandover(
            itemID: itemID,
            token: payload.token
        )

        scanMessage = success
            ? "The handover has been confirmed and the item is now marked as returned."
            : "The code is expired, has already been used, or does not match an approved item."

        showingScanAlert = true
    }
}

// ============================================================
// 11. FEATURE 11 — HANDOVER QR GENERATION
// ============================================================

struct HandoverQRView: View {
    // VARIABLE store: Shared FoundItStore instance that screens use to read and change item records.
    @EnvironmentObject private var store: FoundItStore

    // VARIABLE itemID: UUID of the record this claim or QR screen is operating on.
    let itemID: UUID
    let itemName: String

    // VARIABLE payloadString: JSON text encoded into the QR image; contains the handover type, item ID, token and version.
    @State private var payloadString = ""
    // VARIABLE errorMessage: Text explaining why the handover QR payload could not be generated.
    @State private var errorMessage = ""

    // VARIABLE body: SwiftUI description of the screen or app scene; SwiftUI renders this property.
    var body: some View {
        VStack(spacing: 18) {
            Text("Handover confirmation")
                .font(.title2.bold())

            Text(itemName)
                .font(.headline)

            if let image = QRCodeGenerator.generate(from: payloadString),
               !payloadString.isEmpty {
                Image(uiImage: image)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 250, height: 250)
                    .padding()
                    .background(.white, in: RoundedRectangle(cornerRadius: 16))
            } else if !errorMessage.isEmpty {
                ContentUnavailableView(
                    errorMessage,
                    systemImage: "qrcode"
                )
            } else {
                ProgressView("Preparing QR code…")
            }

            Text("The administrator scans this code after checking the claimant and handing over the physical item.")
                .font(.caption)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)

            Text("This code is valid only for the approved item in this device's local database. It is not proof of identity.")
                .font(.footnote)
                .multilineTextAlignment(.center)
                .foregroundStyle(.orange)
        }
        .padding()
        .navigationTitle("Handover QR")
        .onAppear {
            prepareQRCode()
        }
    }

    private func prepareQRCode() {
        guard let token = store.prepareHandover(for: itemID) else {
            errorMessage = "This item is not approved for handover."
            return
        }

        // VARIABLE payload: Structured handover information that will be JSON-encoded into the QR code.
        let payload = HandoverPayload(
            type: "foundit-handover",
            itemID: itemID.uuidString,
            token: token,
            version: 1
        )

        do {
            // VARIABLE data: Encoded or loaded JSON bytes; used to save or reconstruct the item array.
            let data = try JSONEncoder().encode(payload)
            payloadString = String(data: data, encoding: .utf8) ?? ""
        } catch {
            errorMessage = "Could not prepare the QR code."
        }
    }
}

enum QRCodeGenerator {
    static func generate(from string: String) -> UIImage? {
        guard !string.isEmpty else { return nil }

        // VARIABLE filter: Core Image QR-code generator filter configured to turn text into a QR image.
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        filter.correctionLevel = "M"

        guard let outputImage = filter.outputImage else {
            return nil
        }

        // VARIABLE scaledImage: QR image enlarged with nearest-neighbour scaling so its square modules stay sharp.
        let scaledImage = outputImage.transformed(
            by: CGAffineTransform(scaleX: 10, y: 10)
        )

        // VARIABLE context: Core Image rendering context used to convert the QR image into a CGImage.
        let context = CIContext()

        guard let cgImage = context.createCGImage(
            scaledImage,
            from: scaledImage.extent
        ) else {
            return nil
        }

        return UIImage(cgImage: cgImage)
    }
}

// ============================================================
// 12. QR SCANNER
// ============================================================

// SwiftUI wrapper around the UIKit camera controller.
struct QRScannerView: UIViewControllerRepresentable {
    // VARIABLE onCodeScanned: Callback that passes the scanned QR text from the scanner back to the SwiftUI screen.
    let onCodeScanned: (String) -> Void

    func makeUIViewController(context: Context) -> QRScannerController {
        // VARIABLE controller: UIKit camera-scanner controller created for the SwiftUI representable.
        let controller = QRScannerController()
        controller.onCodeScanned = onCodeScanned
        return controller
    }

    func updateUIViewController(
        _ uiViewController: QRScannerController,
        context: Context
    ) {
        // No changing SwiftUI values need to be passed into the scanner.
    }
}

// Uses AVFoundation to access the iPhone camera and read QR codes.
final class QRScannerController: UIViewController,
                                 AVCaptureMetadataOutputObjectsDelegate {
    // VARIABLE onCodeScanned: Callback that passes the scanned QR text from the scanner back to the SwiftUI screen.
    var onCodeScanned: ((String) -> Void)?

    // VARIABLE session: AVCaptureSession coordinating the camera input and QR metadata output.
    private let session = AVCaptureSession()
    // VARIABLE sessionQueue: Background serial queue for camera setup and session start/stop work.
    private let sessionQueue = DispatchQueue(
        label: "com.foundit.camera-session"
    )

    // VARIABLE previewLayer: Layer that displays the live camera feed inside the scanner screen.
    private var previewLayer: AVCaptureVideoPreviewLayer?
    // VARIABLE hasScanned: Stops the scanner from processing the same QR code repeatedly.
    private var hasScanned = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        checkCameraPermission()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)

        sessionQueue.async { [weak self] in
            guard let self else { return }

            if self.session.isRunning {
                self.session.stopRunning()
            }
        }
    }

    private func checkCameraPermission() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            configureCamera()

        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                guard let self else { return }

                if granted {
                    self.configureCamera()
                } else {
                    DispatchQueue.main.async {
                        self.showMessage(
                            "Camera access was denied. Enable camera access for Found It! in Settings."
                        )
                    }
                }
            }

        case .denied, .restricted:
            showMessage(
                "Camera access is unavailable. Enable camera access for Found It! in Settings."
            )

        @unknown default:
            showMessage("The camera permission status is unknown.")
        }
    }

    private func configureCamera() {
        sessionQueue.async { [weak self] in
            guard let self else { return }

            guard let camera = AVCaptureDevice.default(for: .video) else {
                DispatchQueue.main.async {
                    self.showMessage("No camera is available on this device.")
                }
                return
            }

            do {
                // VARIABLE input: AVCaptureDeviceInput wrapper that connects the camera to the capture session.
                let input = try AVCaptureDeviceInput(device: camera)

                self.session.beginConfiguration()
                self.session.sessionPreset = .high

                guard self.session.canAddInput(input) else {
                    self.session.commitConfiguration()
                    DispatchQueue.main.async {
                        self.showMessage("The camera input could not be configured.")
                    }
                    return
                }

                self.session.addInput(input)

                // VARIABLE output: Metadata output that receives QR-code detection results from the camera.
                let output = AVCaptureMetadataOutput()

                guard self.session.canAddOutput(output) else {
                    self.session.commitConfiguration()
                    DispatchQueue.main.async {
                        self.showMessage("The QR scanner output could not be configured.")
                    }
                    return
                }

                self.session.addOutput(output)
                output.setMetadataObjectsDelegate(self, queue: .main)

                if output.availableMetadataObjectTypes.contains(.qr) {
                    output.metadataObjectTypes = [.qr]
                } else {
                    self.session.commitConfiguration()
                    DispatchQueue.main.async {
                        self.showMessage("QR scanning is not supported by this camera.")
                    }
                    return
                }

                self.session.commitConfiguration()

                DispatchQueue.main.async {
                    // VARIABLE preview: Camera preview layer attached to the screen's view.
                    let preview = AVCaptureVideoPreviewLayer(
                        session: self.session
                    )
                    preview.videoGravity = .resizeAspectFill
                    preview.frame = self.view.bounds
                    self.view.layer.insertSublayer(preview, at: 0)
                    self.previewLayer = preview
                }

                self.session.startRunning()
            } catch {
                DispatchQueue.main.async {
                    self.showMessage(
                        "Could not start the camera: \(error.localizedDescription)"
                    )
                }
            }
        }
    }

    func metadataOutput(
        _ output: AVCaptureMetadataOutput,
        didOutput metadataObjects: [AVMetadataObject],
        from connection: AVCaptureConnection
    ) {
        guard !hasScanned,
              // VARIABLE object: First detected QR metadata object, cast to the machine-readable-code type.
              let object = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
              // VARIABLE value: Text/value displayed in a card, or scanned QR string depending on the function.
              let value = object.stringValue else {
            return
        }

        hasScanned = true

        sessionQueue.async { [weak self] in
            self?.session.stopRunning()
        }

        onCodeScanned?(value)
    }

    private func showMessage(_ message: String) {
        // VARIABLE label: UIKit label used to display camera permission or scanner status text.
        let label = UILabel()
        label.text = message
        label.textColor = .white
        label.numberOfLines = 0
        label.textAlignment = .center
        label.font = .systemFont(ofSize: 17, weight: .medium)
        label.frame = view.bounds.insetBy(dx: 24, dy: 24)
        label.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(label)
    }
}
