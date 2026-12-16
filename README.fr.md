<p align="center"><img src="Docs/logo/macbanque.svg" width="128" alt="MacBanque"></p>

# MacBanque

*[English version](README.md)*

MacBanque est un **clone fonctionnel de RealBank 1.8.3**, le logiciel de gestion de comptes de Pierre-Jean Goulier (Realworks, 2008-2010), qui ne fonctionne plus sur les Mac récents (application 32 bits REALbasic). Il en reproduit les fenêtres, les fonctions et le comportement dans une application moderne (SwiftUI, macOS 14+), écrite entièrement de zéro, pour que les utilisateurs de RealBank puissent continuer à gérer leurs comptes.

**MacBanque ouvre et modifie directement les fichiers `.rbk` de RealBank**, sans conversion. Un compte peut être utilisé alternativement dans les deux logiciels.

![RealBank et MacBanque sur le même fichier](Docs/captures/comparaison-realbank-bankmanager.png)

## Compatibilité avec le format RealBank

Un fichier `.rbk` est une base SQLite de 13 tables (opérations, ventilations, postes, groupes, modes de paiement, chéquiers, cartes, opérations prédéfinies et programmées, titulaire, banque, soldes, mot de passe). MacBanque :

- reprend **le schéma exact** de RealBank pour les comptes qu'il crée (même SQL, pages de 1 Ko) ;
- écrit les dates, les montants signés, les statuts (`0` pointé, `1` engagé, `2` prévu) et le cache des soldes (ligne 2 de `TableBalance`) comme RealBank ;
- n'active jamais le journal WAL et ne compacte pas le fichier : les numéros de ligne restent stables, car les ventilations y font référence ;
- gère les **virements internes** exactement comme RealBank : les deux opérations portent `linkid = 1` et, dans `linkpath`, le chemin au format Mac classique (`Macintosh HD:Users:…`) du compte d'en face. L'opération miroir est retrouvée par ce lien, le libellé et le montant opposé, puis modifiée ou effacée avec l'originale. Si les comptes ont été déplacés (par exemple copiés depuis l'ancien Mac), le compte d'en face est cherché dans le même dossier ;
- pour un compte **protégé par un mot de passe RealBank**, propose soit la lecture seule, soit de retirer la protection (après une copie de sécurité). Le mot de passe est chiffré avec une clé interne à RealBank (7 octets + longueur du mot de passe, aléatoire à chaque fois) et ne peut pas être vérifié, mais les opérations, elles, n'ont jamais été chiffrées : le mot de passe ne verrouillait que l'ouverture dans RealBank. Vérifié : RealBank rouvre ensuite le compte sans demander de mot de passe.

Vérifié le 30/09/2026 : un virement interne créé par MacBanque est reconnu et modifié par RealBank, qui met à jour l'opération miroir ([capture](Docs/captures/realbank-modifie-virement-bankmanager.png)). Autre vérification : un fichier créé et modifié par MacBanque (nouveau poste, chèque, opération ventilée, opération programmée) s'ouvre sans erreur dans le vrai RealBank, qui génère les échéances programmées attendues ([capture](Docs/captures/realbank-ouvre-fichier-bankmanager.png)).

## Fonctions

Toutes les fonctions sont reprises du manuel de RealBank :

- **Fenêtre compte** : soldes Banque (bleu) / Engagé (vert) / Prévu (rouge), cumuls de la sélection, tableau avec solde progressif, pointage par case à cocher, ventilations dépliables, notes et pièces jointes, couleurs BEP ou RD, menu contextuel (statut, poste, mode).
- **Saisie** : opérations prédéfinies, balises `<M>`, `<m>`, `<A>`, `<a>`, `<T>`, `<t>`, `<s>`, `<j>`, `<?>` avec décalages (`<M-1>`), numéro de chèque automatique et alerte de fin de chéquier, ventilation avec ligne « Par défaut » recalculée, boutons *Valider et continuer*, *Valider et arrêter*, *Sortir de la saisie* et *Tout annuler*.
- **Configurer** : postes (budget, couleur), groupes de postes (contrôles de cohérence), modes de paiement (Virement, Remise et Fictif protégés), chéquiers, cartes, opérations prédéfinies et programmées (rattrapage des échéances à l'ouverture, avec confirmation).
- **Chercher** : opérateurs `=  ≠  <  >  <->  […  …]  […]  [x]`, logique ET/OU, recherche dans les ventilations, recherches sauvegardées.
- **Balance des postes** : tableau mois × poste coloré selon le budget, détail par double clic, graphiques par poste (avec ligne de budget), par mois (sectoriel) et de solde dynamique, actualisation des budgets, export CSV.
- **Utilitaires** : changement groupé, renommage dynamique d'un poste ou d'un mode, suppression des doublons, correction du solde pointé ou des soldes initiaux, prévisions, vérification des cartes (période selon le jour d'échéance), purge des écritures, remise de chèques.
- **Banque** : import OFX / QIF / CSV, pointage automatique avec rapprochement, paramètres du compte, RIB et IBAN (calcul de la clé), connexion au site de la banque.
- **Fichier** : créer, ouvrir, comptes récents, export CSV, copie de sécurité (`_bkp_AAAA-MM-JJ`), impression, fenêtre globale « Mes comptes » avec totaux.

## Téléchargement

La dernière version signée et notarisée par Apple (macOS 14 Sonoma ou plus récent, Mac Apple Silicon ou Intel) est sur la page [Releases](https://github.com/jyleseigneur/MacBanque/releases).

## Développement

```bash
# Tests du cœur (lecture/écriture .rbk et calculs), sur le compte d'exemple de RealBank
scripts/test-core.sh

# Compilation de l'application
xcodebuild -project BankManager.xcodeproj -scheme BankManager -derivedDataPath /tmp/bm-dd build

# Captures des fenêtres (sans autorisation d'enregistrement de l'écran)
scripts/snapshots.sh /tmp/captures [editor|edit-split|configure|search|balance-result|settings|pointing|forecast]
```

Langues : l'interface est en anglais (langue par défaut) et en français, choisie d'après la langue du système. Le texte français du code sert de clé ; les traductions anglaises sont dans `Localization/en.json`. Après avoir ajouté ou modifié un texte :

```bash
xcodebuild -project BankManager.xcodeproj -scheme BankManager -derivedDataPath /tmp/bm-dd build
scripts/l10n.py /tmp/bm-dd   # régénère BankManager/Localizable.xcstrings et liste les textes sans traduction anglaise
```

Organisation :

- `BankManager/Core` : accès SQLite, fichier `.rbk`, modèle, logique pure, relevés bancaires.
- `BankManager/App` : état des fenêtres, réglages, formatage.
- `BankManager/Views` : une vue par écran.

Les valeurs attendues des tests proviennent de l'écran de RealBank. RealBank tourne dans une VM Mac OS X 10.12 Sierra (VMware Fusion 13.5.2 sur un iMac Intel), pilotée par SSH et VNC.

## Soutenir le projet

MacBanque est gratuit et libre. S'il t'est utile, tu peux soutenir son développement via [GitHub Sponsors](https://github.com/sponsors/jyleseigneur) ou [Buy Me a Coffee](https://buymeacoffee.com/jyleseigneur) (menu Aide ou bouton « Soutenir » de la fenêtre globale).

Contact technique : [macbanque@leseigneur.eu](mailto:macbanque@leseigneur.eu)

## Licence

[GNU GPL v3](LICENSE). MacBanque n'est ni affilié à RealBank ni à son auteur ; RealBank est cité uniquement pour la compatibilité de format. `Tests/Fixtures/Compte Exemple.rbk` est le compte d'exemple fourni avec RealBank ; il est conservé pour que les tests comparent MacBanque aux chiffres que RealBank affiche pour ce fichier.

## Reste à faire

- Vérifier un mot de passe RealBank (clé de chiffrement inconnue) : MacBanque ne sait que retirer la protection.
- Virements internes programmés (champ `linkfile` des opérations programmées) : format non vérifié, non géré.
- Impression des chèques, bordereau `.chq` et groupes de comptes `.gbs`.
- Comparaison automatisée écran par écran avec RealBank (le pilotage de la VM est prêt).
