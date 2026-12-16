import Foundation

// Builds "Aller-retour.rbk" from the sample with BankManager's core, to be opened in RealBank.
// Usage: roundtrip <sample.rbk> <output.rbk>
let src = URL(fileURLWithPath: CommandLine.arguments[1])
let dst = URL(fileURLWithPath: CommandLine.arguments[2])
try? FileManager.default.removeItem(at: dst)
try FileManager.default.copyItem(at: src, to: dst)
let doc = try AccountDocument(url: dst)
let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"

var posts = doc.posts
posts.append(Post(name: "Santé", budget: -60, color: RGB(red: 200, green: 40, blue: 40), type: 0))
doc.savePosts(posts)

var op = Operation()
op.date = f.date(from: "2008-06-12")!; op.label = "Pharmacie (BankManager)"; op.post = "Santé"; op.mode = "Chèque"
op.reference = String(doc.nextChequeNumber(forMode: "Chèque")!); op.kind = .debit; op.amount = 23.40; op.status = .engaged
op.note = "Écrit par BankManager"
doc.add(op)

var split = Operation()
split.date = f.date(from: "2008-06-14")!; split.label = "Hypermarché ventilé (BankManager)"; split.post = "Alimentation"
split.mode = "Carte"; split.kind = .debit; split.amount = 150; split.status = .pointed
let subs = RBKLogic.rebalanceSplits([SubOperation(label: "Ampoules", post: "Maison", amount: -30),
                                     SubOperation(label: "T-shirt", post: "Habillement", amount: -20)],
                                    total: -150, defaultPost: "Alimentation")
doc.add(split, splits: subs)

var credit = Operation()
credit.date = f.date(from: "2008-06-28")!; credit.label = "Paye (Juin) (BankManager)"; credit.post = "Salaires"
credit.mode = "Virement"; credit.kind = .credit; credit.amount = 2000; credit.status = .planned
doc.add(credit)

var sched = doc.scheduled
var s = ScheduledOperation(); s.name = "Assurance"; s.label = "Assurance (<M>)"; s.post = "Assurances"; s.mode = "Prélèvement"
s.kind = .debit; s.amount = 45; s.status = .engaged; s.startDate = f.date(from: "2008-07-10")!; s.endDate = f.date(from: "2009-07-10")!
s.every = 1; s.unit = .month; s.nextDate = f.date(from: "2008-07-10")!; s.isActive = true
sched.append(s)
doc.saveScheduled(sched)

print("Banque \(doc.balances.bank)  Engagé \(doc.balances.engaged)  Prévu \(doc.balances.planned)  erreurs: \(doc.lastError ?? "aucune")")
