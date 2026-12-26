import SwiftUI

struct CustomStudyRequest: Identifiable {
    let id = UUID()
    let deck: Deck
}
struct CustomStudyView: View {
    @ObservedObject var model: StudyModel
    let request: CustomStudyRequest
    @Environment(\.dismiss) private var dismiss
    @State private var action = "newLimitDelta"
    @State private var amount = 1
    @State private var initialLimits: [String: Int] = [:]
    @State private var availableLimits: [String: Int] = [:]
    @State private var limit = 100
    @State private var include = ""
    @State private var exclude = ""
    @State private var choosingIncludeTags = false
    @State private var choosingExcludeTags = false
    @State private var kind = "CRAM_KIND_NEW"
    @State private var available = ""
    @State private var deckTags: [String]?
    @State private var loaded = false
    @State private var busy = false
    @State private var error: String?
    private let actions = [("newLimitDelta", AppText.localized("今日の新規カード上限を増やす")), ("reviewLimitDelta", AppText.localized("今日の復習上限を増やす")), ("forgotDays", AppText.localized("最近忘れたカードを復習")), ("reviewAheadDays", AppText.localized("先の日付のカードを復習")), ("previewDays", AppText.localized("最近追加したカードをプレビュー")), ("cram", AppText.localized("状態・タグで選んで学習"))]
    var body: some View {
        NavigationStack {
            Form {
                Section(request.deck.name) {
                    Picker(AppText.localized("学習方法"), selection: $action) { ForEach(actions.filter { usable($0.0) }, id: \.0) { Text($0.1).tag($0.0) } }
                        .accessibilityIdentifier("custom-study-action").onChange(of: action) { _, _ in restoreAmount() }
                    if action == "cram" {
                        Picker(AppText.localized("対象"), selection: $kind) {
                            Text(AppText.localized("新規")).tag("CRAM_KIND_NEW"); Text(AppText.localized("期日到来")).tag("CRAM_KIND_DUE")
                            Text(AppText.localized("復習")).tag("CRAM_KIND_REVIEW"); Text(AppText.localized("すべて（予定を変更しない）")).tag("CRAM_KIND_ALL")
                        }
                        Stepper(AppText.localized("最大 \(limit)枚"), value: $limit, in: 1...10000)
                        Button { choosingIncludeTags = true } label: {
                            LabeledContent(AppText.localized("タグを含める"), value: include.isEmpty ? AppText.localized("なし") : include)
                        }.accessibilityIdentifier("custom-study-include-tags")
                        TextField(AppText.localized("含めるタグ（空白区切り）"), text: $include)
                        Button { choosingExcludeTags = true } label: {
                            LabeledContent(AppText.localized("検索対象から除外"), value: exclude.isEmpty ? AppText.localized("なし") : exclude)
                        }.accessibilityIdentifier("custom-study-exclude-tags")
                        TextField(AppText.localized("除外するタグ（空白区切り）"), text: $exclude)
                    } else {
                    Stepper(action.hasSuffix("Delta") ? AppText.localized("\(amount)枚") : AppText.localized("\(amount)日"), value: $amount, in: action.hasSuffix("Delta") ? -9999...9999 : 1...9999).accessibilityIdentifier("custom-study-amount")
                    }
                    if !available.isEmpty { Text(available).foregroundStyle(.secondary) }
                }
                if busy { ProgressView() }
            }
            .disabled(busy)
            .studyThemeSurface().navigationTitle(AppText.localized("カスタム学習"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(AppText.localized("キャンセル")) { dismiss() }.disabled(busy) }
                ToolbarItem(placement: .confirmationAction) { Button(AppText.localized("作成")) { perform() }.disabled(busy || !loaded || (action != "cram" && amount == 0)).accessibilityIdentifier("custom-study-create") }
            }
            .sheet(isPresented: $choosingIncludeTags) {
                let current = include.split(whereSeparator: \.isWhitespace).map(String.init)
                TagSelectionView(model: model, dialogType: .customStudyTags, noteIDs: [], extraCheckedTags: current, candidates: deckTags) { checked, _ in
                    include = checked.joined(separator: " ")
                }
            }
            .sheet(isPresented: $choosingExcludeTags) {
                let current = exclude.split(whereSeparator: \.isWhitespace).map(String.init)
                TagSelectionView(model: model, dialogType: .customStudyTags, noteIDs: [], extraCheckedTags: current, candidates: deckTags) { checked, _ in
                    exclude = checked.joined(separator: " ")
                }
            }
            .task {
                do {
                    let defaults = try await model.engine.call("SchedulerService.CustomStudyDefaults", ["deckId": request.deck.id])
                    func count(_ keys: String...) -> Int { keys.reduce(0) { $0 + (defaults[$1] as? Int ?? 0) } }
                    deckTags = (defaults["tags"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }
                    // The collection remembers the tags chosen last for this deck.
                    func remembered(_ key: String) -> String {
                        (defaults["tags"] as? [[String: Any]] ?? []).filter { $0[key] as? Bool == true }.compactMap { $0["name"] as? String }.joined(separator: " ")
                    }
                    include = remembered("include"); exclude = remembered("exclude")
                    initialLimits = ["newLimitDelta": count("extendNew"), "reviewLimitDelta": count("extendReview")]
                    availableLimits = ["newLimitDelta": count("availableNew", "availableNewInChildren"), "reviewLimitDelta": count("availableReview", "availableReviewInChildren")]
                    available = AppText.localized("利用できる新規: \(availableLimits["newLimitDelta"] ?? 0)枚、復習: \(availableLimits["reviewLimitDelta"] ?? 0)枚")
                    if !usable(action), let first = actions.first(where: { usable($0.0) }) { action = first.0 }
                    restoreAmount()
                    loaded = true
                } catch { self.error = error.localizedDescription }
            }
            .alert(AppText.localized("学習を作成できませんでした"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button(AppText.localized("閉じる"), role: .cancel) { error = nil } } message: { Text(error ?? "") }
        }
    }
    /// Extending a limit is only useful while the deck still has such cards.
    private func usable(_ action: String) -> Bool { availableLimits[action].map { $0 > 0 } ?? true }
    private func preferenceKey(_ action: String) -> String { model.profilePreferenceKey("customStudy." + action) }
    /// Limits continue from the collection's last extension, other studies from the last choice.
    private func restoreAmount() {
        if let value = initialLimits[action] { amount = value }
        else { amount = max(1, UserDefaults.standard.object(forKey: preferenceKey(action)) as? Int ?? 1) }
        limit = max(1, UserDefaults.standard.object(forKey: preferenceKey("cram")) as? Int ?? 100)
    }
    private func perform() {
        busy = true
        Task {
            defer { busy = false }
            do {
                var input: [String: Any] = ["deckId": request.deck.id]
                if action == "cram" {
                    input["cram"] = ["kind": kind, "cardLimit": limit, "tagsToInclude": include.split(whereSeparator: \.isWhitespace).map(String.init), "tagsToExclude": exclude.split(whereSeparator: \.isWhitespace).map(String.init)]
                } else { input[action] = amount }
                try await model.engine.backup()
                _ = try await model.engine.call("SchedulerService.CustomStudy", input)
                if initialLimits[action] == nil { UserDefaults.standard.set(action == "cram" ? limit : amount, forKey: preferenceKey(action)) }
                model.refreshAfterEditing()
                dismiss()
            } catch { self.error = error.localizedDescription }
        }
    }
}

struct FilteredDeckRequest: Identifiable {
    let id = UUID()
    var deckID = "0"
    var initialSearch: String? = nil
}
struct FilteredDeckView: View {
    @ObservedObject var model: StudyModel
    let request: FilteredDeckRequest
    @Environment(\.dismiss) private var dismiss
    @State private var raw: [String: Any] = [:]
    @State private var config: [String: Any] = [:]
    @State private var name = ""
    @State private var query = "is:due"
    @State private var secondQuery = ""
    @State private var secondEnabled = false
    @State private var limit = 100
    @State private var secondLimit = 100
    @State private var order = 0
    @State private var secondOrder = 0
    @State private var labels: [String] = []
    @State private var reschedule = true
    @State private var allowEmpty = false
    @State private var again = 60
    @State private var hard = 600
    @State private var good = 0
    @State private var busy = false
    @State private var loaded = false
    @State private var showingHelp = false
    @State private var error: String?
    private let orders = ["OLDEST_REVIEWED_FIRST", "RANDOM", "INTERVALS_ASCENDING", "INTERVALS_DESCENDING", "LAPSES", "ADDED", "DUE", "REVERSE_ADDED", "RETRIEVABILITY_ASCENDING", "RETRIEVABILITY_DESCENDING", "RELATIVE_OVERDUENESS"]
    var body: some View {
        NavigationStack {
            Form {
                TextField(AppText.localized("デッキ名"), text: $name).accessibilityIdentifier("filtered-name")
                Section(AppText.localized("検索条件")) {
                    TextField(AppText.localized("検索"), text: $query).textInputAutocapitalization(.never).autocorrectionDisabled().accessibilityIdentifier("filtered-search")
                    Stepper(AppText.localized("上限 \(limit)枚"), value: $limit, in: 1...100000)
                    orderPicker($order)
                }
                Toggle(AppText.localized("2つ目の検索条件"), isOn: $secondEnabled).accessibilityIdentifier("filtered-second")
                if secondEnabled {
                    Section(AppText.localized("2つ目の検索条件")) {
                        TextField(AppText.localized("検索"), text: $secondQuery).textInputAutocapitalization(.never).autocorrectionDisabled()
                        Stepper(AppText.localized("上限 \(secondLimit)枚"), value: $secondLimit, in: 1...100000)
                        orderPicker($secondOrder)
                    }
                }
                Toggle(AppText.localized("解答に基づいて学習予定を更新"), isOn: $reschedule)
                if !reschedule {
                    Stepper(AppText.localized("もう一度: \(again)秒"), value: $again, in: 0...86400)
                    Stepper(AppText.localized("難しい: \(hard)秒"), value: $hard, in: 0...86400)
                    Stepper(AppText.localized("普通: \(good)秒（0で元のデッキに戻す）"), value: $good, in: 0...86400)
                }
                Toggle(AppText.localized("カードがなくても作成"), isOn: $allowEmpty).accessibilityIdentifier("filtered-allow-empty")
                Section {
                    Button(AppText.localized("検索条件のヘルプ"), systemImage: "questionmark.circle") {
                        showingHelp = true
                    }.accessibilityIdentifier("filtered-help")
                }
                if busy { ProgressView() }
            }
            .disabled(busy || !loaded)
            .studyThemeSurface().navigationTitle(AppText.localized("フィルターデッキ"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(AppText.localized("キャンセル")) { dismiss() }.disabled(busy).accessibilityIdentifier("filtered-cancel") }
                ToolbarItem(placement: .confirmationAction) { Button(AppText.localized("構築")) { save() }.disabled(busy || !loaded || name.isEmpty).accessibilityIdentifier("filtered-build") }
            }
            .task { await load() }
            .alert(AppText.localized("検索条件のヘルプ"), isPresented: $showingHelp) {
                Button(AppText.localized("閉じる"), role: .cancel) {}
            } message: {
                Text(AppText.localized("is:due（期日到来）、is:new（新規）、is:review（復習）、deck:\"デッキ名\"、tag:タグ名、prop:ivl>=10 などの検索式を組み合わせて抽出できます。"))
            }
            .alert(AppText.localized("構築できませんでした"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button(AppText.localized("閉じる"), role: .cancel) { error = nil } } message: { Text(error ?? "") }
        }
    }
    private func orderPicker(_ selection: Binding<Int>) -> some View {
        Picker(AppText.localized("抽出順"), selection: selection) { ForEach(orders.indices, id: \.self) { Text(labels.indices.contains($0) ? labels[$0] : orders[$0]).tag($0) } }
    }
    private func load() async {
        do {
            raw = try await model.engine.call("DecksService.GetOrCreateFilteredDeck", ["did": request.deckID])
            config = raw["config"] as? [String: Any] ?? [:]
            name = raw["name"] as? String ?? AppText.localized("フィルターデッキ")
            labels = try await model.engine.call("DecksService.FilteredDeckOrderLabels")["vals"] as? [String] ?? []
            let terms = config["searchTerms"] as? [[String: Any]] ?? []
            if let first = terms.first { query = first["search"] as? String ?? ""; limit = first["limit"] as? Int ?? 100; order = orders.firstIndex(of: first["order"] as? String ?? "") ?? 0 }
            if terms.count > 1 { let term = terms[1]; secondEnabled = request.deckID != "0"; secondQuery = term["search"] as? String ?? ""; secondLimit = term["limit"] as? Int ?? 100; secondOrder = orders.firstIndex(of: term["order"] as? String ?? "") ?? 0 }
            // An explicit empty browser search means all cards; nil keeps the
            // engine defaults. Never replace an existing deck's stored query.
            if request.deckID == "0", let initialSearch = request.initialSearch {
                query = initialSearch
                secondEnabled = false
                secondQuery = ""
            }
            reschedule = config["reschedule"] as? Bool ?? false
            allowEmpty = raw["allowEmpty"] as? Bool ?? false
            again = config["previewAgainSecs"] as? Int ?? 0; hard = config["previewHardSecs"] as? Int ?? 0; good = config["previewGoodSecs"] as? Int ?? 0
            loaded = true
        } catch { self.error = error.localizedDescription }
    }
    private func save() {
        busy = true
        Task {
            defer { busy = false }
            do {
                var terms: [[String: Any]] = [["search": query, "limit": limit, "order": orders[order]]]
                if secondEnabled { terms.append(["search": secondQuery, "limit": secondLimit, "order": orders[secondOrder]]) }
                config["searchTerms"] = terms; config["reschedule"] = reschedule
                config["previewAgainSecs"] = again; config["previewHardSecs"] = hard; config["previewGoodSecs"] = good
                raw["name"] = name; raw["config"] = config; raw["allowEmpty"] = allowEmpty
                try await model.engine.backup()
                let result = try await model.engine.call("DecksService.AddOrUpdateFilteredDeck", raw)
                _ = try await model.engine.call("SchedulerService.RebuildFilteredDeck", ["did": result["id"] as? String ?? request.deckID])
                model.refreshAfterEditing()
                dismiss()
            } catch { self.error = error.localizedDescription }
        }
    }
}
