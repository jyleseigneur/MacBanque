import Foundation

/// Builds a demonstration account with invented data: a checking account with four months of
/// transactions ending today, and a savings account fed by internal transfers.
/// Labels and categories follow the app language; RealBank's own payment-mode names stay French.
enum DemoAccount {
    struct Files {
        let checking: URL
        let savings: URL
    }

    static var checkingName: String { String(localized: "Compte de démonstration") }
    static var savingsName: String { String(localized: "Épargne de démonstration") }

    /// Creates both files in `folder` (replacing any previous demo there) and returns their URLs.
    static func create(in folder: URL, today: Date = Date()) throws -> Files {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let checkingURL = folder.appendingPathComponent(checkingName + ".rbk")
        let savingsURL = folder.appendingPathComponent(savingsName + ".rbk")

        let cal = Calendar.current
        let today = cal.startOfDay(for: today)
        let firstMonth = cal.date(byAdding: .month, value: -3, to: cal.date(from: cal.dateComponents([.year, .month], from: today))!)!
        func day(_ monthOffset: Int, _ d: Int) -> Date {
            let month = cal.date(byAdding: .month, value: monthOffset, to: firstMonth)!
            let days = cal.range(of: .day, in: .month, for: month)!.count
            return cal.date(byAdding: .day, value: min(d, days) - 1, to: month)!
        }

        var owner = Owner()
        owner.title = String(localized: "Mme")
        owner.name = "MARTIN"
        owner.firstName = "Camille"
        owner.address = String(localized: "12 rue des Lilas")
        owner.zipCode = "75011"
        owner.city = "PARIS"
        var bank = BankInfo()
        bank.name = String(localized: "BANQUE DE DÉMONSTRATION")
        bank.webAddress = "https://example.com"

        let post = (
            salary: String(localized: "Salaire"), groceries: String(localized: "Alimentation"),
            housing: String(localized: "Logement"), energy: String(localized: "Énergie"),
            transport: String(localized: "Transports"), leisure: String(localized: "Loisirs"),
            health: String(localized: "Santé"), savings: String(localized: "Épargne"),
            misc: String(localized: "Divers"), interest: String(localized: "Intérêts")
        )

        // Savings account first, so transfers can find it.
        let savings = try AccountDocument.create(at: savingsURL, owner: owner, bank: bank, initialBalance: 3500)
        savings.savePosts([
            Post(name: post.savings, budget: 200, color: RGB(red: 52, green: 152, blue: 219), type: 1),
            Post(name: post.interest, budget: 0, color: RGB(red: 46, green: 204, blue: 113), type: 1),
        ])

        let doc = try AccountDocument.create(at: checkingURL, owner: owner, bank: bank, initialBalance: 1250)
        doc.savePosts([
            Post(name: post.salary, budget: 2450, color: RGB(red: 46, green: 204, blue: 113), type: 1),
            Post(name: post.groceries, budget: -450, color: RGB(red: 230, green: 126, blue: 34)),
            Post(name: post.housing, budget: -850, color: RGB(red: 155, green: 89, blue: 182)),
            Post(name: post.energy, budget: -110, color: RGB(red: 241, green: 196, blue: 15)),
            Post(name: post.transport, budget: -150, color: RGB(red: 52, green: 73, blue: 94)),
            Post(name: post.leisure, budget: -120, color: RGB(red: 231, green: 76, blue: 60)),
            Post(name: post.health, budget: -50, color: RGB(red: 26, green: 188, blue: 156)),
            Post(name: post.savings, budget: -200, color: RGB(red: 52, green: 152, blue: 219)),
            Post(name: post.misc, budget: -80, color: .gray),
        ])
        doc.saveGroups([
            PostGroup(name: String(localized: "Vie courante"), budget: -720, color: RGB(red: 230, green: 126, blue: 34),
                      posts: [post.groceries, post.transport, post.leisure]),
        ])
        doc.saveCheckbooks([Checkbook(name: String(localized: "Chéquier"), startSerial: 4521001, count: 25, nextSerial: 4521001)])
        var card = Card(name: "Visa", serial: "4970 •••• •••• 1234")
        card.expiry = cal.date(byAdding: .year, value: 3, to: today)
        card.monthlyLimit = 1500
        doc.saveCards([card])
        doc.savePredefined([
            PredefinedOperation(name: String(localized: "Courses"), label: String(localized: "Supermarché"),
                                post: post.groceries, mode: "Carte", kind: .debit, amount: 0),
            PredefinedOperation(name: String(localized: "Carburant"), label: String(localized: "Station-service"),
                                post: post.transport, mode: "Carte", kind: .debit, amount: 0),
        ])

        func status(_ date: Date) -> OperationStatus {
            if date > today { return .planned }
            return cal.dateComponents([.day], from: date, to: today).day! > 7 ? .pointed : .engaged
        }
        func op(_ date: Date, _ label: String, _ post: String, _ mode: String, _ amount: Double,
                note: String = "") -> Operation {
            Operation(date: date, label: label, post: post, mode: mode,
                      kind: amount < 0 ? .debit : .credit, amount: amount, status: status(date), note: note)
        }

        let groceries: [(Int, Double, String)] = [
            (3, -84.32, String(localized: "Supermarché")), (10, -61.75, String(localized: "Marché")),
            (17, -92.18, String(localized: "Supermarché")), (24, -47.60, String(localized: "Boulangerie")),
        ]
        let fuel: [Double] = [-62.40, -58.90, -65.10, -60.25]
        let leisure: [(Int, Double, String)] = [
            (8, -24.00, String(localized: "Cinéma")), (15, -38.50, String(localized: "Restaurant")),
            (22, -15.99, String(localized: "Abonnement musique")),
        ]
        let energy: [Double] = [-96.00, -118.40, -104.75, -99.30]
        var cheque = 4521001

        for m in 0...3 {
            let month = RBKLogic.expand("<M>", date: day(m, 1))
            func add(_ o: Operation, splits: [SubOperation] = [], transferTo: URL? = nil) {
                guard o.date <= cal.date(byAdding: .day, value: 10, to: today)! else { return }
                var o = o
                if o.mode == "Chèque" {
                    o.reference = String(cheque)
                    cheque += 1
                }
                doc.add(o, splits: splits, transferTo: transferTo)
            }
            add(op(day(m, 1), String(localized: "Salaire \(month)"), post.salary, "Virement", 2450))
            add(op(day(m, 5), String(localized: "Loyer \(month)"), post.housing, "Prélèvement", -850))
            add(op(day(m, 7), String(localized: "Électricité et gaz"), post.energy, "Prélèvement", energy[m]))
            add(op(day(m, 2), String(localized: "Épargne mensuelle"), post.savings, "Virement", -200), transferTo: savingsURL)
            for (d, amount, label) in groceries {
                add(op(day(m, d), label, post.groceries, "Carte", amount + Double(m) * 1.15))
            }
            add(op(day(m, 12), String(localized: "Station-service"), post.transport, "Carte", fuel[m]))
            add(op(day(m, 20), String(localized: "Navigo"), post.transport, "Prélèvement", -86.40))
            for (d, amount, label) in leisure {
                add(op(day(m, d), label, post.leisure, "Carte", amount))
            }
            if m % 2 == 1 {
                add(op(day(m, 14), String(localized: "Pharmacie"), post.health, "Carte", -18.70))
                add(op(day(m, 26), String(localized: "Médecin"), post.health, "Chèque", -30))
            }
            if m == 2 {
                let total = -126.40
                let splits = RBKLogic.rebalanceSplits(
                    [SubOperation(label: String(localized: "Ampoules et piles"), post: post.misc, amount: -23.90)],
                    total: total, defaultPost: post.groceries)
                add(op(day(m, 27), String(localized: "Hypermarché"), post.groceries, "Carte", total,
                       note: String(localized: "Courses du mois et petit matériel pour la maison.")), splits: splits)
                add(op(day(m, 18), String(localized: "Cadeau d'anniversaire"), post.misc, "Chèque", -45))
            }
        }
        // A forecast a little after today, to show planned transactions.
        doc.add(op(cal.date(byAdding: .day, value: 12, to: today)!, String(localized: "Assurance habitation"),
                   post.housing, "Prélèvement", -186.50))

        // Monthly schedules whose next occurrence is next month, so nothing is created on opening.
        let next = cal.date(byAdding: .month, value: 1, to: day(3, 1))!
        func schedule(_ name: String, _ label: String, _ post: String, _ mode: String, _ amount: Double, _ d: Int) -> ScheduledOperation {
            let date = cal.date(byAdding: .day, value: d - 1, to: next)!
            return ScheduledOperation(name: name, label: label, post: post, mode: mode,
                                      kind: amount < 0 ? .debit : .credit, amount: amount, status: .planned,
                                      startDate: date, endDate: date, every: 1, unit: .month, nextDate: date,
                                      isActive: true, unlimited: true, daysBefore: 0)
        }
        doc.saveScheduled([
            schedule(String(localized: "Salaire"), String(localized: "Salaire <M>"), post.salary, "Virement", 2450, 1),
            schedule(String(localized: "Loyer"), String(localized: "Loyer <M>"), post.housing, "Prélèvement", -850, 5),
        ])

        // Interest on the savings account at the start of the period.
        savings.add(Operation(date: day(0, 15), label: String(localized: "Intérêts"), post: post.interest, mode: "Virement",
                              kind: .credit, amount: 6.12, status: .pointed))

        if let error = doc.lastError ?? savings.lastError { throw DemoError.write(error) }
        return Files(checking: checkingURL, savings: savingsURL)
    }

    enum DemoError: Error, CustomStringConvertible {
        case write(String)
        var description: String { if case .write(let s) = self { return s } else { return "" } }
    }
}
