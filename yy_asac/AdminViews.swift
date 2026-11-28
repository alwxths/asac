import SwiftUI
import Combine
import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit

//     Includes claim review and Feature 9 unclaimed-item review.
// ============================================================

struct ClaimReviewSelection: Identifiable {
    let itemID: UUID
    let claimID: UUID
    let claimantName: String
    let approving: Bool
    var id: UUID { claimID }
}

struct AdminView: View {
    @EnvironmentObject private var store: FoundItStore
    @State private var selectedDecision: ClaimReviewSelection?
    @State private var showingDecisionConfirmation = false
    @State private var identityVerificationItemID: UUID?
    @State private var showingIdentityVerificationConfirmation = false

    private var pendingClaims: [FoundItem] {
        store.items.filter { item in
            item.status == .claimPending &&
            (item.claimSubmissions ?? []).contains(where: { $0.status == .pending })
        }
    }

    private var itemsWithAppeals: [FoundItem] {
        store.items.filter { item in
            (item.claimSubmissions ?? []).contains {
                $0.appealMessage != nil && $0.appealReviewedAt == nil
            }
        }
    }

    private var approvedClaims: [FoundItem] {
        store.items.filter { item in
            item.status == .claimApproved &&
            (item.claimSubmissions ?? []).contains(where: { $0.status == .approved })
        }.sorted { $0.createdAt > $1.createdAt }
    }

    private var returnedItems: [FoundItem] {
        store.items.filter { $0.status == .returned }
            .sorted { ($0.returnedAt ?? $0.createdAt) > ($1.returnedAt ?? $1.createdAt) }
    }

    private var expiredItems: [FoundItem] {
        store.items.filter { $0.isExpired }.sorted { $0.createdAt > $1.createdAt }
    }


    var body: some View {
        NavigationStack {
            List {
                Section("Claims requiring moderator review") {
                    if pendingClaims.isEmpty {
                        Text("No claims awaiting review.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(pendingClaims) { item in
                            VStack(alignment: .leading, spacing: 10) {
                                Text(item.name)
                                    .font(.headline)
                                Text("Finder's question: \(item.verificationQuestion ?? "Not set")")
                                    .font(.subheadline)
                                Text("Private answer: \(item.privateAnswer)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text("Compare each answer, verify the claimant's identity and item details, then approve only one claimant.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)

                                ForEach((item.claimSubmissions ?? []).filter { $0.status == .pending }) { claim in
                                    VStack(alignment: .leading, spacing: 6) {
                                        HStack {
                                            Text(claim.claimantName)
                                                .font(.subheadline.bold())
                                            Spacer()
                                            StatusBadge(title: claim.status.rawValue, color: claim.status.badgeColor)
                                        }
                                        Text("Answer: \(claim.answer)")
                                        Text("Submitted \(claim.submittedAt.formatted(date: .abbreviated, time: .shortened))")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                        PhotoClaimComparisonView(
                                            foundPhotoData: item.referencePhotoData,
                                            ownerPhotoData: claim.ownerPhotoData
                                        )
                                        HStack {
                                            Button("Approve") {
                                                selectedDecision = ClaimReviewSelection(
                                                    itemID: item.id,
                                                    claimID: claim.id,
                                                    claimantName: claim.claimantName,
                                                    approving: true
                                                )
                                                showingDecisionConfirmation = true
                                            }
                                            .buttonStyle(.borderedProminent)

                                            Button("Reject", role: .destructive) {
                                                selectedDecision = ClaimReviewSelection(
                                                    itemID: item.id,
                                                    claimID: claim.id,
                                                    claimantName: claim.claimantName,
                                                    approving: false
                                                )
                                                showingDecisionConfirmation = true
                                            }
                                            .buttonStyle(.bordered)
                                        }
                                    }
                                    .padding()
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                                }
                            }
                            .padding(.vertical, 6)
                        }
                    }
                }

                Section("Claim decision review requests") {
                    if itemsWithAppeals.isEmpty {
                        Text("No review requests.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(itemsWithAppeals) { item in
                            ForEach((item.claimSubmissions ?? []).filter {
                                $0.appealMessage != nil && $0.appealReviewedAt == nil
                            }) { claim in
                                VStack(alignment: .leading, spacing: 8) {
                                    Text(item.name)
                                        .font(.headline)
                                    Text("Request from \(claim.claimantName)")
                                        .font(.subheadline.weight(.semibold))
                                    Text(claim.appealMessage ?? "")
                                        .font(.body)
                                    Text("Sent \((claim.appealSubmittedAt ?? claim.submittedAt).formatted(date: .abbreviated, time: .shortened))")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Button("Mark reviewed") {
                                        store.acknowledgeClaimAppeal(itemID: item.id, claimID: claim.id)
                                    }
                                    .buttonStyle(.bordered)
                                }
                                .padding(.vertical, 6)
                            }
                        }
                    }
                }

                Section("Claimed items • verify before handover") {
                    if approvedClaims.isEmpty {
                        Text("No approved claims are waiting for in-person verification.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(approvedClaims) { item in
                            VStack(alignment: .leading, spacing: 10) {
                                Label(item.name, systemImage: "checkmark.seal.fill")
                                    .font(.headline)
                                    .foregroundStyle(.green)
                                if let claim = item.claimSubmissions?.first(where: { $0.status == .approved }) {
                                    Text("Approved claimant: \\(claim.claimantName)")
                                        .font(.subheadline)
                                    Text("Meet the claimant, check their school identity, and confirm the item physically before enabling the QR handover.")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Button("Confirm identity in person") {
                                        identityVerificationItemID = item.id
                                        showingIdentityVerificationConfirmation = true
                                    }
                                    .buttonStyle(.borderedProminent)
                                }
                            }
                            .padding(.vertical, 6)
                        }
                    }
                }

                Section("Returned items • handover complete") {
                    if returnedItems.isEmpty {
                        Text("No items have been handed over yet.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(returnedItems) { item in
                            VStack(alignment: .leading, spacing: 5) {
                                Label(item.name, systemImage: "checkmark.circle.fill")
                                    .font(.headline)
                                    .foregroundStyle(.green)
                                if let claim = item.claimSubmissions?.first(where: { $0.status == .approved }) {
                                    Text("Returned to \(claim.claimantName)")
                                        .font(.subheadline)
                                }
                                Text("Handover completed \((item.returnedAt ?? item.createdAt).formatted(date: .abbreviated, time: .shortened))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }

                Section("Unclaimed items • 30-day review") {
                    if expiredItems.isEmpty {
                        Text("No open found items have reached the 30-day review period.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(expiredItems) { item in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(item.name).font(.headline)
                                Text("Reported \(item.createdAt.formatted(date: .abbreviated, time: .omitted)) • \(item.location)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Button("Archive item", role: .destructive) {
                                    store.archive(item)
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                    }
                }


            }
            .navigationTitle("Moderator")
            .toolbar { EditButton() }
            .alert(
                selectedDecision?.approving == true ? "Approve this claimant?" : "Reject this claim?",
                isPresented: $showingDecisionConfirmation
            ) {
                Button(
                    selectedDecision?.approving == true ? "Confirm approval" : "Confirm rejection",
                    role: selectedDecision?.approving == true ? .destructive : nil
                ) {
                    guard let selection = selectedDecision else { return }
                    if selection.approving {
                        store.approveClaim(itemID: selection.itemID, claimID: selection.claimID)
                    } else {
                        store.rejectClaim(itemID: selection.itemID, claimID: selection.claimID)
                    }
                    selectedDecision = nil
                }
                Button("Cancel", role: .cancel) {
                    selectedDecision = nil
                }
            } message: {
                Text("Compare the claimant's answer and photo evidence with the private details supplied by the finder. Identity checks happen in person in the next step.")
            }
            .confirmationDialog(
                "Confirm the claimant's identity in person?",
                isPresented: $showingIdentityVerificationConfirmation,
                titleVisibility: .visible
            ) {
                Button("Verify and enable QR handover") {
                    if let identityVerificationItemID {
                        store.verifyClaimantIdentity(itemID: identityVerificationItemID)
                    }
                    identityVerificationItemID = nil
                }
                Button("Cancel", role: .cancel) {
                    identityVerificationItemID = nil
                }
            } message: {
                Text("Only continue after checking the approved claimant's school identity and the physical item in person.")
            }
        }
    }
}

private struct PhotoClaimComparisonView: View {
    let foundPhotoData: Data?
    let ownerPhotoData: Data?
    @State private var similarityDistance: Float?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Private photo evidence")
                .font(.caption.bold())

            HStack(alignment: .top, spacing: 10) {
                evidenceColumn(title: "Finder photo", data: foundPhotoData)
                evidenceColumn(title: "Owner photo", data: ownerPhotoData)
            }

            if let foundPhotoData, let ownerPhotoData {
                if let similarityDistance {
                    Text("On-device visual similarity distance: \(similarityDistance, format: .number.precision(.fractionLength(2))). Lower distances indicate greater visual similarity. Use this only as a review aid.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Comparing photos on this device…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("A comparison needs both photos. The moderator can continue reviewing the written evidence.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .task(id: photoTaskID) {
            guard let foundPhotoData, let ownerPhotoData else {
                similarityDistance = nil
                return
            }
            similarityDistance = await VisionPhotoMatcher.distance(
                between: foundPhotoData,
                and: ownerPhotoData
            )
        }
    }

    private var photoTaskID: String {
        "\(foundPhotoData?.count ?? 0)-\(ownerPhotoData?.count ?? 0)"
    }

    @ViewBuilder
    private func evidenceColumn(title: String, data: Data?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption2).foregroundStyle(.secondary)
            if let data, let image = UIImage(data: data) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity)
                    .frame(height: 120)
                    .background(.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            } else {
                ContentUnavailableView("No photo", systemImage: "photo")
                    .frame(maxWidth: .infinity)
                    .frame(height: 120)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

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