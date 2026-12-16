import Foundation

// Core tests (main.swift so top-level code is allowed), run with scripts/test-core.sh (compiled together with BankManager/Core).
// Reference values come from RealBank 1.8.3 displaying "Compte Exemple.rbk" in the Sierra VM.

var failures = 0
var checks = 0

func check(_ condition: @autoclosure () -> Bool, _ message: String, file: String = #file, line: Int = #line) {
    checks += 1
    if !condition() {
        failures += 1
        print("ÉCHEC l.\(line) : \(message)")
    }
}

func near(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 0.005 }

func date(_ s: String) -> Date {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = "yyyy-MM-dd"
    return f.date(from: s)!
}

let fixture = URL(fileURLWithPath: CommandLine.arguments[1])
let work = FileManager.default.temporaryDirectory.appendingPathComponent("bm-tests-\(UUID().uuidString)")
try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: work) }

func freshCopy(_ name: String = "Compte Exemple.rbk") throws -> URL {
    let url = work.appendingPathComponent(UUID().uuidString + "-" + name)
    try FileManager.default.copyItem(at: fixture, to: url)
    return url
}

// MARK: Reading the sample exactly like RealBank shows it

do {
    let doc = try AccountDocument(url: try freshCopy())
    check(doc.operations.count == 30, "30 opérations attendues, trouvé \(doc.operations.count)")
    check(near(doc.balances.bank, 5950.37), "Solde Banque 5 950,37 € (trouvé \(doc.balances.bank))")
    check(near(doc.balances.engaged, 5227.57), "Solde Engagé 5 227,57 € (trouvé \(doc.balances.engaged))")
    check(near(doc.balances.planned, 5227.57), "Solde Prévu 5 227,57 € (trouvé \(doc.balances.planned))")
    check(near(doc.initialBalances.bank, 2500), "Solde initial 2 500 €")

    // Solde Prog. values read on RealBank's screen
    let running = doc.runningBalances
    func progAfter(_ label: String, on day: String) -> Double? {
        doc.operations.first { $0.label == label && Calendar.current.isDate($0.date, inSameDayAs: date(day)) }.flatMap { running[$0.id] }
    }
    check(progAfter("Essence", on: "2008-03-10").map { near($0, 4099.43) } == true, "Solde Prog. Essence 10/03 = +4 099,43 €")
    check(progAfter("Rembt Divers", on: "2008-03-10").map { near($0, 4504.43) } == true, "Solde Prog. Rembt Divers = +4 504,43 €")
    check(progAfter("Courses Intermarché", on: "2008-03-19").map { near($0, 3983.11) } == true, "Solde Prog. 19/03 = +3 983,11 €")
    check(progAfter("Gasoil", on: "2008-04-04").map { near($0, 5394.72) } == true, "Solde Prog. Gasoil 04/04 = +5 394,72 €")
    check(progAfter("Loyer (Juin)", on: "2008-06-05").map { near($0, 5227.57) } == true, "Dernier Solde Prog. = +5 227,57 €")
    do {   // Solde Prog. starts from the initial Banque balance, even when Engagé/Prévu differ
        var op = Operation(); op.id = 1; op.amount = -8.16; op.status = .planned
        let r = RBKLogic.runningBalances(initial: Balances(bank: 1, engaged: 0, planned: 0), operations: [op])
        check(r[1].map { near($0, -7.16) } == true, "Solde Prog. part du solde initial Banque (1 − 8,16 = −7,16)")
        let b = RBKLogic.balances(initial: Balances(bank: 1, engaged: 50, planned: 70), operations: [op])
        check(near(b.bank, 1) && near(b.engaged, 1) && near(b.planned, -7.16),
              "Soldes Banque/Engagé/Prévu partent du solde initial Banque seul (trouvé \(b))")
    }

    // Ventilation of 19/03 (3 posts) and 21/04
    let intermarche = doc.operations.first { $0.hasSplits && $0.label == "Courses Intermarché" }!
    let subs = doc.subs(of: intermarche.id)
    check(subs.count == 3, "3 sous-opérations le 19/03")
    check(near(subs.reduce(0) { $0 + $1.amount }, intermarche.amount), "La ventilation totalise le montant")
    check(subs.first?.label == SubOperation.defaultLabel, "Première ligne « Par défaut »")

    // Statuses: 4 engaged operations, unchecked in RealBank
    check(doc.operations.filter { $0.status == .engaged }.count == 4, "4 opérations engagées")
    check(doc.operations.first { $0.label == "Téléchargement iTunes Store" }?.hasNote == true, "Note sur l'achat iTunes")

    // Configuration
    check(doc.posts.count == 18, "18 postes")
    check(doc.post(named: "Alimentation")?.budget == -500, "Budget Alimentation -500")
    check(doc.groups.first?.posts == ["Alimentation", "Entretien", "Habillement", "Maison"], "Groupe Domestique")
    check(doc.modes.map(\.name) == ["Chèque", "Carte", "Prélèvement", "Virement", "Remise", "Dépot", "Fictif"], "Modes de paiement")
    check(doc.nextChequeNumber(forMode: "Chèque") == 1254878, "Prochain chèque 1254878")
    check(doc.predefined.map(\.name) == ["Achat iTunes", "Gasoil", "Paye", "Supermarché", "Retrait"], "Opérations prédéfinies")
    check(doc.scheduled.first?.unit == .month && doc.scheduled.first?.every == 1, "Loyer programmé tous les mois")
    check(doc.bank.bic == "FRTYO458POIL" && doc.owner.name == "DUPONT", "Banque et titulaire")
} catch {
    failures += 1
    print("ÉCHEC lecture : \(error)")
}

// MARK: Writing stays compatible with RealBank's format

do {
    let url = try freshCopy()
    let doc = try AccountDocument(url: url)
    var op = Operation()
    op.date = date("2008-06-10")
    op.label = "Test BankManager"
    op.post = "Divers"
    op.mode = "Chèque"
    op.reference = "1254878"
    op.kind = .debit
    op.amount = 12.5            // positive on purpose: must be stored negative
    op.status = .engaged
    let result = doc.add(op)
    check(result.id != nil, "Ajout d'une opération")
    check(near(doc.balances.engaged, 5215.07), "Engagé après ajout = 5 215,07 € (trouvé \(doc.balances.engaged))")
    check(doc.nextChequeNumber(forMode: "Chèque") == 1254879, "Le chéquier avance au 1254879")

    // What RealBank will read: raw rows
    let raw = try SQLiteDatabase(url: url, readOnly: true)
    let row = try raw.query("SELECT * FROM TableAccount WHERE label='Test BankManager'").first!
    check(row["amount"]?.double == -12.5, "Montant stocké négatif")
    check(row["creationdate"]?.string == "2008-06-10 00:00:00", "Date au format RealBank (\(row["creationdate"]?.string ?? ""))")
    check(row["checked"]?.int == 0 && row["status"]?.int == 1, "Statut engagé non pointé")
    let cached = try raw.query("SELECT * FROM TableBalance ORDER BY rowid")
    check(cached.count == 2 && near(cached[1]["engaged"]!.double, 5215.07), "Soldes en cache mis à jour (ligne 2)")
    check(near(cached[0]["bank"]!.double, 2500), "Soldes initiaux inchangés (ligne 1)")
    let journal = try raw.query("PRAGMA journal_mode").first?.values.first?.string
    check(journal == "delete", "Journal classique (pas de WAL) : \(journal ?? "?")")

    // Pointing
    doc.togglePointed(result.id!)
    check(near(doc.balances.bank, 5937.87), "Banque après pointage = 5 937,87 €")
    let pointed = try raw.query("SELECT checked, status FROM TableAccount WHERE rowid=?", [.integer(result.id!)]).first!
    check(pointed["checked"]?.int == 1 && pointed["status"]?.int == 0, "Pointé : checked=1 status=0")

    // Splits keep the parent's rowid link
    var split = Operation()
    split.label = "Ventilé"
    split.amount = 100
    split.post = "Alimentation"
    let splits = RBKLogic.rebalanceSplits([SubOperation(label: "Outils", post: "Maison", amount: -40)], total: -100, defaultPost: "Alimentation")
    let sid = doc.add(split, splits: splits).id!
    check(doc.subs(of: sid).count == 2, "2 lignes de ventilation")
    check(near(doc.subs(of: sid).first { $0.label == "Par défaut" }!.amount, -60), "« Par défaut » = -60")
    check(doc.operation(sid)?.hasSplits == true, "flagsub positionné")

    // Duplicate and delete
    let dup = doc.duplicate(sid)!
    check(doc.operation(dup)?.label == "Ventilé Copie", "Duplication avec « Copie »")
    check(doc.subs(of: dup).count == 2, "La duplication copie la ventilation")
    doc.delete([dup])
    check(doc.subs(of: dup).isEmpty && doc.operation(dup) == nil, "Suppression avec ses sous-opérations")
    check(doc.lastError == nil, "Aucune erreur : \(doc.lastError ?? "")")
} catch {
    failures += 1
    print("ÉCHEC écriture : \(error)")
}

// MARK: New accounts use RealBank's exact schema

do {
    let url = work.appendingPathComponent("Nouveau.rbk")
    var owner = Owner()
    owner.name = "MARTIN"
    let doc = try AccountDocument.create(at: url, owner: owner, bank: BankInfo(name: "MA BANQUE"), initialBalance: 1000)
    check(near(doc.balances.bank, 1000), "Nouveau compte : solde initial")
    let fresh = try SQLiteDatabase(url: url, readOnly: true)
    let ours = try fresh.query("SELECT name, sql FROM sqlite_master ORDER BY name").map { $0["sql"]!.string }
    let theirs = try SQLiteDatabase(url: fixture, readOnly: true).query("SELECT name, sql FROM sqlite_master ORDER BY name").map { $0["sql"]!.string }
    check(ours == theirs, "Schéma identique à RealBank")
    let pageSize = try fresh.query("PRAGMA page_size").first?.values.first?.int
    check(pageSize == 1024, "Pages de 1 Ko")
    check(doc.modes.count == 7, "Modes de paiement par défaut")
} catch {
    failures += 1
    print("ÉCHEC création : \(error)")
}

// MARK: Logic

check(RBKLogic.expand("Loyer (<M> <a>)", date: date("2008-11-05")) == "Loyer (Novembre 08)", "Balises <M> <a>")
check(RBKLogic.expand("Paye (<M-1>)", date: date("2008-01-28")) == "Paye (Décembre)", "Balise <M-1>")
check(RBKLogic.expand("<m>/<A> T<t>", date: date("2008-05-05")) == "05/2008 TT2", "Balises <m> <A> <t>")
check(RBKLogic.expand("Retrait (<?>)", date: date("2008-05-05"), answer: "DAB") == "Retrait (DAB)", "Balise <?>")
check(RBKLogic.expand("Sans balise", date: Date()) == "Sans balise", "Texte sans balise")

do {
    var s = ScheduledOperation()
    s.label = "Loyer (<M>)"
    s.amount = 600
    s.kind = .debit
    s.startDate = date("2008-05-05")
    s.endDate = date("2008-09-05")
    s.nextDate = date("2008-06-05")
    s.isActive = true
    let due = RBKLogic.dueOperations([s], today: date("2008-08-10"))
    check(due.operations.map(\.operation.label) == ["Loyer (Juin)", "Loyer (Juillet)", "Loyer (Août)"], "Rattrapage des échéances : \(due.operations.map(\.operation.label))")
    check(due.operations.allSatisfy { $0.operation.amount == -600 }, "Montant signé des échéances")
    check(due.updated.first?.nextDate == date("2008-09-05"), "Prochaine échéance 05/09")
    let finished = RBKLogic.dueOperations([s], today: date("2008-12-01"))
    check(finished.operations.count == 4 && finished.updated.first?.isActive == false, "Fin de programmation")
    var q = s
    q.unit = .quarter
    q.nextDate = date("2008-06-05")
    check(RBKLogic.dueOperations([q], today: date("2008-09-10")).operations.map(\.operation.label) == ["Loyer (Juin)", "Loyer (Septembre)"], "Trimestriel (code 3)")
    check(PeriodUnit(rawValue: 3) == .quarter && PeriodUnit(rawValue: 4) == .year, "Codes de période RealBank")
    s.daysBefore = 10
    check(RBKLogic.dueOperations([s], today: date("2008-05-27")).operations.count == 1, "Affichage 10 jours avant")
}

do {
    let doc = try AccountDocument(url: try freshCopy())
    var c = RBKLogic.SearchCriteria()
    c.mode = "Carte"
    c.status = .engaged
    let found = RBKLogic.search(doc.operations, subs: doc.subOperations, c)
    check(found.count == 2, "Recherche Carte + Engagé : 2 opérations (trouvé \(found.count))")
    let totals = RBKLogic.selectionTotals(doc.operations.filter { found.contains($0.id) })
    check(near(totals.engaged, -86.35), "Cumul de la sélection -86,35 €")
    c.matchAll = false
    check(RBKLogic.search(doc.operations, subs: doc.subOperations, c).count > 2, "Recherche OU logique")

    var byLabel = RBKLogic.SearchCriteria()
    byLabel.label = "courses"
    byLabel.labelMatch = .startsWith
    check(RBKLogic.search(doc.operations, subs: doc.subOperations, byLabel).count == 11, "Libellé commence par « courses » (insensible à la casse)")

    // "Balance des postes" 01/01/2008 → 30/06/2008, button "Budget": values read on RealBank's screen
    let budgetPosts = doc.posts.filter { $0.budget != 0 }.map(\.name)
    let pb = RBKLogic.postBalance(doc.operations, subs: doc.subOperations, posts: doc.posts, groups: doc.groups,
                                  selected: budgetPosts, from: date("2008-01-01"), to: date("2008-06-30"))
    check(pb.months.count == 6 && RBKLogic.monthTitle(pb.months[0]) == "Janvier 08", "Balance sur 6 mois, « Janvier 08 »")
    check(pb.lines.map(\.name) == ["Carburant", "Domestique", "Loisirs", "Salaires", "Sorties", "Téléphone"], "Lignes RealBank : \(pb.lines.map(\.name))")
    let dom = pb.lines[1]
    check(dom.isGroup && dom.members.map(\.name) == ["Alimentation", "Maison"], "Groupe Domestique = Alimentation + Maison")
    check(dom.values.map { $0 ?? 0 } == [-84.23, -133.34, -728.47, -252.15, -76.36, 0], "Domestique par mois : \(dom.values)")
    check(dom.values[5] == nil, "Cellule vide en juin")
    check(near(dom.total, -1274.55) && near(dom.average(months: 6), -212.43), "Domestique total/moyenne")
    check(abs(dom.result(months: 6) - 0.3268) < 0.0001, "Résultat Domestique 32,68 %")
    let carb = pb.line("Carburant")!
    check(near(carb.total, -164.10) && abs(carb.result(months: 6) - 0.2735) < 0.0001, "Carburant -164,10 € / 27,35 %")
    check(carb.withinBudget(month: 2) == false && carb.withinBudget(month: 3) == true, "Carburant : mars rouge, avril vert")
    check(pb.line("Maison")?.withinBudget(month: 2) == false && pb.line("Alimentation")?.withinBudget(month: 2) == true, "Maison rouge, Alimentation verte en mars")
    check(pb.line("Loisirs")!.values[3] == -207.37, "Loisirs avril avec la ventilation « Troquet » : \(String(describing: pb.line("Loisirs")!.values[3]))")
    check(pb.line("Salaires")!.values[2] == 2405, "Salaires mars +2 405 €")
    check(pb.months.indices.map(pb.monthTotal) == [-84.23, 1866.66, 1400.88, -495.97, -234.35, 0], "Ligne Soldes : \(pb.months.indices.map(pb.monthTotal))")
    check(near(pb.grandTotal, 2452.99) && near(pb.grandAverage, 408.83), "Soldes total +2 452,99 €, moyenne +408,83 €")
    let pointed = RBKLogic.postBalance(doc.operations, subs: doc.subOperations, posts: doc.posts, groups: doc.groups,
                                       selected: ["Carburant"], from: date("2008-01-01"), to: date("2008-06-30"), pointedOnly: true)
    check(pointed.line("Carburant")!.values[3] == nil, "Uniquement les opérations pointées")

    var byNote = RBKLogic.SearchCriteria()
    byNote.note = "joe cocker"
    check(RBKLogic.search(doc.operations, subs: doc.subOperations, byNote).count == 1, "Recherche dans les notes")

    check(RBKLogic.duplicates(doc.operations).isEmpty, "Pas de doublon dans l'exemple")
}

// MARK: Statements (OFX / QIF / CSV) and automatic pointing

do {
    let ofx = """
    OFXHEADER:100
    <OFX><BANKMSGSRSV1><STMTTRNRS><STMTRS><BANKTRANLIST>
    <STMTTRN><TRNTYPE>DEBIT<DTPOSTED>20080406<TRNAMT>-36.45<FITID>A1<CHECKNUM>5987659<NAME>CHEQUE 5987659</STMTTRN>
    <STMTTRN><TRNTYPE>DEBIT<DTPOSTED>20080509120000<TRNAMT>-76,36<FITID>A2<NAME>CB SHOPI<MEMO>08/05</STMTTRN>
    <STMTTRN><TRNTYPE>CREDIT<DTPOSTED>20080530<TRNAMT>12.00<FITID>A3<NAME>INTERETS &amp; FRAIS</STMTTRN>
    </BANKTRANLIST></STMTRS></STMTTRNRS></BANKMSGSRSV1></OFX>
    """
    let o = StatementParser.parse(Data(ofx.utf8), fileExtension: "ofx")
    check(o.count == 3, "OFX : 3 lignes (trouvé \(o.count))")
    check(o.first?.amount == -36.45 && o.first?.reference == "5987659", "OFX : montant et n° de chèque")
    check(o.dropFirst().first?.amount == -76.36 && o.dropFirst().first?.label == "CB SHOPI 08/05", "OFX : virgule décimale et libellé NAME+MEMO")
    check(o.last?.label == "INTERETS & FRAIS", "OFX : entités décodées")

    let qif = "!Type:Bank\nD13/05/2008\nT-9.99\nPITUNES\n^\nD05/06/08\nT-600,00\nPLOYER\nN123\n^\n"
    let q = StatementParser.parse(Data(qif.utf8), fileExtension: "qif")
    check(q.count == 2 && q[0].amount == -9.99 && q[1].reference == "123", "QIF : 2 lignes")
    check(q[1].date == date("2008-06-05"), "QIF : date sur 2 chiffres")

    let csv = "Date;Libellé;Débit;Crédit\n04/04/2008;\"CHQ 5987659\";36,45;\n28/05/2008;VIR SALAIRE;;2 000,00\n"
    let c = StatementParser.parse(Data(csv.utf8), fileExtension: "csv", fieldSeparator: ";")
    check(c.count == 2 && c[0].amount == -36.45 && c[1].amount == 2000, "CSV débit/crédit : \(c.map(\.amount))")
    let csv2 = "2008-05-13,ITUNES,-9.99\n"
    check(StatementParser.parse(Data(csv2.utf8), fileExtension: "csv", fieldSeparator: ",").first?.amount == -9.99, "CSV montant unique")

    let doc = try AccountDocument(url: try freshCopy())
    let matches = StatementParser.match(o + q, operations: doc.operations)
    let matchedLabels = Set(matches.compactMap { m in doc.operation(m.operation)?.label })
    check(matchedLabels == ["Gasoil", "Courses Shopi", "Téléchargement iTunes Store", "Loyer (Juin)"], "Rapprochement auto : \(matchedLabels.sorted())")
    check(matches.count == 4, "Les intérêts (absents du compte) ne sont pas rapprochés")

    let exported = CSVExport.export(doc.operations, separator: ";", delimiter: "\"")
    check(exported.contains("\"Paye (Mars)\";\"Salaires\";\"Virement\";\"\";2000,00;\"Pointé\""), "Export CSV au format RealBank")
} catch {
    failures += 1
    print("ÉCHEC relevés : \(error)")
}

// MARK: Internal transfers (format observed in RealBank 1.8.3)

do {
    let fixtures = fixture.deletingLastPathComponent().appendingPathComponent("Virement")
    let dir = work.appendingPathComponent("virement-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    for n in ["Compte A.rbk", "Compte B.rbk"] {
        try FileManager.default.copyItem(at: fixtures.appendingPathComponent(n), to: dir.appendingPathComponent(n))
    }
    let a = try AccountDocument(url: dir.appendingPathComponent("Compte A.rbk"))
    let t = a.operations.first { $0.label == "Virement test vers B" }!
    check(t.isTransfer && t.transferAccountName == "Compte B.rbk", "Virement créé par RealBank reconnu (\(t.linkPath))")

    // The files come from the VM ("Macintosh HD:Users:jyl:Documents:RealBank:…"): the other account is found next to A.
    var changed = t
    changed.amount = 200
    changed.label = "Épargne"
    a.update(changed)
    check(a.transferWarning == nil && a.lastError == nil, "Modification sans erreur : \(a.transferWarning ?? a.lastError ?? "")")
    let b = try AccountDocument(url: dir.appendingPathComponent("Compte B.rbk"))
    let m = b.operations.first { $0.isTransfer }
    check(m?.label == "Épargne" && m?.amount == 200 && m?.kind == .credit, "Miroir modifié dans B : \(String(describing: m?.label)) \(String(describing: m?.amount))")
    check(near(b.balances.engaged, 5427.57), "Soldes de B recalculés (\(b.balances.engaged))")

    // Pointing A does not touch B unless "Répercussion du pointage"
    a.togglePointed(t.id)
    let afterPointing = try AccountDocument(url: b.url).operations.first { $0.isTransfer }?.status
    check(afterPointing == .engaged, "Pointage non répercuté par défaut")

    // New transfer written by BankManager, in RealBank's encoding
    var v = Operation()
    v.date = date("2008-06-15"); v.label = "Vers le livret"; v.post = "Epargne"; v.mode = "Virement"
    v.kind = .debit; v.amount = 75; v.status = .engaged
    let id = a.add(v, transferTo: b.url).id!
    let rawA = try SQLiteDatabase(url: a.url, readOnly: true).query("SELECT * FROM TableAccount WHERE rowid=?", [.integer(id)]).first!
    check(rawA["linkid"]?.int == 1 && rawA["linkpath"]?.string == RBKPath.hfs(from: b.url), "A : linkid=1, linkpath=\(rawA["linkpath"]?.string ?? "")")
    check(rawA["linkpath"]?.string.hasSuffix(":Compte B.rbk") == true && rawA["linkpath"]?.string.contains("/") == false, "Chemin au format HFS")
    let rawB = try SQLiteDatabase(url: b.url, readOnly: true).query("SELECT * FROM TableAccount WHERE label='Vers le livret'").first!
    check(rawB["operation"]?.int == 1 && rawB["amount"]?.double == 75 && rawB["linkid"]?.int == 1, "B : crédit de 75 lié")
    check(rawB["linkpath"]?.string == RBKPath.hfs(from: a.url), "B pointe vers A")

    // Deleting removes the mirror
    a.delete([id])
    let stillThere = try AccountDocument(url: b.url).operations.contains { $0.label == "Vers le livret" }
    check(!stillThere, "Suppression du miroir")

    // Attachments: RealBank stores the HFS path in linkfile
    let pj = try AccountDocument(url: fixtures.appendingPathComponent("Pièce jointe.rbk"), readOnly: true)
    let withFile = pj.operations.first { $0.hasAttachment }
    check(withFile?.attachmentURL?.path == "/Users/jyl/Documents/RealBank/Compte Exemple.rbk", "Pièce jointe RealBank : \(withFile?.attachmentURL?.path ?? "")")
    check(withFile?.isTransfer == false, "Une pièce jointe n'est pas un virement")
} catch {
    failures += 1
    print("ÉCHEC virements : \(error)")
}

check(RBKPath.url(fromHFS: RBKPath.hfs(from: URL(fileURLWithPath: "/Users/x/a:b.rbk")))?.path == "/Users/x/a:b.rbk", "Aller-retour chemin HFS")

// MARK: Password protection (TablePwd as written by RealBank for "abc")

do {
    let url = try freshCopy()
    let raw = try SQLiteDatabase(url: url)
    try raw.execute("UPDATE TablePwd SET valid=1, content=?", [.text(String(decoding: [0x62, 0xA5, 0x5C, 0x03, 0xBA, 0x42, 0x22, 0x2A, 0x56, 0x36] as [UInt8], as: UTF8.self))])
    let before = try RBKFile(url: url, readOnly: true).loadPassword().enabled
    check(before, "Protection RealBank détectée")
    try RBKFile(url: url).removePassword()
    let after = try RBKFile(url: url, readOnly: true).loadPassword()
    check(!after.enabled && after.content.isEmpty, "Protection retirée comme RealBank (valid=0, content vide)")
    let count = try AccountDocument(url: url).operations.count
    check(count == 30, "Données intactes")
} catch {
    failures += 1
    print("ÉCHEC mot de passe : \(error)")
}

// MARK: Later RealBank layout (TableOwner9, TableInput.linkfile)

do {
    let url = try freshCopy()
    let raw = try SQLiteDatabase(url: url)
    try raw.execute("ALTER TABLE TableOwner8 RENAME TO TableOwner9")
    try raw.execute("ALTER TABLE TableInput ADD COLUMN linkfile varchar")
    let file = try RBKFile(url: url)
    check(file.ownerTable == "TableOwner9", "Table titulaire TableOwner9 détectée")
    var owner = try file.loadOwner()
    owner.city = "Lyon"
    try file.saveOwner(owner)
    let reloaded = try RBKFile(url: url, readOnly: true).loadOwner()
    check(reloaded.city == "Lyon", "Titulaire enregistré dans TableOwner9")
    check(!raw.tableExists("TableOwner8"), "Pas de TableOwner8 ajoutée")
    let doc = try AccountDocument(url: url)
    check(doc.operations.count == 30, "Compte au format récent ouvert")
} catch {
    failures += 1
    print("ÉCHEC format récent : \(error)")
}

let period = RBKLogic.cardPeriod(dueDay: 20, today: date("2008-09-15"))
check(period.start == date("2008-08-21") && period.end == date("2008-09-20"), "Période carte au 15/09 : 21/08 → 20/09")
let period2 = RBKLogic.cardPeriod(dueDay: 20, today: date("2008-09-25"))
check(period2.start == date("2008-09-21") && period2.end == date("2008-10-20"), "Période carte au 25/09 : 21/09 → 20/10")

// MARK: Demonstration account

do {
    let folder = work.appendingPathComponent("demo")
    let today = date("2026-03-09")
    let files = try DemoAccount.create(in: folder, today: today)
    let doc = try AccountDocument(url: files.checking)
    let savings = try AccountDocument(url: files.savings)
    check(doc.operations.count > 40, "Démo : opérations créées (\(doc.operations.count))")
    check(doc.operations.allSatisfy { $0.date <= Calendar.current.date(byAdding: .day, value: 12, to: today)! }, "Démo : pas d'opération lointaine")
    check(doc.operations.contains { $0.status == .pointed } && doc.operations.contains { $0.status == .engaged }
          && doc.operations.contains { $0.status == .planned }, "Démo : opérations pointées, engagées et prévues")
    check(doc.operations.contains { $0.hasSplits } && doc.subOperations.count == 2, "Démo : opération ventilée")
    let cheques = doc.operations.filter { $0.mode == "Chèque" }.map(\.reference).sorted()
    check(cheques == ["4521001", "4521002"] && doc.checkbooks[0].nextSerial == 4521003, "Démo : chèques numérotés à la suite (\(cheques))")
    check(doc.pendingScheduled(today: today).isEmpty, "Démo : aucune échéance à rattraper à l'ouverture")
    let transfers = doc.operations.filter(\.isTransfer)
    check(transfers.count == 4 && savings.operations.filter(\.isTransfer).count == 4, "Démo : virements vers l'épargne et miroirs")
    check(near(savings.balances.planned, 3500 + 6.12 + 800), "Démo : solde de l'épargne")
    check(near(doc.balances.planned, 1250 + doc.operations.reduce(0) { $0 + $1.amount }), "Démo : solde Prévu cohérent")
    check(doc.balances.planned > 0, "Démo : compte courant créditeur")
    let reopened = try RBKFile(url: files.checking)
    let cached = try reopened.loadBalances().cached
    check(near(cached.planned, doc.balances.planned), "Démo : cache des soldes écrit pour RealBank")
} catch {
    failures += 1
    print("ÉCHEC démo : \(error)")
}

print(failures == 0 ? "OK : \(checks) vérifications réussies" : "\(failures) échec(s) sur \(checks) vérifications")
exit(failures == 0 ? 0 : 1)
