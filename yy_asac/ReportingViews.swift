import SwiftUI
import Combine
import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit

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