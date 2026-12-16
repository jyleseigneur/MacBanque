<p align="center"><img src="Docs/logo/macbanque.svg" width="128" alt="MacBanque"></p>

# MacBanque

*[Version française](README.fr.md)*

MacBanque is a personal bank account manager for macOS and a **functional clone of RealBank 1.8.3**, the account software written by Pierre-Jean Goulier (Realworks, 2008–2010). RealBank no longer runs on recent Macs because it is a 32-bit REALbasic application; MacBanque reproduces its windows, features and behaviour in a modern SwiftUI application, written from scratch, so that RealBank users can keep working with their accounts.

**MacBanque opens and edits RealBank `.rbk` files directly, with no conversion.** An account can be used in either program, back and forth.

The interface is available in English and French and follows the system language (English for any other language).

![RealBank and MacBanque on the same file](Docs/captures/comparaison-realbank-bankmanager.png)

## Download

The latest version, signed and notarized by Apple, is on the [Releases](https://github.com/jyleseigneur/MacBanque/releases) page. It needs macOS 14 Sonoma or later and runs natively on Apple silicon and Intel Macs.

Download the `.dmg`, open it and drag MacBanque into the Applications folder.

## Features

All features follow the RealBank manual:

- **Account window**: Bank (blue), Committed (green) and Planned (red) balances, totals of the selection, running balance, checkbox reconciliation, expandable splits, notes and attachments, context menu (status, category, payment method).
- **Entry**: predefined transactions, date tags (`<M>`, `<m>`, `<A>`, `<T>`, `<j>`… with offsets such as `<M-1>`), automatic check numbers with an end-of-checkbook warning, split transactions with an automatically adjusted default line.
- **Configure**: categories with budgets and colours, category groups, payment methods, checkbooks, cards, predefined and scheduled transactions (missed occurrences are caught up when the account is opened, after confirmation).
- **Search**: operators `=  ≠  <  >  <->  […  …]  […]  [x]`, AND/OR logic, search inside splits, saved searches.
- **Category balance**: month × category table coloured against the budget, details on double click, charts per category, per month and of the running balance, CSV export.
- **Utilities**: bulk changes, renaming of categories and payment methods, duplicate removal, balance corrections, forecasts, card statement checks, purge of old entries, check deposits.
- **Bank**: OFX / QIF / CSV import with automatic matching, account details, IBAN key calculation, link to the bank's website.
- **File**: new, open, recent accounts, CSV export, backup copies, printing, and a global “My Accounts” window with totals.

## RealBank file compatibility

A `.rbk` file is an SQLite database of 13 tables (transactions, splits, categories, groups, payment methods, checkbooks, cards, predefined and scheduled transactions, owner, bank, balances, password). MacBanque:

- uses **RealBank's exact schema** for the accounts it creates;
- writes dates, signed amounts, statuses and the balance cache the way RealBank does;
- never enables the WAL journal and never vacuums the file, so row ids stay stable (splits refer to them);
- handles **internal transfers** like RealBank: both transactions are linked through the classic Mac OS path of the other account, and the mirror transaction is updated or deleted with the original;
- for an account **protected by a RealBank password**, offers read-only access or removing the protection (after a backup copy).

Data stored in the files (payment method names, default labels…) stays in French, as RealBank expects, whatever the interface language.

These points were checked against the real RealBank running in a Mac OS X 10.12 virtual machine: files created or modified by MacBanque open without errors in RealBank, and transfers created by one program are recognised by the other.

## Building from source

Requirements: Xcode 16 or later. No Apple developer account is needed: debug builds are signed to run locally.

```bash
# Core tests (reading/writing .rbk files and calculations), on RealBank's sample account
scripts/test-core.sh

# Build the application
xcodebuild -project BankManager.xcodeproj -scheme BankManager -derivedDataPath /tmp/bm-dd build
open /tmp/bm-dd/Build/Products/Debug/MacBanque.app
```

Project layout:

- `BankManager/Core`: SQLite access, `.rbk` file, model, pure logic, bank statement import.
- `BankManager/App`: window state, settings, formatting.
- `BankManager/Views`: one view per screen.
- `scripts/release.sh`: signed, notarized `.dmg` and `.zip` (needs the maintainer's Developer ID).

### Translations

French source text is used as the localization key; English translations live in `Localization/en.json`. After adding or changing a user-facing string:

```bash
xcodebuild -project BankManager.xcodeproj -scheme BankManager -derivedDataPath /tmp/bm-dd build
scripts/l10n.py /tmp/bm-dd   # regenerates BankManager/Localizable.xcstrings and lists missing translations
```

Contributions of other languages are welcome.

## Known limitations

- RealBank passwords cannot be verified (the encryption key is unknown); MacBanque can only remove the protection.
- Scheduled internal transfers are not supported.
- Check printing, `.chq` deposit slips and `.gbs` account groups are not supported.

## Support the project

MacBanque is free and open source. If you find it useful, you can support its development through [GitHub Sponsors](https://github.com/sponsors/jyleseigneur) or [Buy Me a Coffee](https://buymeacoffee.com/jyleseigneur), also available from the Help menu and the “Support” button of the global window.

Bug reports and suggestions: [GitHub issues](https://github.com/jyleseigneur/MacBanque/issues).
Technical contact: [macbanque@leseigneur.eu](mailto:macbanque@leseigneur.eu)

## License

MacBanque is released under the [GNU General Public License v3.0](LICENSE).

MacBanque is not affiliated with RealBank, Realworks or Pierre-Jean Goulier. RealBank is mentioned only to describe file compatibility. `Tests/Fixtures/Compte Exemple.rbk` is the sample account shipped with RealBank; it is kept so that the tests can compare MacBanque with the figures RealBank shows for this file.
