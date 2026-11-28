import SwiftUI
import Combine
import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit
import CryptoKit
import Security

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

    @Published private(set) var role: AppRole = .regularUser
    @Published private(set) var currentUsername: String?

    private var accountRoles: [String: AppRole] = [:]
    private var encryptionKey: SymmetricKey?

    // VARIABLE isLoading: Prevents loading records from immediately triggering a save while the JSON file is being read.
    private var isLoading = false

    private let storageDirectory: URL = FileManager.default.urls(
        for: .applicationSupportDirectory,
        in: .userDomainMask
    )[0]

    private var storageURL: URL {
        storageDirectory.appendingPathComponent("foundit_items.enc")
    }

    private var accountsURL: URL {
        storageDirectory.appendingPathComponent("foundit_accounts.enc")
    }

    private var legacyStorageURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("foundit_items.json")
    }

    private var keychainService: String {
        Bundle.main.bundleIdentifier ?? "FoundIt.LocalAccounts"
    }

    static let moderatorApprovalCode = "SCHOOL-STAFF-2026"

    private func isValidModeratorApprovalCode(_ code: String) -> Bool {
        code.trimmingCharacters(in: .whitespacesAndNewlines)
            .caseInsensitiveCompare(Self.moderatorApprovalCode) == .orderedSame
    }

    private func seedDemoModeratorIfNeeded() {
        guard accountRoles["moderator"] == nil,
              savePassword("moderator", for: "moderator") else { return }
        accountRoles["moderator"] = .moderator
        if !saveAccounts() {
            accountRoles.removeValue(forKey: "moderator")
        }
    }

    init() {
        encryptionKey = Self.loadOrCreateDatabaseKey()
        loadAccounts()
        seedDemoModeratorIfNeeded()
        load()

        if !FileManager.default.fileExists(atPath: storageURL.path) &&
            !FileManager.default.fileExists(atPath: legacyStorageURL.path) {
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
                privateAnswer: "Blue keychain",
                verificationQuestion: "What colour was the keychain attached to it?"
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

    private enum PersistenceError: Error {
        case missingEncryptionKey
        case invalidEncryptedData
    }

    private func encrypt(_ data: Data) throws -> Data {
        guard let encryptionKey else { throw PersistenceError.missingEncryptionKey }
        guard let combined = try AES.GCM.seal(data, using: encryptionKey).combined else {
            throw PersistenceError.invalidEncryptedData
        }
        return combined
    }

    private func decrypt(_ data: Data) throws -> Data {
        guard let encryptionKey else { throw PersistenceError.missingEncryptionKey }
        let sealedBox = try AES.GCM.SealedBox(combined: data)
        return try AES.GCM.open(sealedBox, using: encryptionKey)
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(
                at: storageDirectory,
                withIntermediateDirectories: true
            )
            let plaintext = try JSONEncoder().encode(items)
            try encrypt(plaintext).write(to: storageURL, options: .atomic)

            if FileManager.default.fileExists(atPath: legacyStorageURL.path) {
                try FileManager.default.removeItem(at: legacyStorageURL)
            }
        } catch {
            print("Found It! could not save encrypted records: \\(error.localizedDescription)")
        }
    }

    private func load() {
        let hasEncryptedFile = FileManager.default.fileExists(atPath: storageURL.path)
        let sourceURL = hasEncryptedFile ? storageURL : legacyStorageURL
        guard FileManager.default.fileExists(atPath: sourceURL.path) else { return }

        isLoading = true
        defer {
            isLoading = false
            if !hasEncryptedFile {
                save()
            }
        }

        do {
            let storedData = try Data(contentsOf: sourceURL)
            let plaintext = hasEncryptedFile ? try decrypt(storedData) : storedData
            let savedItems = try JSONDecoder().decode([FoundItem].self, from: plaintext)
            items = savedItems.map { savedItem in
                guard savedItem.status == .claimPending,
                      (savedItem.claimSubmissions ?? []).isEmpty,
                      !savedItem.claimantAnswer.isEmpty else {
                    return savedItem
                }

                var migratedItem = savedItem
                migratedItem.claimSubmissions = [
                    ClaimSubmission(
                        claimantName: "Existing claim",
                        answer: savedItem.claimantAnswer,
                        submittedAt: savedItem.createdAt
                    )
                ]
                return migratedItem
            }
        } catch {
            print("Found It! could not load encrypted records: \\(error.localizedDescription)")
            items = []
        }
    }

    private func loadAccounts() {
        guard FileManager.default.fileExists(atPath: accountsURL.path) else { return }
        do {
            let encryptedData = try Data(contentsOf: accountsURL)
            accountRoles = try JSONDecoder().decode([String: AppRole].self, from: decrypt(encryptedData))
        } catch {
            print("Found It! could not load account records: \\(error.localizedDescription)")
            accountRoles = [:]
        }
    }

    private func saveAccounts() -> Bool {
        do {
            try FileManager.default.createDirectory(
                at: storageDirectory,
                withIntermediateDirectories: true
            )
            let plaintext = try JSONEncoder().encode(accountRoles)
            try encrypt(plaintext).write(to: accountsURL, options: .atomic)
            return true
        } catch {
            print("Found It! could not save account records: \\(error.localizedDescription)")
            return false
        }
    }

    private func savePassword(_ password: String, for username: String) -> Bool {
        guard let passwordData = password.data(using: .utf8) else { return false }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: username,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            kSecValueData as String: passwordData
        ]
        let status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: passwordData] as CFDictionary)
        if status == errSecSuccess { return true }
        guard status == errSecItemNotFound else { return false }
        return SecItemAdd(query as CFDictionary, nil) == errSecSuccess
    }

    private func passwordMatches(_ password: String, for username: String) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: username,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let storedData = result as? Data,
              let storedPassword = String(data: storedData, encoding: .utf8) else {
            return false
        }
        return storedPassword == password
    }

    private func deletePassword(for username: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: username
        ]
        SecItemDelete(query as CFDictionary)
    }

    private static func loadOrCreateDatabaseKey() -> SymmetricKey? {
        let service = Bundle.main.bundleIdentifier ?? "FoundIt.LocalAccounts"
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: "foundit.database-encryption-key",
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var result: CFTypeRef?
        if SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
           let data = result as? Data {
            return SymmetricKey(data: data)
        }

        let key = SymmetricKey(size: .bits256)
        let keyData = key.withUnsafeBytes { Data($0) }
        var addQuery = query
        addQuery.removeValue(forKey: kSecReturnData as String)
        addQuery.removeValue(forKey: kSecMatchLimit as String)
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        addQuery[kSecValueData as String] = keyData
        guard SecItemAdd(addQuery as CFDictionary, nil) == errSecSuccess else { return nil }
        return key
    }

    func signUp(
        username: String,
        password: String,
        role requestedRole: AppRole,
        moderatorApprovalCode: String
    ) -> AuthenticationResult {
        let normalizedUsername = username.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard normalizedUsername.count >= 3,
              normalizedUsername.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" }),
              password.count >= 10 else {
            return .invalidInput
        }
        if requestedRole == .moderator && !isValidModeratorApprovalCode(moderatorApprovalCode) {
            return .moderatorApprovalRequired
        }
        guard accountRoles[normalizedUsername] == nil else { return .usernameAlreadyExists }
        guard savePassword(password, for: normalizedUsername) else { return .storageFailure }

        accountRoles[normalizedUsername] = requestedRole
        guard saveAccounts() else {
            accountRoles.removeValue(forKey: normalizedUsername)
            deletePassword(for: normalizedUsername)
            return .storageFailure
        }

        currentUsername = normalizedUsername
        role = requestedRole
        return .success
    }

    func signIn(username: String, password: String, expectedRole: AppRole) -> AuthenticationResult {
        let normalizedUsername = username.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard let accountRole = accountRoles[normalizedUsername],
              accountRole == expectedRole,
              passwordMatches(password, for: normalizedUsername) else {
            return .invalidCredentials
        }
        currentUsername = normalizedUsername
        role = accountRole
        return .success
    }

    func signOut() {
        currentUsername = nil
        role = .regularUser
    }

    // MARK: Item operations

    var visibleItems: [FoundItem] {
        guard role == .regularUser, let currentUsername else { return items }
        return items.filter {
            $0.kind == .found || $0.reportedByUsername == currentUsername
        }
    }

    func add(_ item: FoundItem) {
        guard role == .regularUser, let currentUsername else { return }
        var ownedItem = item
        ownedItem.reportedByUsername = currentUsername
        items.insert(ownedItem, at: 0)
    }

    func update(_ updatedItem: FoundItem) {
        guard let index = items.firstIndex(where: { $0.id == updatedItem.id }) else {
            return
        }

        items[index] = updatedItem
    }

    func delete(_ item: FoundItem) {
        guard role == .moderator else { return }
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

    private func meaningfulTokens(_ value: String) -> Set<String> {
        let genericTerms: Set<String> = ["iphone", "phone", "smartphone", "model", "series", "item", "device", "lost", "found", "the", "and", "with", "black", "white"]
        return Set(
            value.lowercased()
                .split { !$0.isLetter && !$0.isNumber }
                .map(String.init)
                .filter {
                    ($0.count >= 3 || $0.allSatisfy(\.isNumber)) &&
                    !genericTerms.contains($0)
                }
        )
    }

    private func matchScore(lost: FoundItem, found: FoundItem) -> Int {
        var score = 0

        let lostCategory = normalised(lost.category)
        let foundCategory = normalised(found.category)
        if !lostCategory.isEmpty && lostCategory == foundCategory {
            score += 20
        }

        let lostColour = normalised(lost.colour)
        let foundColour = normalised(found.colour)
        let matchingColour = !lostColour.isEmpty && lostColour == foundColour
        if matchingColour {
            score += 20
        }

        let lostLocation = normalised(lost.location)
        let foundLocation = normalised(found.location)
        if !lostLocation.isEmpty && !foundLocation.isEmpty &&
            (lostLocation == foundLocation ||
             lostLocation.contains(foundLocation) ||
             foundLocation.contains(lostLocation)) {
            score += 15
        }

        let dayDifference = abs(
            Calendar.current.dateComponents(
                [.day],
                from: lost.date,
                to: found.date
            ).day ?? 999
        )
        if dayDifference == 0 {
            score += 10
        } else if dayDifference <= 2 {
            score += 7
        } else if dayDifference <= 7 {
            score += 4
        }

        let nameOverlap = meaningfulTokens(lost.name).intersection(meaningfulTokens(found.name))
        let detailOverlap = meaningfulTokens(lost.details).intersection(meaningfulTokens(found.details))
        if !nameOverlap.isEmpty {
            score += 25
        }
        if !detailOverlap.isEmpty {
            score += min(20, detailOverlap.count * 5)
        }

        // Require a specific shared word in the item names. Shared location,
        // category, or generic description text alone is not enough to suggest a match.
        guard !nameOverlap.isEmpty else {
            return 0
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

    func submitClaim(itemID: UUID, answer: String, ownerPhotoData: Data?) -> ClaimSubmissionResult {
        guard role == .regularUser,
              var item = items.first(where: { $0.id == itemID }),
              item.kind == .found,
              let claimantName = currentUsername,
              item.reportedByUsername != claimantName,
              item.status == .open || item.status == .claimPending else {
            return .itemUnavailable
        }

        let existingClaimIsActive = (item.claimSubmissions ?? []).contains {
            $0.claimantName == claimantName &&
            ($0.status == .pending || $0.status == .approved)
        }
        guard !existingClaimIsActive else { return .itemUnavailable }
        let cleanedAnswer = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !(item.verificationQuestion ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .missingVerificationQuestion
        }
        guard !item.privateAnswer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .missingPrivateAnswer
        }
        guard !cleanedAnswer.isEmpty else { return .emptyAnswer }

        var submissions = item.claimSubmissions ?? []
        submissions.append(ClaimSubmission(claimantName: claimantName, answer: cleanedAnswer, ownerPhotoData: ownerPhotoData))
        item.claimSubmissions = submissions
        item.status = .claimPending
        item.handoverToken = nil
        update(item)

        return .submitted
    }

    func approveClaim(itemID: UUID, claimID: UUID) {
        guard role == .moderator,
              var item = items.first(where: { $0.id == itemID }),
              item.status == .claimPending,
              var submissions = item.claimSubmissions,
              let selectedIndex = submissions.firstIndex(where: { $0.id == claimID && $0.status == .pending }) else {
            return
        }

        let otherPendingClaims = submissions.filter {
            $0.status == .pending && $0.id != claimID
        }
        for index in submissions.indices {
            submissions[index].status = index == selectedIndex ? .approved : .rejected
        }
        item.claimSubmissions = submissions
        item.status = .claimApproved
        item.handoverToken = nil
        update(item)
        ClaimNotificationScheduler.schedule(
            title: "Claim approved",
            message: "Your claim for \(item.name) was approved. A moderator must still verify your identity before handover.",
            identifier: claimID.uuidString
        )
        for rejectedClaim in otherPendingClaims {
            ClaimNotificationScheduler.schedule(
                title: "Claim update",
                message: "Another claimant's evidence was approved for \(item.name). Your claim was not approved.",
                identifier: rejectedClaim.id.uuidString
            )
        }
    }

    func rejectClaim(itemID: UUID, claimID: UUID) {
        guard role == .moderator,
              var item = items.first(where: { $0.id == itemID }),
              item.status == .claimPending,
              var submissions = item.claimSubmissions,
              let selectedIndex = submissions.firstIndex(where: { $0.id == claimID && $0.status == .pending }) else {
            return
        }

        submissions[selectedIndex].status = .rejected
        item.claimSubmissions = submissions
        ClaimNotificationScheduler.schedule(
            title: "Claim update",
            message: "Your claim for \(item.name) was not approved. Contact a moderator if you need more information.",
            identifier: claimID.uuidString
        )
        if !submissions.contains(where: { $0.status == .pending }) {
            item.status = .open
        }
        update(item)
    }

    func verifyClaimantIdentity(itemID: UUID) {
        guard role == .moderator,
              var item = items.first(where: { $0.id == itemID }),
              item.status == .claimApproved,
              item.claimSubmissions?.contains(where: { $0.status == .approved }) == true else {
            return
        }
        item.status = .moderatorVerified
        item.handoverToken = UUID().uuidString
        update(item)
        if let approvedClaim = item.claimSubmissions?.first(where: { $0.status == .approved }) {
            ClaimNotificationScheduler.schedule(
                title: "Identity verified",
                message: "A moderator verified your claim for \(item.name). Contact school staff to complete the handover.",
                identifier: "\(approvedClaim.id.uuidString)-identity"
            )
        }
    }

    // MARK: Feature 9 — unclaimed item management

    func archive(_ item: FoundItem) {
        guard role == .moderator, item.isExpired else { return }

        // VARIABLE updated: Working copy of an item; fields are changed and then saved back through update().
        var updated = item
        updated.status = .archived
        update(updated)
    }

    // MARK: Feature 11 — QR handover

    func handoverPassToken(for itemID: UUID) -> String? {
        guard role == .regularUser,
              let username = currentUsername,
              let item = items.first(where: { $0.id == itemID }),
              item.status == .moderatorVerified,
              item.claimSubmissions?.contains(where: {
                  $0.claimantName == username && $0.status == .approved
              }) == true else {
            return nil
        }

        return item.handoverToken
    }

    func prepareHandover(for itemID: UUID) -> String? {
        guard role == .moderator,
              let item = items.first(where: { $0.id == itemID }),
              item.status == .moderatorVerified else {
            return nil
        }

        return item.handoverToken
    }

    func submitClaimAppeal(itemID: UUID, claimID: UUID, message: String) -> Bool {
        let cleanedMessage = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard role == .regularUser,
              let username = currentUsername,
              !cleanedMessage.isEmpty,
              var item = items.first(where: { $0.id == itemID }),
              var claims = item.claimSubmissions,
              let index = claims.firstIndex(where: {
                  $0.id == claimID &&
                  $0.claimantName == username &&
                  $0.status == .rejected &&
                  $0.appealSubmittedAt == nil
              }) else {
            return false
        }

        claims[index].appealMessage = cleanedMessage
        claims[index].appealSubmittedAt = Date()
        item.claimSubmissions = claims
        update(item)
        ClaimNotificationScheduler.schedule(
            title: "Review requested",
            message: "Your request about the claim decision for \(item.name) was saved for moderator review.",
            identifier: "\(claimID.uuidString)-appeal"
        )
        return true
    }

    func acknowledgeClaimAppeal(itemID: UUID, claimID: UUID) {
        guard role == .moderator,
              var item = items.first(where: { $0.id == itemID }),
              var claims = item.claimSubmissions,
              let index = claims.firstIndex(where: {
                  $0.id == claimID && $0.appealSubmittedAt != nil && $0.appealReviewedAt == nil
              }) else {
            return
        }

        claims[index].appealReviewedAt = Date()
        item.claimSubmissions = claims
        update(item)
    }

    func confirmHandover(itemID: UUID, token: String) -> Bool {
        guard role == .moderator,
              let item = items.first(where: { $0.id == itemID }),
              item.status == .moderatorVerified,
              let savedToken = item.handoverToken,
              savedToken == token else {
            return false
        }

        var updated = item
        updated.status = .returned
        updated.returnedAt = Date()
        updated.handoverToken = nil
        update(updated)
        return true
    }

    func confirmHandover(token: String) -> Bool {
        guard let item = items.first(where: {
            $0.status == .moderatorVerified && $0.handoverToken == token
        }) else {
            return false
        }
        return confirmHandover(itemID: item.id, token: token)
    }
}
