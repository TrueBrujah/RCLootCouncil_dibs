# Données synthétiques communes aux 9 maquettes

Toutes les données sont **fictives** (aucun nom de joueur, de guilde ou d'objet tiré des captures
ou de SavedVariables réels). Les champs, colonnes, statuts et libellés reprennent ceux du code
(`OfficerUI.lua`, `PreDibs.lua`, `Disputes.lua`, `Permissions.lua`) ; seules les valeurs sont inventées.

## Contexte de scénario (identique pour les 3 concepts)

- Mardi, 19:20 — 40 min avant le pull. Addon **0.8.10**. UI en anglais (langue par défaut de l'addon).
- Guilde : **Example Guild**, royaume `Stormrage`. Saison : **Season 1** (Active). Ledger : **Primary (Active)**,
  second ledger *Alt Raid* (Proposed).
- Observateur : **Maelor-Stormrage**, rang 2 « Officer » → rôle `officer`. GM : **Thalric-Stormrage** (rang 0).
  Conséquence : les actions *GM-only* (`ledger.approve`, `backup.restore`, adoption des Loot Rules, publication du
  catalogue de saison) sont visibles mais désactivées avec la raison « Guild Master only ».
- Le joueur est dans un groupe de raid de 20 ; RCLootCouncil est chargé mais **dégradé**
  (`RC_MASTER_LOOTER_UNVERIFIABLE`) ; la synchro est **Ready** (`SYNC_READY`), 4 membres sur 33 en ligne avec l'addon.
- Readiness : 4/6 checks OK. Bloquant : « Rank Rules not published to SEASON_CATALOG ». Avertissement : « Guild Loot
  Rules not adopted ». Information : RC Master Looter non vérifiable (les attributions live ne pourront pas être validées).

## Compteurs (état « soirée de raid », valeurs non nulles pour démontrer la hiérarchie)

| Indicateur | Valeur |
|---|---|
| Active players | 33 |
| Needs reconciliation (Automatic Dibs) | 27 players / +34 Dibs sur 33 membres (« Reconcile all » indisponible tant que Rank Rules n'est pas publié → raison réelle `RECONCILIATION_UNAVAILABLE`, à présenter en langage clair) |
| Pending requests (Disputes) | 3 |
| Pending Pre-Dibs (à confirmer) | 5 |
| Pending awards (propositions) | 2 |
| Vault review | 1 |
| Granted / Used / Corrections | 41 / 12 / 1 |
| Awards / recipients | 9 / 7 |

## Joueurs (14 lignes visibles, 33 au total)

Colonnes Dibs Administration : Player, Rank, Balance. Colonnes Automatic Dibs : Expected, Assigned, Difference, Status.
Colonnes Statistics : Transactions, Awards, Granted, Used, Corrections, Coverage.

| Player | Rank (index) | Balance | Granted | Used | Expected | Assigned | Status |
|---|---|---|---|---|---|---|---|
| Aldwyn-Stormrage | Officer (2) | 2 | 3 | 1 | 1 | 0 | Needs action |
| Brisa-Stormrage | Veteran (3) | 1 | 2 | 1 | 2 | 0 | Needs action |
| Caldrith-Stormrage | Member (4) | 1 | 1 | 0 | 1 | 1 | Aligned |
| Dunmar-Stormrage | Veteran (3) | 0 | 2 | 2 | 2 | 0 | Needs action |
| Eowyne-Stormrage | Master (1) | 3 | 4 | 1 | 1 | 0 | Needs action |
| Fenwick-Stormrage | Member (4) | 1 | 1 | 0 | 1 | 1 | Aligned |
| Garnet-Zul'jin | Member (4) | 1 | 1 | 0 | 1 | 0 | Needs action |
| Hallowe-Stormrage | Officer (2) | 2 | 2 | 0 | 1 | 0 | Needs action |
| Ivar-Stormrage | Initiate (5) | 0 | 0 | 0 | 0 | 0 | Rank disabled |
| Jorun-Stormrage | Veteran (3) | 2 | 3 | 1 | 2 | 0 | Needs action |
| Kestrel-Stormrage | Member (4) | 1 | 1 | 0 | 1 | 0 | Needs action |
| Lyssa-Stormrage | Veteran (3) | 1 | 2 | 1 | 2 | 0 | Needs action |
| Maelor-Stormrage | Officer (2) | 2 | 3 | 1 | 1 | 0 | Needs action |
| Seraphine-Stormrage | Veteran (3) | 2 | 3 | 1 | 2 | 0 | Needs action |

(*Seraphine* est le joueur sélectionné dans les écrans « détail ».)

Historique de Seraphine (ledger, plus récent d'abord) :
`2026-11-02 19:05 · Season grant +1 · Rank allocation` ;
`2026-11-02 18:40 · Pre-Dib confirmed · Radiant Vanguard Helm (Heroic) · reserved` ;
`2026-10-31 22:12 · Dib used −1 · Gloaming Edge (Heroic) · RC award RC-0412` ;
`2026-10-29 21:03 · Season grant +2 · Rank allocation`.

## Pre-Dibs par boss (Mode : **Wild Open** ; modes réels : `WILD_OPEN`, `ENCOUNTER`)

Instance fictive « Sample Raid » (les boss sont des libellés génériques, pas des noms de contenu réel).

| Encounter | Item (fictif) | Difficulty | Pre-Dibs | Statut le plus avancé |
|---|---|---|---|---|
| Encounter 1 | Radiant Vanguard Helm | Heroic | 3 | Confirmed |
| Encounter 1 | Gloaming Edge | Heroic | 1 | Pending |
| Encounter 2 | Voidcaller's Vestments | Heroic | 2 | Pending |
| Encounter 3 | Seal of the Lantern-Warden | Mythic | 0 | — |

Pre-Dib Requests (colonnes réelles : Date, Player, Status, Item, Difficulty, Mode, Sync) :
`11-02 18:40 · Seraphine · Confirmed · Radiant Vanguard Helm · Heroic · Wild Open · Delivered`,
`11-02 18:22 · Brisa · Pending · Gloaming Edge · Heroic · Wild Open · Delivered`,
`11-02 17:55 · Jorun · Pending · Voidcaller's Vestments · Heroic · Wild Open · Queued`.

## Requests (tickets/disputes) — statuts réels : Open · Under review · Need information · Resolved · Rejected · Closed · Archived

| ID | Player | Catégorie | Statut | Âge |
|---|---|---|---|---|
| R-1042 | Dunmar | Wrong item recorded | Need information | 2 h |
| R-1041 | Garnet | Missing award | Open | 5 h |
| R-1039 | Kestrel | Balance question | Under review | 1 j |

## Pending awards (propositions à confirmer ; colonnes : Player, Item, Award reference, Submitted by, Confirm)

`Hallowe · Gloaming Edge · RC-0431 · Maelor` ; `Eowyne · Voidcaller's Vestments · RC-0432 · Maelor`.

## Rank Rules (Season 1 ; brouillon local non publié)

| Rank | Enabled | Starting Dibs | Brouillon modifié |
|---|---|---|---|
| 0 Guild Master | oui | 1 | non |
| 1 Master | oui | 1 | non |
| 2 Officer | oui | 1 | non |
| 3 Veteran | oui | 2 | **oui (1 → 2)** |
| 4 Member | oui | 1 | non |
| 5 Initiate | **non** | 0 | **oui (désactivé)** |
| 6 Trial | non | 0 | non |

Validation à illustrer : « Veteran starting Dibs 2 exceeds Officer 1 — rank order warning » (avertissement non bloquant) ;
« Rules are a local draft; the Guild Master must publish to SEASON_CATALOG ».

## Loot Rules (familles réelles ; options : Draft RC, Draft Adventure Guide, Button template)

Armor Tokens (TOKEN_SET) · Curio tokens (TOKEN) · Mounts (MOUNTS) · Pets (PETS) · Recipes (RECIPE) · Decor (DECOR) ·
Cosmetic (COSMETIC) · Other (OTHER). Templates : `Standard`, `Tokens only`.
Eligibility (recommandation par catégorie) : Curio Allowed · Tier Set Allowed · Token Allowed · Mount Blocked ·
Pet Blocked · Cosmetic Blocked · Catalyst Blocked.

## Pre-Dibs / Announcements / Settings (champs réels)

- Active season request mode : Wild Open ▾ ; Allow public pre-dibs ☑.
- Announcements : Enable public announcements ☑, public channel *Guild*, Enable officer announcements ☑, officer channel *Officer*,
  Raid reminder message `[Dibs] Review your eligible Pre-Dibs before the encounter. [%date %time]`.
- Settings (système) : Language *Auto (WoW client)* ; Default allocation 1 (0–20) ; Highest officer rank index 2 (1–9) ;
  Installation mode *Automatic* ; Default sync interval 5 min (1–60) ; Show raid entry Dib prompt ☐.

## Synchronisation

Transport `SYNC_READY` · Protocol `LEGACY_LOCAL` · Policy *Not adopted* · Season catalog revision 0 · Pending award proposals 2.
Peers : 4 online (Compatible, Synchronized), 29 offline (« Waiting for login »).
