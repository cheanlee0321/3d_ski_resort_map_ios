import SwiftUI

struct RecordCategoryLocationSheet: View {
    @Environment(\.dismiss) private var dismiss

    let dialogTitle: String
    let isBatchMode: Bool
    let initialTitle: String
    let initialCategory: String
    let initialResortId: String?
    let initialRegionName: String?
    let initialLocationLabel: String?
    let initialNotes: String?
    let resorts: [ResortItem]
    let languageCode: String
    let strings: AppStrings
    let onConfirm: (RecordMetaEditResult) -> Void

    @State private var titleText: String
    @State private var category: String
    @State private var selectedResortId: String?
    @State private var regionText: String
    @State private var locationText: String
    @State private var notesText: String
    @State private var resortQuery: String = ""

    init(
        dialogTitle: String,
        isBatchMode: Bool,
        initialTitle: String,
        initialCategory: String,
        initialResortId: String?,
        initialRegionName: String?,
        initialLocationLabel: String?,
        initialNotes: String?,
        resorts: [ResortItem],
        languageCode: String,
        strings: AppStrings,
        onConfirm: @escaping (RecordMetaEditResult) -> Void
    ) {
        self.dialogTitle = dialogTitle
        self.isBatchMode = isBatchMode
        self.initialTitle = initialTitle
        self.initialCategory = initialCategory
        self.initialResortId = initialResortId
        self.initialRegionName = initialRegionName
        self.initialLocationLabel = initialLocationLabel
        self.initialNotes = initialNotes
        self.resorts = resorts
        self.languageCode = languageCode
        self.strings = strings
        self.onConfirm = onConfirm

        _titleText = State(initialValue: initialTitle)
        _category = State(initialValue: RecordCategory.normalize(initialCategory, resortId: initialResortId))
        _selectedResortId = State(initialValue: initialResortId)
        _regionText = State(initialValue: initialRegionName ?? "")
        _locationText = State(initialValue: initialLocationLabel ?? "")
        _notesText = State(initialValue: initialNotes ?? "")
    }

    private var filteredResorts: [ResortItem] {
        let q = resortQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let base: [ResortItem]
        if q.isEmpty {
            base = resorts
        } else {
            base = resorts.filter { $0.matchesSearch(q) }
        }
        return Array(base.prefix(35))
    }

    var body: some View {
        NavigationStack {
            Form {
                if !isBatchMode {
                    Section(strings.fieldTitleLabel) {
                        TextField(strings.fieldTitleLabel, text: $titleText)
                    }
                }

                Section(strings.fieldCategoryLabel) {
                    Picker(strings.fieldCategoryLabel, selection: $category) {
                        Text(strings.categoryResort3d).tag(RecordCategory.resort3d)
                        Text(strings.categoryExploreShort).tag(RecordCategory.explore)
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: category) { newCat in
                        if newCat == RecordCategory.explore {
                            selectedResortId = nil
                        }
                    }
                }

                if category == RecordCategory.resort3d && !resorts.isEmpty {
                    Section(strings.fieldResortLabel) {
                        HStack {
                            Image(systemName: "magnifyingglass")
                                .foregroundColor(.secondary)
                            TextField(strings.fieldResortSearchHint, text: $resortQuery)
                            if !resortQuery.isEmpty {
                                Button {
                                    resortQuery = ""
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundColor(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        Button {
                            selectedResortId = nil
                        } label: {
                            HStack {
                                Text(strings.fieldResortNone)
                                    .foregroundColor(.secondary)
                                Spacer()
                                if selectedResortId == nil {
                                    Image(systemName: "checkmark")
                                        .foregroundColor(.accentColor)
                                }
                            }
                        }

                        ForEach(filteredResorts) { resort in
                            Button {
                                selectedResortId = resort.id
                                regionText = resort.regionName
                                locationText = resort.localizedName(for: languageCode)
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(resort.localizedName(for: languageCode))
                                            .foregroundColor(.primary)
                                        if !resort.regionName.isEmpty {
                                            Text(resort.regionName)
                                                .font(.caption)
                                                .foregroundColor(.secondary)
                                        }
                                    }
                                    Spacer()
                                    if selectedResortId == resort.id {
                                        Image(systemName: "checkmark")
                                            .foregroundColor(.accentColor)
                                    }
                                }
                            }
                        }
                    }
                }

                Section {
                    TextField(strings.fieldRegionLabel, text: $regionText)
                    TextField(strings.fieldLocationLabel, text: $locationText)
                }

                if !isBatchMode {
                    Section(strings.fieldNotesLabel) {
                        TextField(strings.fieldNotesLabel, text: $notesText, axis: .vertical)
                            .lineLimit(2...5)
                    }
                }
            }
            .navigationTitle(dialogTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(strings.cancel) {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(strings.save) {
                        let cleanTitle = titleText.trimmingCharacters(in: .whitespacesAndNewlines)
                        let cleanRegion = regionText.trimmingCharacters(in: .whitespacesAndNewlines)
                        let cleanLocation = locationText.trimmingCharacters(in: .whitespacesAndNewlines)
                        let cleanNotes = notesText.trimmingCharacters(in: .whitespacesAndNewlines)
                        let result = RecordMetaEditResult(
                            title: cleanTitle,
                            category: category,
                            resortId: category == RecordCategory.resort3d ? selectedResortId : nil,
                            regionName: cleanRegion.isEmpty ? nil : cleanRegion,
                            locationLabel: cleanLocation.isEmpty ? nil : cleanLocation,
                            notes: cleanNotes.isEmpty ? nil : cleanNotes
                        )
                        onConfirm(result)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
    }
}
