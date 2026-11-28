import SwiftUI
import Combine
import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit
import PhotosUI

// 7. FEATURE 10 — DIGITAL LOST-AND-FOUND NOTICEBOARD
// ============================================================

struct NoticeboardView: View {
    @EnvironmentObject private var store: FoundItStore
    @State private var searchText = ""
    @State private var selectedCategories: Set<String> = []

    private let categories = [
        "Electronics", "Wallets", "Bags", "Water bottles",
        "Clothing", "Stationery", "Keys", "ID cards", "Other"
    ]
    private let unclaimedReviewCategory = "Unclaimed review"

    private var visibleItems: [FoundItem] {
        store.visibleItems
            .filter { item in
                let isActiveFoundItem =
                    item.kind == .found &&
                    item.status != .claimApproved &&
                    item.status != .moderatorVerified &&
                    item.status != .returned &&
                    item.status != .archived
                let matchesSearch =
                    searchText.isEmpty ||
                    item.name.localizedCaseInsensitiveContains(searchText) ||
                    item.location.localizedCaseInsensitiveContains(searchText) ||
                    item.details.localizedCaseInsensitiveContains(searchText)
                let matchesCategories = selectedCategories.isEmpty ||
                    selectedCategories.contains(item.category) ||
                    (selectedCategories.contains(unclaimedReviewCategory) && item.isExpired)
                return isActiveFoundItem && matchesSearch && matchesCategories
            }
            .sorted { $0.createdAt > $1.createdAt }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            categoryChip("All", isSelected: selectedCategories.isEmpty) {
                                selectedCategories.removeAll()
                            }
                            ForEach(categories, id: \.self) { category in
                                categoryChip(category, isSelected: selectedCategories.contains(category)) {
                                    toggleCategory(category)
                                }
                            }
                            categoryChip(
                                unclaimedReviewCategory,
                                isSelected: selectedCategories.contains(unclaimedReviewCategory)
                            ) {
                                toggleCategory(unclaimedReviewCategory)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                } header: {
                    Text("Filter by one or more categories")
                }

                Section(selectedCategories.contains(unclaimedReviewCategory) && selectedCategories.count == 1
                        ? "Unclaimed review"
                        : "Newest first") {
                    if visibleItems.isEmpty {
                        ContentUnavailableView(
                            "No found items",
                            systemImage: "tray",
                            description: Text("Your found-item reports will appear here.")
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

    private func toggleCategory(_ category: String) {
        if selectedCategories.contains(category) {
            selectedCategories.remove(category)
        } else {
            selectedCategories.insert(category)
        }
    }

    private func categoryChip(
        _ title: String,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .foregroundStyle(isSelected ? Color.white : Color.primary)
                .background(
                    isSelected ? Color.indigo : Color.secondary.opacity(0.12),
                    in: Capsule()
                )
        }
        .buttonStyle(.plain)
    }
}

struct ItemRow: View {
    @EnvironmentObject private var store: FoundItStore
    let item: FoundItem

    private var otherClaimCount: Int {
        (item.claimSubmissions ?? []).filter {
            ($0.status == .pending || $0.status == .approved) &&
            $0.claimantName != store.currentUsername
        }.count
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 0) {
                Circle()
                    .fill(.indigo)
                    .frame(width: 10, height: 10)
                Rectangle()
                    .fill(.indigo.opacity(0.25))
                    .frame(width: 2, height: 54)
            }
            .frame(width: 18)
            .padding(.top, 5)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 5) {
                Text(item.createdAt.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption)
                    .foregroundStyle(.secondary)

                HStack(spacing: 10) {
                    Image(systemName: iconForCategory(item.category))
                        .font(.title2)
                        .foregroundStyle(.indigo)
                        .frame(width: 42, height: 42)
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

                if item.isExpired {
                    Label("Unclaimed review", systemImage: "clock.badge.exclamationmark")
                        .font(.caption.bold())
                        .foregroundStyle(.orange)
                }

                if store.role == .regularUser, otherClaimCount > 0 {
                    Label(
                        "\(otherClaimCount) other claim\(otherClaimCount == 1 ? "" : "s") submitted",
                        systemImage: "person.2"
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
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
    @State private var selectedOwnerPhoto: PhotosPickerItem?
    @State private var ownerPhotoData: Data?
    // VARIABLE alertMessage: Message text shown in the alert after claim submission or an error.
    @State private var alertMessage = ""
    // VARIABLE showingAlert: Controls whether the claim-result alert is visible.
    @State private var showingAlert = false

    // VARIABLE item: A found/lost record being read, updated, or displayed in the current operation.
    private var item: FoundItem? {
        store.visibleItems.first { $0.id == itemID }
    }

    private func activeClaim(for item: FoundItem) -> ClaimSubmission? {
        guard let username = store.currentUsername else { return nil }
        return (item.claimSubmissions ?? [])
            .filter {
                $0.claimantName == username &&
                ($0.status == .pending || $0.status == .approved)
            }
            .max { $0.submittedAt < $1.submittedAt }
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
                            value: item.date.formatted(date: .abbreviated, time: .shortened)
                        )

                        Text(item.details)
                    }

                    if item.kind == .found &&
                        store.role == .regularUser &&
                        item.reportedByUsername != store.currentUsername {
                        Section("Ownership verification") {
                            Text(item.verificationQuestion ?? "Describe a feature only the owner would know.")
                                .font(.headline)
                            if item.reportedByUsername == store.currentUsername {
                                Text("You reported this item. Claims must come from a different account.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            TextField("Your answer", text: $answer, axis: .vertical)
                                .lineLimit(2...4)

                            PhotosPicker(selection: $selectedOwnerPhoto, matching: .images) {
                                Label(ownerPhotoData == nil ? "Add a photo of your item" : "Change ownership photo", systemImage: "photo")
                            }
                            Text("Optional. This private photo is visible only to the moderator reviewing your claim.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            if let ownerPhotoData, let image = UIImage(data: ownerPhotoData) {
                                Image(uiImage: image)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(maxHeight: 180)
                                    .clipShape(RoundedRectangle(cornerRadius: 12))
                            }

                            if let myClaim = activeClaim(for: item) {
                                Label(
                                    myClaim.status == .pending ? "Claim Closed • Awaiting review" : "Claim Closed • Approved",
                                    systemImage: "lock.fill"
                                )
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.orange)
                            } else {
                                Label("Claim Open", systemImage: "lock.open.fill")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.green)

                                Button("Submit claim for moderator review") {
                                    switch store.submitClaim(
                                        itemID: item.id,
                                        answer: answer,
                                        ownerPhotoData: ownerPhotoData
                                    ) {
                                    case .submitted:
                                        alertMessage = "Your claim is pending. Your answer is not checked automatically; a moderator will review it and notify you of the decision."
                                    case .itemUnavailable:
                                        alertMessage = "A claim could not be submitted. The item may have changed status, or it may be your own report."
                                    case .missingVerificationQuestion:
                                        alertMessage = "The finder has not set a verification question. Please contact a moderator."
                                    case .missingPrivateAnswer:
                                        alertMessage = "The finder has not provided a private answer. Please contact a moderator."
                                    case .missingClaimantName:
                                        alertMessage = "Enter your name so the moderator can distinguish claims."
                                    case .emptyAnswer:
                                        alertMessage = "Enter an answer before submitting."
                                    }
                                    showingAlert = true
                                }
                                .disabled(
                                    store.currentUsername == nil ||
                                    answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                                    (item.status != .open && item.status != .claimPending) ||
                                    item.reportedByUsername == store.currentUsername
                                )
                            }

                            let otherClaimCount = (item.claimSubmissions ?? []).filter {
                                ($0.status == .pending || $0.status == .approved) &&
                                $0.claimantName != store.currentUsername
                            }.count
                            if otherClaimCount > 0 {
                                Text("\(otherClaimCount) other claim(s) have been submitted. Claimant names and answers remain private.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    if item.kind == .found &&
                        store.role == .regularUser &&
                        item.reportedByUsername != store.currentUsername {
                        Section("Claim status for this account") {
                            let isClaimOpen =
                                (item.status == .open || item.status == .claimPending) &&
                                activeClaim(for: item) == nil
                            Label(
                                isClaimOpen ? "Claim Open" : "Claim Closed",
                                systemImage: isClaimOpen ? "lock.open.fill" : "lock.fill"
                            )
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(isClaimOpen ? .green : .secondary)

                            if item.status != .claimPending {
                                StatusBadge(title: item.status.rawValue, color: item.status.badgeColor)
                            }
                        }
                    }
                }
                .navigationTitle("Item Details")
                .onChange(of: selectedOwnerPhoto) { _, selected in
                    Task {
                        guard let data = try? await selected?.loadTransferable(type: Data.self) else { return }
                        ownerPhotoData = PhotoEvidence.optimizedJPEG(from: data)
                    }
                }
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
        store.visibleItems.filter { $0.kind == .lost && $0.status != .archived }
    }

    // VARIABLE body: SwiftUI description of the screen or app scene; SwiftUI renders this property.
    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("These are leads, not confirmed matches. A report appears only when its item name shares a specific word with a found report.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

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

                                                Text("\(result.score) pts")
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
