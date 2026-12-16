# Comparaison écran par écran avec RealBank 1.8.3

Méthode : RealBank tourne dans la VM Sierra (VMware Fusion) et il est piloté par vrais événements souris/clavier.
Les deux logiciels ouvrent le même `Compte Exemple.rbk` ; les valeurs lues à l'écran de RealBank sont devenues les valeurs attendues des tests (`scripts/test-core.sh`).

| Écran | Résultat | Écarts corrigés |
|---|---|---|
| Fenêtre compte | Soldes, solde progressif, couleurs, pointage identiques | Lisibilité de la ligne sélectionnée |
| Virement interne | Format identique, reconnu dans les deux sens | — (format découvert : `linkid=1`, chemin HFS) |
| Opérations programmées | Mêmes champs | Codes de périodicité : Jours 0, Semaines 1, Mois 2, **Trimestres 3**, Année 4 (le trimestre manquait) |
| Balance des postes | **Chiffres identiques à la cellule près** ([image](captures/comparaison-balance.png)) | Groupes de postes dépliables, colonnes Moyenne et Résultat, ligne Soldes, cellules vides, tri alphabétique, option « Uniquement les opérations pointées », période par défaut, pourcentage tronqué comme RealBank |
| Chercher | Mêmes opérateurs | Critères « Note » et « Possède une pièce jointe » ajoutés |
| Postes, groupes, modes, chéquiers, cartes, prédéfinies | Mêmes champs | — |

## Différence volontaire

Dans la balance, pour les postes affichés à l'intérieur d'un groupe, RealBank calcule la moyenne sur un mois de moins que la période
(Alimentation : −984,55 € ÷ 5 = −196,91 € sur une période de 6 mois), alors que tous les autres postes et le groupe lui-même sont divisés par 6.
C'est très probablement un bug de RealBank ; BankManager divise toujours par le nombre de mois de la période (−164,09 €).

## Reste à comparer

Paramètres du compte (Banque), Préférences, Pointage automatique avec un vrai relevé, Remise de chèques, impression.
