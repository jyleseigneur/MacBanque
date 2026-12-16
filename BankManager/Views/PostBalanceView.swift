import SwiftUI
import Charts
import UniformTypeIdentifiers

/// "Balance des postes…": month × post table compared to budgets, with charts — laid out like RealBank.
struct PostBalanceView: View {
    @ObservedObject var controller: AccountController
    @Environment(\.dismiss) private var dismiss

    @State private var from = Calendar.current.date(from: Calendar.current.dateComponents([.year], from: Date())) ?? Date()
    @State private var to = Date()
    @State private var selected: Set<String> = []
    @State private var pointedOnly = false
    @State private var result: RBKLogic.PostBalance?
    @State private var expanded: Set<String> = []
    @State private var chart: ChartKind?
    @State private var sectoral = false
    @State private var detail: Detail?

    enum ChartKind: Hashable {
        case line(String)
        case month(Int)
        case balance
    }

    struct Detail: Identifiable {
        let id = UUID()
        let title: String
        let operations: [(date: Date, label: String, amount: Double)]
    }

    private var doc: AccountDocument { controller.doc }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let result {
                resultView(result)
            } else {
                filterView
            }
        }
        .padding()
        .frame(width: result == nil ? 640 : 1080, height: result == nil ? 380 : 680)
        .onAppear {
            switch DebugSnapshots.sheet {
            case "balance-result", "balance-month":
                from = DateComponents(calendar: .current, year: 2008, month: 1, day: 1).date!
                to = DateComponents(calendar: .current, year: 2008, month: 6, day: 30).date!
                selected = Set(doc.posts.filter { $0.budget != 0 }.map(\.name))
                compute()
                expanded = ["Domestique"]
                chart = DebugSnapshots.sheet == "balance-month" ? .month(2) : .line("Carburant")
            default: break
            }
        }
        .sheet(item: $detail) { d in
            VStack(alignment: .leading) {
                Text(d.title).font(.headline)
                Table(d.operations.indices.map { DetailRow(id: $0, row: d.operations[$0]) }) {
                    TableColumn("Date") { Text(Fmt.day($0.row.date)) }.width(80)
                    TableColumn("Libellé") { Text($0.row.label) }
                    TableColumn("Montant") { Text(Fmt.money($0.row.amount, signed: true)).monospacedDigit() }.width(100)
                }
                HStack { Spacer(); Button("Fermer") { detail = nil }.keyboardShortcut(.defaultAction) }
            }
            .padding()
            .frame(width: 480, height: 320)
        }
    }

    struct DetailRow: Identifiable {
        let id: Int
        let row: (date: Date, label: String, amount: Double)
    }

    // MARK: Filter (RealBank: Période on the left, Postes on the right)

    private var filterView: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Balance des postes de \(doc.url.lastPathComponent)…").font(.headline)
            HStack(alignment: .top, spacing: 16) {
                GroupBox("Période") {
                    VStack(alignment: .leading, spacing: 10) {
                        DatePicker("Du :", selection: $from, displayedComponents: .date)
                        DatePicker("Au :", selection: $to, displayedComponents: .date)
                        Menu("Période prédéfinie") {
                            Button("Cette année") { setYear(0) }
                            Button("L'année dernière") { setYear(-1) }
                            Button("Les 12 derniers mois") {
                                to = Date()
                                from = Calendar.current.date(byAdding: .month, value: -11, to: firstOfMonth(Date()))!
                            }
                            if let first = doc.operations.map(\.date).min(), let last = doc.operations.map(\.date).max() {
                                Button("Toutes les opérations") { from = first; to = last }
                            }
                        }
                        .fixedSize()
                    }
                    .padding(6)
                }
                .frame(width: 250)
                GroupBox("Postes") {
                    VStack(alignment: .leading) {
                        List(doc.posts) { p in
                            Toggle(isOn: Binding(get: { selected.contains(p.name) }, set: { on in
                                if on { selected.insert(p.name) } else { selected.remove(p.name) }
                            })) {
                                HStack {
                                    Circle().fill(p.color.color).frame(width: 9, height: 9)
                                    Text(p.name)
                                    Spacer()
                                    if p.budget != 0 { Text(Fmt.money(p.budget)).foregroundStyle(.secondary).font(.caption) }
                                }
                            }
                        }
                        .listStyle(.bordered)
                        Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                            GridRow {
                                Button("Tout") { selected = Set(doc.posts.map(\.name)) }
                                Button("Recettes") { selected = Set(doc.posts.filter { $0.budget > 0 }.map(\.name)) }
                                Button("Budget") { selected = Set(doc.posts.filter { $0.budget != 0 }.map(\.name)) }
                            }
                            GridRow {
                                Button("Aucun") { selected = [] }
                                Button("Dépenses") { selected = Set(doc.posts.filter { $0.budget < 0 }.map(\.name)) }
                            }
                        }
                        .controlSize(.small)
                        Toggle("Uniquement les opérations pointées…", isOn: $pointedOnly)
                    }
                    .padding(6)
                }
            }
            HStack {
                Spacer()
                Button("Annuler") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Valider") { compute() }.keyboardShortcut(.defaultAction).disabled(selected.isEmpty || from > to)
            }
        }
    }

    private func firstOfMonth(_ d: Date) -> Date {
        Calendar.current.date(from: Calendar.current.dateComponents([.year, .month], from: d)) ?? d
    }

    private func setYear(_ offset: Int) {
        let cal = Calendar.current
        let year = cal.component(.year, from: Date()) + offset
        from = cal.date(from: DateComponents(year: year, month: 1, day: 1))!
        to = offset == 0 ? Date() : cal.date(from: DateComponents(year: year, month: 12, day: 31))!
    }

    private func compute() {
        let order = doc.posts.map(\.name).filter(selected.contains)
        result = RBKLogic.postBalance(doc.operations, subs: doc.subOperations, posts: doc.posts, groups: doc.groups,
                                      selected: order, from: from, to: to, pointedOnly: pointedOnly)
    }

    // MARK: Result

    @ViewBuilder
    private func resultView(_ r: RBKLogic.PostBalance) -> some View {
        (pointedOnly ? Text("Période du \(Fmt.day(from)) au \(Fmt.day(to)) — opérations pointées") : Text("Période du \(Fmt.day(from)) au \(Fmt.day(to))")).font(.headline)
        ScrollView([.horizontal, .vertical]) {
            BalanceGrid(result: r, expanded: $expanded) { line, month in showDetail(line, month) }
        }
        .frame(maxHeight: chart == nil ? .infinity : 250)
        .border(Color.secondary.opacity(0.4))
        if let chart {
            chartView(chart, r).frame(maxHeight: .infinity)
        }
        HStack(alignment: .top) {
            GroupBox("Graphiques") {
                HStack(alignment: .top, spacing: 14) {
                    VStack(alignment: .leading, spacing: 6) {
                        Menu("Graphique Poste") {
                            ForEach(r.lines) { l in
                                Button(l.name) { chart = .line(l.name) }
                                ForEach(l.isGroup && expanded.contains(l.name) ? l.members : []) { m in
                                    Button("   " + m.name) { chart = .line(m.name) }
                                }
                            }
                        }
                        Menu("Graphique Mois") {
                            ForEach(Array(r.months.enumerated()), id: \.offset) { i, m in
                                Button(RBKLogic.monthTitle(m)) { chart = .month(i) }
                            }
                        }
                        Button("Graphique Solde") { chart = .balance }
                    }
                    .frame(width: 150)
                    Picker("", selection: $sectoral) {
                        Text("Histogramme").tag(false)
                        Text("Sectoriel").tag(true)
                    }
                    .pickerStyle(.radioGroup)
                    .labelsHidden()
                    if chart != nil { Button("Masquer") { chart = nil } }
                }
                .padding(4)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 6) {
                HStack {
                    Button("Imprimer") { PrintService.run(BalancePrintout(result: r, title: String(localized: "Balance des postes de \(doc.name)"), from: from, to: to), title: String(localized: "Balance des postes")) }
                    Button("Actualiser Budgets") { updateBudgets(r) }
                        .help("Fixe les budgets mensuels sur les moyennes de la période")
                }
                HStack {
                    Button("Exporter") { export(r) }
                    Button("Nouvelle balance") { result = nil; chart = nil }
                    Button("Fermer") { dismiss() }.keyboardShortcut(.defaultAction)
                }
            }
        }
        .controlSize(.small)
    }

    private func showDetail(_ line: RBKLogic.BalanceLine, _ index: Int) {
        guard let r = result else { return }
        let names = Set(line.isGroup ? line.members.map(\.name) : [line.name])
        let cal = Calendar.current
        let month = r.months[index]
        let subsByParent = Dictionary(grouping: doc.subOperations, by: \.parentID)
        var rows: [(Date, String, Double)] = []
        for op in RBKLogic.chronological(doc.operations)
        where cal.isDate(op.date, equalTo: month, toGranularity: .month) && (!pointedOnly || op.status == .pointed) {
            if op.hasSplits {
                for s in subsByParent[op.id] ?? [] where names.contains(s.post) { rows.append((op.date, "\(op.label) — \(s.label)", s.amount)) }
            } else if names.contains(op.post) {
                rows.append((op.date, op.label, op.amount))
            }
        }
        detail = Detail(title: "\(line.name) — \(RBKLogic.monthTitle(month))", operations: rows.map { (date: $0.0, label: $0.1, amount: $0.2) })
    }

    @ViewBuilder
    private func chartView(_ kind: ChartKind, _ r: RBKLogic.PostBalance) -> some View {
        GroupBox {
            switch kind {
            case .line(let name):
                if let line = r.line(name) {
                    if sectoral {
                        Chart {
                            ForEach(Array(r.months.enumerated()), id: \.offset) { i, m in
                                if let v = line.values[i], v != 0 {
                                    SectorMark(angle: .value("Montant", abs(v)), innerRadius: .ratio(0.4))
                                        .foregroundStyle(by: .value("Mois", RBKLogic.monthTitle(m)))
                                }
                            }
                        }
                        .chartLegend(position: .trailing)
                    } else {
                        Chart {
                            ForEach(Array(r.months.enumerated()), id: \.offset) { i, m in
                                BarMark(x: .value("Mois", RBKLogic.monthTitle(m)), y: .value("Montant", line.values[i] ?? 0))
                                    .foregroundStyle(line.color.color)
                                    .annotation(position: .top) { Text(line.values[i].map { Fmt.money($0) } ?? "").font(.caption2) }
                            }
                            if line.budget != 0 {
                                RuleMark(y: .value("Budget", line.budget))
                                    .foregroundStyle(.orange)
                                    .lineStyle(StrokeStyle(lineWidth: 2, dash: [6, 3]))
                                    .annotation(position: .top, alignment: .leading) {
                                        Text("Budget \(Fmt.money(line.budget))").font(.caption2).foregroundStyle(.orange)
                                    }
                            }
                        }
                        .chartYAxisLabel(line.name)
                    }
                }
            case .month(let i):
                let lines = r.postLines.filter { ($0.values[i] ?? 0) != 0 }
                if sectoral {
                    Chart(lines) { l in
                        SectorMark(angle: .value("Montant", abs(l.values[i] ?? 0)), innerRadius: .ratio(0.4))
                            .foregroundStyle(by: .value("Poste", l.name))
                    }
                    .chartForegroundStyleScale(domain: lines.map(\.name), range: lines.map(\.color.color))
                    .chartLegend(position: .trailing)
                } else {
                    Chart(lines) { l in
                        BarMark(x: .value("Poste", l.name), y: .value("Montant", l.values[i] ?? 0))
                            .foregroundStyle(l.color.color)
                            .annotation(position: .top) { Text(Fmt.money(l.values[i] ?? 0)).font(.caption2) }
                    }
                    .chartYAxisLabel(RBKLogic.monthTitle(r.months[i]))
                }
            case .balance:
                let points = balancePoints()
                Chart(points, id: \.0) { p in
                    LineMark(x: .value("Date", p.0), y: .value("Solde pointé", p.1))
                    PointMark(x: .value("Date", p.0), y: .value("Solde pointé", p.1)).symbolSize(12)
                }
                .chartYAxisLabel("Solde pointé")
            }
        }
    }

    /// Pointed balance at the end of each day with operations, within the period.
    private func balancePoints() -> [(Date, Double)] {
        var total = doc.initialBalances.bank
        var points: [Date: Double] = [:]
        let lower = Calendar.current.startOfDay(for: from), upper = Calendar.current.startOfDay(for: to)
        for op in RBKLogic.chronological(doc.operations) where op.status == .pointed {
            total += op.amount
            if op.date >= lower && op.date <= upper { points[op.date] = RBKLogic.round2(total) }
        }
        return points.sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
    }

    private func updateBudgets(_ r: RBKLogic.PostBalance) {
        var posts = doc.posts
        for i in posts.indices {
            if let line = r.postLines.first(where: { $0.name == posts[i].name }) {
                posts[i].budget = line.average(months: r.months.count)
            }
        }
        doc.savePosts(posts)
        compute()
        controller.report()
    }

    private func export(_ r: RBKLogic.PostBalance) {
        let s = AppSettings.shared
        let sep = s.fieldSeparator, q = s.textDelimiter
        func num(_ v: Double?) -> String { v.map { String(format: "%.2f", $0).replacingOccurrences(of: ".", with: ",") } ?? "" }
        var out = [([q + String(localized: "Postes") + q] + r.months.map { q + RBKLogic.monthTitle($0) + q } + [q + String(localized: "Total") + q, q + String(localized: "Moyenne") + q]).joined(separator: sep)]
        for line in r.lines.flatMap({ $0.isGroup ? [$0] + $0.members : [$0] }) {
            out.append(([q + line.name + q] + line.values.map(num) + [num(line.total), num(line.average(months: r.months.count))]).joined(separator: sep))
        }
        out.append(([q + String(localized: "Soldes") + q] + r.months.indices.map { num(r.monthTotal($0)) } + [num(r.grandTotal), num(r.grandAverage)]).joined(separator: sep))
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = String(localized: "Balance des postes") + ".csv"
        if panel.runModal() == .OK, let url = panel.url {
            try? out.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
        }
    }
}

/// The balance table: posts/groups × months, Total, Moyenne, Résultat, and the Soldes line.
struct BalanceGrid: View {
    let result: RBKLogic.PostBalance
    @Binding var expanded: Set<String>
    var onDoubleClick: (RBKLogic.BalanceLine, Int) -> Void = { _, _ in }

    private static let within = Color(red: 0.43, green: 0.98, blue: 0.78)     // RealBank's mint green
    private static let over = Color(red: 0.93, green: 0.60, blue: 0.53)       // RealBank's salmon
    private static let summary = Color(white: 0.72)
    private static let groupOpen = Color(red: 1.0, green: 0.98, blue: 0.62)

    var body: some View {
        let n = result.months.count
        Grid(horizontalSpacing: 1, verticalSpacing: 1) {
            GridRow {
                Text("Postes").frame(width: 150, height: 18, alignment: .leading).padding(.leading, 4)
                    .background(Color(nsColor: .controlBackgroundColor))
                ForEach(result.months, id: \.self) { header(Text(RBKLogic.monthTitle($0))) }
                header(Text("Total"))
                header(Text("Moyenne"))
                header(Text("Résultat")).frame(width: 60)
            }
            ForEach(result.lines) { line in
                row(line, indent: false, months: n)
                if line.isGroup && expanded.contains(line.name) {
                    ForEach(line.members) { row($0, indent: true, months: n) }
                }
            }
            GridRow {
                Text("Soldes").bold().frame(width: 150, alignment: .leading).padding(.leading, 20)
                    .frame(height: 22).background(Self.summary)
                ForEach(0..<n, id: \.self) { i in cell(Fmt.money(result.monthTotal(i), signed: true), bg: Self.summary).bold() }
                cell(Fmt.money(result.grandTotal, signed: true), bg: Self.summary).bold()
                cell(Fmt.money(result.grandAverage, signed: true), bg: Self.summary).bold()
                cell("", bg: Self.summary).frame(width: 60)
            }
        }
        .font(.system(size: 12).monospacedDigit())
        .padding(1)
        .background(Color.secondary.opacity(0.35))
    }

    @ViewBuilder
    private func row(_ line: RBKLogic.BalanceLine, indent: Bool, months n: Int) -> some View {
        let open = line.isGroup && expanded.contains(line.name)
        GridRow {
            HStack(spacing: 4) {
                if line.isGroup {
                    Button {
                        if open { expanded.remove(line.name) } else { expanded.insert(line.name) }
                    } label: { Image(systemName: open ? "arrowtriangle.down.fill" : "arrowtriangle.right.fill").font(.system(size: 8)) }
                    .buttonStyle(.plain)
                }
                Text(line.name).font(indent ? .system(size: 11) : .system(size: 12))
            }
            .padding(.leading, indent ? 30 : (line.isGroup ? 6 : 20))
            .frame(width: 150, height: 22, alignment: .leading)
            .background(Color(white: 0.86))
            ForEach(0..<n, id: \.self) { i in
                let bg: Color = open ? Self.groupOpen
                    : line.withinBudget(month: i).map { $0 ? Self.within : Self.over } ?? Color(nsColor: .textBackgroundColor)
                cell(open ? "" : line.values[i].map { Fmt.money($0, signed: true) } ?? "", bg: bg)
                    .onTapGesture(count: 2) { if line.values[i] != nil { onDoubleClick(line, i) } }
            }
            cell(open ? "" : Fmt.money(line.total, signed: true), bg: Self.summary)
            cell(open ? "" : Fmt.money(line.average(months: n), signed: true), bg: Self.summary)
            let ratio = line.result(months: n)
            Text(open ? "" : String(format: "%.2f %%", (ratio * 10000).rounded(.towardZero) / 100).replacingOccurrences(of: ".", with: ","))
                .bold()
                .foregroundStyle(ratio > 1 ? Color.red : Color(red: 0, green: 0.55, blue: 0.2))
                .frame(width: 60, height: 22, alignment: .trailing)
                .padding(.trailing, 3)
                .background(Self.summary)
        }
    }

    private func header(_ s: Text) -> some View {
        s.frame(width: 91, height: 18).background(Color(nsColor: .controlBackgroundColor))
    }

    private func cell(_ text: String, bg: Color) -> some View {
        Text(text)
            .foregroundStyle(.black)
            .frame(width: 88, height: 22, alignment: .trailing)
            .padding(.trailing, 3)
            .background(bg)
    }
}

struct BalancePrintout: View {
    let result: RBKLogic.PostBalance
    let title: String
    let from: Date
    let to: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.title3.bold())
            Text("Période du \(Fmt.day(from)) au \(Fmt.day(to))").font(.caption)
            BalanceGrid(result: result, expanded: .constant(Set(result.lines.filter(\.isGroup).map(\.name))))
                .scaleEffect(result.months.count > 6 ? 0.7 : 1, anchor: .topLeading)
        }
        .foregroundStyle(.black)
    }
}
