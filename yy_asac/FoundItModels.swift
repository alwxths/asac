import SwiftUI
import Combine
import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit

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
    case moderatorVerified = "Identity Verified"
    case returned = "Returned"
    case archived = "Archived"

    // VARIABLE id: Unique identifier for this item/option; UUID prevents two records from accidentally sharing the same identity.
    var id: String { rawValue }
}

enum AppRole: String, CaseIterable, Identifiable, Codable {
    case regularUser = "Regular user"
    case moderator = "Moderator"

    var id: String { rawValue }
}

enum ClaimSubmissionStatus: String, Codable {
    case pending = "Pending review"
    case approved = "Approved"
    case rejected = "Rejected"
}

struct ClaimSubmission: Identifiable, Codable {
    var id: UUID = UUID()
    var claimantName: String
    var answer: String
    var submittedAt: Date = Date()
    var status: ClaimSubmissionStatus = .pending
    var ownerPhotoData: Data? = nil
    var appealMessage: String? = nil
    var appealSubmittedAt: Date? = nil
    var appealReviewedAt: Date? = nil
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
    // Optional properties preserve decoding of records saved by earlier app versions.
    var verificationQuestion: String? = nil
    var claimSubmissions: [ClaimSubmission]? = nil
    var referencePhotoData: Data? = nil
    var reportedByUsername: String? = nil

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

enum AuthenticationResult {
    case success
    case invalidCredentials
    case usernameAlreadyExists
    case invalidInput
    case storageFailure
    case moderatorApprovalRequired
}

enum ClaimSubmissionResult {
    case submitted
    case itemUnavailable
    case missingVerificationQuestion
    case missingPrivateAnswer
    case missingClaimantName
    case emptyAnswer
}
