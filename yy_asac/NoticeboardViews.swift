import SwiftUI
import Combine
import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit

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