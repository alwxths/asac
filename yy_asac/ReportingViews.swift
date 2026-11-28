import SwiftUI
import Combine
import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit
import PhotosUI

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
    @State private var verificationQuestion = ""
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var photoData: Data?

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
                    kind == .lost ? "Date and time last seen" : "Date and time found",
                    selection: $date,
                    displayedComponents: [.date, .hourAndMinute]
                )

                TextField("Description", text: $details, axis: .vertical)
                    .lineLimit(3...6)

                if kind == .lost {
                    PhotosPicker(selection: $selectedPhoto, matching: .images) {
                        Label(photoData == nil ? "Add a photo of your lost item" : "Change lost-item photo", systemImage: "photo")
                    }
                    Text("Optional private ownership evidence. Only moderators see this photo.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if let photoData, let image = UIImage(data: photoData) {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 180)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                }
            }

            if kind == .found {
                Section {
                    TextField("Question for the owner", text: $verificationQuestion, axis: .vertical)
                        .lineLimit(2...4)
                    TextField("Answer only the owner should know", text: $privateAnswer)
                        .textContentType(.none)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    Text("Ask about one specific feature, such as a mark, contents, or keychain. Keep the answer private. A moderator will compare it with each claimant's response.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("Private ownership check")
                } footer: {
                    Text("The question is shown to claimants. The answer stays private and is visible to moderators reviewing claims.")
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
                        privateAnswer: privateAnswer.trimmingCharacters(in: .whitespacesAndNewlines),
                        verificationQuestion: verificationQuestion.trimmingCharacters(in: .whitespacesAndNewlines),
                        referencePhotoData: kind == .lost ? photoData : nil
                    )

                    store.add(item)
                    dismiss()
                }
                .disabled(
                    name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                    location.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                    (kind == .found && (
                        privateAnswer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                        verificationQuestion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ))
                )
            }
        }
        .navigationTitle(kind == .lost ? "Report Lost Item" : "Report Found Item")
        .onChange(of: selectedPhoto) { _, selected in
            Task {
                guard let data = try? await selected?.loadTransferable(type: Data.self) else { return }
                photoData = PhotoEvidence.optimizedJPEG(from: data)
            }
        }
    }
}

// ============================================================