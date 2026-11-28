import SwiftUI
import Combine
import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit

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