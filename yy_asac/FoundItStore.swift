import SwiftUI
import Combine
import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit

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
