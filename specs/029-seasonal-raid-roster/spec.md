# Feature Specification: Roster saisonnier et inscriptions aux raids

**Feature Branch**: `029-seasonal-raid-roster`

**Created**: 2026-11-03

**Status**: Implementation in progress — canonical season identity and additive schema migration are implemented locally; lifecycle, activation, review and sync gates remain in progress

**Input**: User direction: manage a raid season from draft through registration, officer review, Dibs allocation, activation, completion, and archive as one lifecycle; preserve player signup, read-only roster, Main/Alt identity, audit, and statistics.

## Clarifications

### Session 2026-12-06 — revision history, restore and shared policy drafts

- GM/Officer may open any immutable season configuration revision and see its
  published rules, Core criteria, dates, registration window and raid nights,
  together with author, timestamp, action and reason, compared with the current
  revision. Players never see this administrative history.
- Restoring never rewrites history. A restore republishes the selected
  revision's content as a new revision N+1 through the existing publish paths:
  rules/Core criteria as a policy publication, and dates/registration/raid
  nights as a timing edit allowed only before activation. Each restore requires
  a reason (prefilled with the source revision), a preview of the changes and
  an explicit confirmation; a stale preview is refused. No new revision field
  is introduced, so existing clients keep validating restored revisions.
- One shared draft per season holds proposed rules, Core criteria and timing.
  It is visible and editable only by GM/Officers, never by players, and never
  changes published rules, enrollments, timing, activation or any ledger until
  it is explicitly published. Drafts are transported only on the WoW OFFICER
  channel to peers advertising support, and receivers validate the actual
  GM/Officer sender; an officer without officer-chat access simply does not
  receive them.
- Draft saves are versioned: saving from an outdated draft revision is refused
  while the local text is kept and the latest draft can be reloaded. Concurrent
  saves of the same draft revision converge deterministically and the losing
  text stays recoverable locally. Publishing a draft closes it; discarding a
  draft requires a reason. Closed drafts remain in a bounded GM/Officer-only
  draft history.

### Session 2026-12-06 — approved pre-activation timing edits

- GM/Officer may edit season start/end, registration start/end and the existing
  weekly raid-night schedule after registration opens, but only before activation
  (`REGISTRATION_OPEN`, `REVIEW`, `READY`). Active, completed and archived seasons
  remain locked. Draft editing retains its existing separate save workflow.
- A required reason, captured revision, preview of the resulting effective
  registration status and explicit confirmation precede an immutable audited
  timing revision. Changed input, reason, revision or effective status invalidates
  confirmation. Existing chronology, seven-night bounds and per-night metadata
  remain enforced. No enrollment, policy, allocation, lifecycle transition or
  ledger operation is changed by a timing save.
- Receivers validate the actual GM/Officer sender and the same timing-only
  boundary; peers without the new capability must not receive an unsupported
  timing revision as if it were compatible.
- Player text is the published rules revision, not the Officer's unsaved preview.
  The Officer publish action must remain visible before the rich-text editor;
  both surfaces explain that local preview changes do not publish automatically.

### Session 2026-12-06 — automatic player refresh after policy publication

- After a player client successfully adopts a verified `SEASON_POLICY_PUBLISHED`
  revision, an open Player rules view for that season refreshes without requiring
  navigation or a manual refresh and shows a localized update notice, while
  preserving any in-progress enrollment fields.
- This applies only to the published policy revision. Draft saves and other
  uncommitted Officer edits never refresh or appear in Player UI. A closed view
  renders the latest locally adopted rules when next opened; an offline client
  catches up through the existing synchronization flow when it next exchanges
  valid digests/details.

### Session 2026-12-06

- Q: Si vous décochez un rôle qui rend la spécialisation principale ou secondaire incompatible, que doit faire le formulaire? → A: Effacer les spécialisations incompatibles, afficher un avis localisé et demander une nouvelle spécialisation principale compatible.
- Q: Si la classe du personnage inscrit n’est pas connue automatiquement, le formulaire doit-il permettre au joueur de la choisir pour afficher les bonnes spécialisations? → A: Oui; lorsque WoW ne peut pas identifier la classe, le joueur peut la choisir.

### Session 2026-12-04 — retours Retail

- The plain-text editing helpers described below remain the baseline behavior for
  the 029 corrections themselves. A separate user-approved feature, 031, now
  introduces an independent rich-text library and its first integration uses
  the existing season `description` and `raidRules` values without changing
  their storage, revision, authorization, or synchronization contracts. No
  calendar event description field is introduced by this integration; that
  would require a separately versioned calendar operation contract.
- The preview is source editing plus rendered display, not WYSIWYG. Any style
  that the supported Retail APIs cannot faithfully render remains explicitly
  unsupported or uses a documented fallback.
- Dans une catégorie Mythic, la voie `CORE_PROGRESSION` porte explicitement le
  libellé Core Raider, sauf nom publié différent par la guilde. Il s'agit d'une
  demande, jamais d'une auto-promotion. Le joueur voit que seuls les GM/officiers
  décident et consulte les critères publiés; aucun seuil de présence n'est inventé.
- Cliquer une journée marquée par une borne d'inscription ouvre directement
  l'inscription joueur ou les opérations officier de la même saison, y compris
  sans calendrier initialisé. Le sous-onglet de destination est explicite.
- Le correctif Rank Rules de Guided Setup privilégie la saison explicitement
  sélectionnée, puis la saison comptable courante, puis l'unique saison éditable.
  Il ouvre les rangs de Configuration sans changer la saison comptable active.
  Plusieurs saisons sans choix déterminant nécessitent une sélection explicite.
- Operations affiche dates disponibles, état, nombre d'inscriptions approuvées et prochaine
  étape; Summary affiche une explication et des raccourcis plutôt qu'un cadre vide.
- Le catalogue publié se modifie par champs nommés (identifiant immuable, nom,
  description, actif), avec sauvegarde explicite et contrôle de révision. Les
  entrées historiques sont conservées; aucun nouveau statut n'est inventé.
- Les aides d'édition de texte restent sans nouvelle syntaxe persistée : listes,
  URL à copier et aperçu texte. Un vrai WYSIWYG gras/italique inline n'est pas
  garanti par AceGUI/SimpleHTML; il reste une limitation distincte, non une
  permission d'intégrer une bibliothèque ou de modifier le format synchronisé.

### Session 2026-12-03 — bornes civiles des soirées

- Les champs prévus par entrée `raidSchedule` sont `startDate` et `endDate`,
  facultatifs et indépendants, au format civil grégorien strict `YYYY-MM-DD`
  (années 0001–9999). Les bornes sont inclusives; si les deux sont présentes,
  la fin ne précède pas le début. Une borne absente est ouverte. Aucune
  conversion de fuseau ni comparaison implicite aux timestamps de saison.
- La copie prévue conserve ces bornes à l'identique sans modifier les dates de
  la saison cible. Les anciennes révisions et leurs hashes restent inchangés.
- **Blocage de compatibilité** : ces champs ne sont pas encore enregistrables
  ni synchronisables. Le service refuse leur écriture et leur réception plutôt
  que de les éliminer silencieusement; la copie est également refusée si elle
  les perdrait. La projection historique en lecture seule sait filtrer des
  candidats sur des bornes fournies, sans en faire des séances confirmées.
  La compatibilité des auteurs anciens et hors ligne reste un préalable.

### Session 2026-11-03

- Q: Comment traiter les champs « Dibs Used » et « Raid Token » du classeur dans cette feature? → A: Les omettre pour le moment.
- Q: À qui appartiennent les Dibs lors d’un changement de Main? → A: À la personne, pas au personnage; son solde courant suit son nouveau Main.
- Q: Quand un Main et ses alts possèdent déjà des soldes Dibs distincts, comment établir le solde unique de la personne? → A: Le GM ou l’officier examine les soldes liés et conserve celui du Main sélectionné; les autres soldes ne sont pas additionnés et toute correction est inscrite au ledger.
- Q: Que déclenche la fin des inscriptions par rapport à l’archive? → A: Elle ferme les inscriptions seulement. La saison reste consultable pendant toute sa durée et devient une archive en lecture seule sept jours après sa fin. Si aucune fin n’a été planifiée, un GM/officier termine explicitement la saison; le délai d’archive commence alors.
- Q: Quelles dates l’officier configure à la création d’une saison? → A: Le début de saison et le début des inscriptions sont requis dans l’interface; la fin des inscriptions et la fin prévue de la saison sont facultatives. Une fin d’inscription ne termine ni n’archive la saison.
- Q: Comment représenter les choix « AotC », « Core Raider » et « Casual » du classeur? → A: AotC correspond au statut saisonnier **Raider**. Les statuts et leurs explications sont présentés au joueur pendant l’inscription; les GM/officiers peuvent les ajouter ou les modifier avec un historique de versions par saison.
- Q: Que signifie la remise à zéro des rangs pour un nouveau raid? → A: Les désignations saisonnières de raid sont réévaluées pour chaque nouvelle saison. La feature ne modifie pas automatiquement les rangs natifs de la guilde WoW.

### Session 2026-11-07 — refonte du cycle de saison

- La saison de raid devient l’unique identité fonctionnelle; roster, règles, allocations de rang, réconciliation, ledger et synchronisation utilisent son même `seasonId`. Les enregistrements peuvent rester dans leurs modules/domaines actuels, mais aucun second identifiant de saison ne doit demander une liaison manuelle.
- Un GM/officier prépare la saison complète en brouillon. Créer ou modifier un brouillon ne change pas le ledger Dibs actif. Un officier active explicitement la saison après prévisualisation et résolution des blocages.
- Les inscriptions proposent une voie de progression selon les noms et horaires configurés par la guilde. Le joueur commence comme candidat; la promotion réelle est accordée par un GM/officier selon une règle configurée et versionnée pour la saison. Le jeudi et les noms Core Raider/Raider de la demande initiale sont des exemples de guilde, pas des libellés universels.
- La règle de promotion Core Raider peut être configurée par saison. Le seuil exact et la méthode de suivi des présences restent à décider; la première livraison ne présume pas d’un suivi automatique et permet une décision manuelle auditée.
- Les règlements de raid visibles par les joueurs et éditables par les GM/officiers sont versionnés par saison. Ils sont distincts des paramètres Dibs que l’addon peut appliquer techniquement.
- Les allocations Dibs restent configurées par rang de guilde pour chaque saison, conformément à la constitution. Elles ne sont calculées que pour les personnes/personnages approuvés dans le roster de la saison; les statuts Core/Raider ne changent pas à eux seuls les allocations.
- La réconciliation de saison est distincte du rapprochement Main/Alt des soldes historiques. Elle compare les participants approuvés à l’allocation de cette saison, montre un aperçu avant écriture et ne réécrit jamais les transactions existantes.
- Une saison brouillon n’est pas active. L’activation associe le roster approuvé et sa révision aux règles, allocations et ledger du même `seasonId`; un échec ne doit pas laisser un état partiellement actif.

### Session 2026-12-01 — création et édition guidées

- À la demande de l’utilisateur, la création directe d’une saison et l’édition d’un brouillon existant suivent le même parcours séquentiel en quatre étapes : informations et dates requises; dates facultatives et horaires; règlements et paramètres supplémentaires; récapitulatif et enregistrement explicite.
- Le bouton précédent conserve les valeurs saisies; le formulaire ne saute pas automatiquement vers une autre étape. Une erreur de validation ramène à l’étape qui contient le champ concerné.
- Guided Setup conserve ses étapes Choisir/Configurer/Vérifier et le même ordre de champs dans Configurer; aucun assistant imbriqué n’est ajouté. Enregistrer demeure une opération explicite de création ou de mise à jour du brouillon; cela ne publie pas les règles, n’ouvre pas les inscriptions et n’active pas la saison.

### Session 2026-12-01 — calendrier saisonnier et délégation limitée

- Le calendrier est propre à Dibs et présente une vue mensuelle; il ne crée ni ne
  modifie automatiquement les événements du calendrier Blizzard.
- Une saison peut contenir plusieurs groupes et instances. Un groupe peut jouer
  plusieurs instances et plusieurs groupes peuvent jouer la même instance. Les
  inscriptions demeurent saisonnières; les responsables répartissent ensuite les
  participants. Les événements simultanés sont permis, sans blocage de chevauchement.
- Les séances peuvent être ponctuelles ou hebdomadaires récurrentes; chacune
  indique sa date, son heure, sa durée, son instance, son groupe et sa difficulté.
  La modification d'une série propose cette séance, les séances futures ou toute
  la série. La date de fin de saison demeure facultative.
- Le GM peut désigner des responsables non officiers par raid ou groupe. Ils
  peuvent uniquement gérer l'horaire et les affectations des entités désignées;
  ils n'acquièrent aucun droit sur le ledger, les comptes Dibs, les inscriptions,
  les autres groupes, les règles ni le cycle de vie de la saison.
- L'utilisateur a expressément approuvé le 2026-12-01 l'exception opérationnelle
  limitée au principe XI de la constitution; elle ne modifie pas les droits de
  gestion Dibs. La réception synchronisée revalide l'auteur et la portée.

### Calendrier saisonnier — exigences approuvées

- **FR-059**: Les membres MUST pouvoir consulter un calendrier mensuel de la
  saison, naviguer entre les mois et voir pour chaque séance son groupe, son
  instance, sa date, son heure et sa difficulté. Une journée sans séance et un
  calendrier indisponible MUST être distingués. Pour un horaire historique
  dépourvu de groupe ou d'instance, ces champs MUST être signalés comme inconnus
  plutôt qu'inventés. La vue mensuelle présente les séances dans les cases des
  journées; lorsqu'elles ne tiennent pas toutes, elle indique le nombre restant
  et donne accès à la liste complète de la journée sélectionnée.
- **FR-060**: Un GM/officier autorisé et les responsables délégués dans leur
  portée MUST pouvoir créer et modifier des séances ponctuelles et des séries
  hebdomadaires. Deux séances MAY avoir la même date et la même heure; aucun
  chevauchement ne MUST bloquer leur enregistrement.
- **FR-061**: Modifier une série MUST proposer les portées « cette séance »,
  « cette séance et les suivantes » et « toute la série ». Les exceptions
  individuelles et les séances antérieures MUST rester identifiables; une
  modification ne MUST NOT les effacer silencieusement.
- **FR-062**: Les groupes, instances, séries et séances MUST posséder des
  identités stables et rester liés à leur saison. Un groupe MAY être associé à
  plusieurs instances et une instance à plusieurs groupes. Les affectations ne
  modifient pas l'inscription saisonnière ni l'éligibilité ou le solde Dibs.
- **FR-063**: Seul le GM actuel MUST pouvoir accorder ou révoquer une délégation
  opérationnelle explicite. À chaque écriture et réception, l'identité réelle,
  la guilde, la saison, la portée et l'autorisation courante MUST être vérifiées.
  Une autorité inconnue, périmée ou hors portée MUST être refusée.
- **FR-064**: Les délégués MUST NOT modifier les inscriptions, statuts,
  attributions Dibs, règles de guilde, transactions, autorisations, calendrier
  d'un autre groupe ou cycle de vie de la saison. Les décisions antérieures,
  comptes et historiques MUST rester inchangés.
- **FR-065**: La synchronisation MUST détecter les révisions périmées, branches
  concurrentes, clients incompatibles et dépendances manquantes; elle MUST
  préserver les données locales et signaler explicitement les conflits au lieu
  d'écraser silencieusement une modification.
- **FR-066**: Les saisons et horaires historiques MUST rester lisibles et
  inchangés. Leur présentation en calendrier MUST NOT inventer de groupe,
  responsable, participant ou instance; toute migration MUST être non destructive
  et réexécutable.
- **FR-067**: La saisie MUST distinguer dates invalides, fuseau utilisé et états
  de sauvegarde. Les occurrences MUST être produites de façon bornée pour la
  période affichée, y compris si la saison n'a aucune date de fin.
- **FR-068**: L'interface de préparation MUST guider un GM novice avec des
  explications simples, un récapitulatif et une sauvegarde explicite. Sauvegarder
  un brouillon MUST NOT ouvrir les inscriptions, publier les règles, activer la
  saison ou modifier un ledger.
- **FR-069**: Le calendrier MUST montrer les dates disponibles de début et fin
  d'inscription de la saison sélectionnée, séparément des séances de raid, même
  lorsque les données du calendrier local sont absentes. Le statut réel des
  inscriptions et la base de temps affichée MUST être explicites. Une sélection
  MUST ouvrir la saison correspondante dans le parcours joueur d'inscription ou
  le parcours officier de gestion, sous réserve des contrôles d'accès existants;
  elle MUST NOT ouvrir les inscriptions ni créer un événement persistant.
- **FR-070**: Un GM/officier MUST pouvoir ouvrir toute révision de configuration
  d'une saison et voir son règlement, ses critères Core, ses dates, sa fenêtre
  d'inscription et ses soirées de raid, avec auteur, date/heure, action et motif,
  ainsi qu'une comparaison champ par champ avec la révision courante. Cette vue
  MUST NOT être accessible aux joueurs.
- **FR-071**: Restaurer une révision MUST créer une nouvelle révision N+1 sans
  modifier ni supprimer l'historique. La restauration du règlement et des critères
  Core MUST passer par la publication de règles existante; celle des dates,
  inscriptions et soirées MUST passer par l'édition de calendrier existante et
  n'est permise qu'avant l'activation. Chaque restauration MUST exiger un motif,
  un aperçu des changements et une confirmation explicite invalidée par tout
  changement de révision, de source, de portée ou de motif.
- **FR-072**: Chaque saison MAY porter un brouillon partagé de règlement, critères
  Core et calendrier, consultable et modifiable seulement par GM/officiers.
  Enregistrer, recharger ou abandonner un brouillon MUST NOT modifier les règles
  publiées, le calendrier publié, les inscriptions, l'activation ou un ledger.
  Abandonner MUST exiger un motif. Publier le brouillon MUST utiliser les mêmes
  validations, aperçus et confirmations que FR-071 puis fermer le brouillon;
  les brouillons fermés MUST rester consultables dans un historique borné réservé
  aux GM/officiers.
- **FR-073**: Les brouillons MUST être transmis uniquement sur le canal OFFICER aux
  pairs annonçant cette capacité, et la réception MUST valider l'expéditeur réel
  GM/officier ainsi que le rôle local; une autorité inconnue MUST échouer fermée.
  Un enregistrement fondé sur une révision de brouillon périmée MUST être refusé
  en conservant le texte local; deux enregistrements concurrents de même révision
  MUST converger de façon déterministe, le texte écarté restant récupérable
  localement.
- **FR-074**: Après l'adoption réussie d'une révision `SEASON_POLICY_PUBLISHED`
  valide, une vue joueur ouverte qui affiche les règles de cette saison MUST se
  rafraîchir sans navigation ni action manuelle et afficher une indication
  localisée de mise à jour, sans perdre les champs d'inscription en cours. Les
  brouillons non publiés MUST NOT rafraîchir ni
  modifier une vue joueur. Une vue fermée MUST présenter les règles locales les
  plus récentes à sa prochaine ouverture; les clients hors ligne récupèrent les
  révisions lors de leur prochain échange de synchronisation valide.

### Calendrier visuel semaine — exigences approuvées (2026-12-23)

Décisions utilisateur du 2026-12-23, référence visuelle : calendrier de type
Reservio (grille hebdomadaire, événements en blocs positionnés).

- **FR-075**: Le calendrier saisonnier MUST offrir une vue semaine en grille
  horaire : sept colonnes de jours (semaine ISO, lundi en premier) et les heures
  en lignes verticales. Chaque séance MUST être rendue comme un bloc positionné
  à son heure de début, de hauteur proportionnelle à sa durée, affichant heure,
  groupe, instance et difficulté selon l'espace disponible. Les séances
  simultanées MUST se partager la largeur de la journée de façon déterministe;
  aucun chevauchement ne MUST être perdu ni inventé. La navigation semaine
  (précédente, suivante, aujourd'hui) MUST être cohérente avec la navigation
  mensuelle existante. Les statuts de projection (missing, unavailable, stale,
  conflicted, error) MUST être distingués exactement comme en vue mensuelle, et
  les champs inconnus MUST rester signalés inconnus plutôt qu'inventés (FR-059,
  FR-066 inchangés). Un bloc trop petit pour tout afficher MUST rester
  identifiable et donner accès au détail complet.
- **FR-076**: La surface calendrier MUST offrir une bascule Semaine/Mois. Le
  choix MUST être mémorisé par personnage et ne modifie ni la projection ni les
  données. La vue mensuelle (FR-059) MUST rester disponible et inchangée. Les
  deux vues MUST consommer le même contrat de projection bornée; aucune nouvelle
  autorité de lecture n'est créée.
- **FR-077**: Dans les contextes où l'édition est déjà permise, cliquer un
  créneau vide de la vue semaine MUST ouvrir l'éditeur de création existant
  pré-rempli avec cette date et cette heure; cliquer un bloc existant MUST
  ouvrir le parcours de détail/édition existant. L'édition elle-même MUST rester
  dans l'éditeur par formulaire (FR-060, FR-061 inchangés) : pas de
  glisser-déposer ni de redimensionnement dans la grille. Aucun nouveau chemin
  d'écriture n'est créé : mêmes contrôles d'autorité, même contrat
  ProtectedActions, mêmes confirmations et même sémantique d'attente. L'offre de
  création MUST être absente des contextes joueur ou en lecture seule, et rester
  soumise au blocage d'écriture actuel tant que la décision de déblocage du
  calendrier (ROSTER_FRESHNESS_UNAVAILABLE) n'est pas tranchée.
- **FR-078**: Le paradigme visuel MUST être cohérent partout où des dates de
  saison sont affichées ou saisies : la surface calendrier partagée joueur et
  officier propose la bascule Semaine/Mois; les champs de date des formulaires
  (assistant Configure, formulaires officier de saison) MUST utiliser le
  sélecteur visuel mensuel existant de façon homogène. La saisie d'heure et de
  durée MAY rester en listes déroulantes, comme dans la référence. Le calendrier
  visuel ne crée ni ne modifie aucun événement du calendrier Blizzard.

Non-objectifs confirmés : pas de déplacement d'événements dans la grille, pas de
redimensionnement de durée dans la grille, pas de synchronisation vers le
calendrier Blizzard, aucun changement aux règles d'autorité ou d'écriture.

### Analyse de la décision D3 — blocage d'écriture calendrier (2026-12-23)

Constats établis par lecture du code :

1. `SeasonCalendar.localWriteAvailability()` retourne **inconditionnellement**
   `false, "ROSTER_FRESHNESS_UNAVAILABLE"` : aucune opération calendrier ne peut
   être validée localement, et `ValidateReceivedOperation` rejette de même toute
   opération reçue après validation structurelle. Le sous-système d'écriture est
   donc désactivé au niveau service, pas seulement au niveau interface.
2. La justification inscrite dans le code : l'autorité d'écriture doit être
   prouvée avec une **fraîcheur de roster courante**; un rôle en cache est
   insuffisant car un officier rétrogradé pourrait encore écrire ou rejouer des
   opérations. Exigence distribuée : chaque récepteur doit pouvoir vérifier que
   l'émetteur était autorisé au moment de l'opération, et cette preuve doit
   survivre à la réplication.
3. Le reste du chemin d'écriture est entièrement construit et testé :
   interface → ProtectedActions (évaluation de permission, validation, combat)
   → ApplyLocalOperation (validation, chaînes de révision) → réplication SyncV2.
   Le verrou est un point unique et délibéré.

Options pour la décision (à trancher par l'utilisateur) :

- **Option A — preuve de fraîcheur roster** : exiger une fenêtre de fraîcheur
  GUILD_ROSTER_UPDATE à l'écriture et transporter une preuve vérifiable dans
  chaque opération. Aligné avec la justification inscrite; complexité élevée
  (vérification à réception d'une autorité passée, fenêtres de révocation,
  comportement hors ligne).
- **Option B — autorité ancrée au ledger/gouvernance** : dériver l'autorité des
  enregistrements de gouvernance répliqués (nommations d'officiers auditées),
  indépendamment de la fraîcheur roster live. Cohérent avec la séparation
  gouvernance/politique opérationnelle déjà architecturée; exige que la chaîne
  de gouvernance soit la référence d'autorité pour le calendrier.
- **Option C — écriture maître unique** : un seul client désigné (GM ou
  coordinateur de saison) écrit; les autres sont en lecture. Vérification
  simple, mais perte de la collaboration multi-officiers.

Les trois options ont des compromis sécurité/disponibilité distincts; aucune
n'est un correctif technique neutre. Conformément à la règle de gouvernance, ce
choix reste à l'utilisateur avant toute implémentation.

**Décision D3 actée (2026-12-23) : Option B — autorité ancrée au
ledger/gouvernance.** L'autorité d'écriture calendrier se dérive des
enregistrements de gouvernance répliqués (nommations d'officiers auditées),
indépendamment de la fraîcheur du roster live. L'implémentation MUST suivre le
même modèle de vérification que les autres écritures synchronisées existantes,
sans créer de second chemin d'autorité. Les opérations produites par un acteur
autorisé au moment de l'opération restent des preuves valides; la révocation
agit sur les écritures futures, conformément au modèle de gouvernance existant.

**Contrat d'implémentation D3 (2026-12-24).** Constat d'architecture : les
officiers n'existent pas comme ensemble répliqué dans les enregistrements de
gouvernance — la règle d'autorité des officiers y est définie par rang de
roster courant (`CURRENT_ROSTER_RANK`), c'est-à-dire que la gouvernance
**délègue** déjà la détermination des officiers au roster live. L'ancrage
gouvernance strict pour les officiers exigerait une cérémonie de nomination
répliquée nouvelle (extension du contrat de gouvernance, hors périmètre de ce
déblocage). En conséquence, l'autorité calendrier est vérifiée comme partout
ailleurs dans l'addon : `verifiedActor` rafraîchit le roster via
`Identity.RefreshRoster` à chaque validation, résout l'acteur, exige
l'unicité de l'identité dans le roster et croise `Permissions.GetGuildRole`
(rôles gm/officer) — aucun rôle en cache n'est jamais cru, y compris pour les
rejeux idempotents. `localWriteAvailability` ne rapporte plus que la présence
de l'infrastructure d'autorité; chaque écriture reste vérifiée individuellement
et échoue fermée (`AUTHORITY_UNAVAILABLE` / `GUILD_ADMIN_REQUIRED`).
`ValidateReceivedOperation` applique la **même** chaîne à l'émetteur distant;
les opérations validées restent des candidats de diagnostic en file
`calendarPending` (`CALENDAR_REMOTE_APPLY_UNAVAILABLE`) — l'application
distante automatique n'est pas implémentée et `remoteApplyAvailable` reste
`false`. Une rétrogradation non encore reflétée dans le roster live n'est pas
détectable localement, fenêtre acceptée identique à toutes les autres
écritures synchronisées; dès que le roster reflète la rétrogradation,
l'écriture est refusée. Suite à cette implémentation, l'offre d'édition de
FR-077/FR-079 est active pour les acteurs privilégiés; les contextes joueur et
lecture seule restent sans aucune action d'écriture.

**Écarts résiduels documentés (2026-12-24) :**
- FR-078 partiel : la surface joueur en lecture seule (`SeasonCalendarView`
  direct) ne propose pas encore la bascule Semaine/Mois — elle affiche la vue
  mois, complète et fonctionnelle. La bascule n'existe que dans le parcours
  contrôleur (officier). Aligner la surface lecture seule sur la bascule est du
  travail résiduel admis; la migration vers une surface contrôleur unique est
  la voie privilégiée mais exige le flux de projection bornée
  (`getProjectionPage`) dans le contrôleur.
- Les marqueurs d'inscription en vue semaine sont des annotations texte dans
  les en-têtes de jours; la navigation directe vers l'inscription par clic sur
  le jour marqué reste disponible en vue mois (désormais aussi dans le parcours
  contrôleur officier, correction du transfert des marqueurs).

### Calendrier-hub type Outlook — direction approuvée (2026-12-23)

Décisions utilisateur du 2026-12-23 : le calendrier visuel devient la surface
centrale — « un calendrier pour la création de saison, des événements » avec
« popup le menu de configuration des options RAID, Event, inscription » au clic
sur un bloc, à la manière d'Outlook, y compris pour des événements de guilde
au-delà des raids.

- **FR-079**: Cliquer une séance dans la vue semaine ou la vue mois MUST ouvrir
  un popup de configuration dans la surface calendrier, sans navigation vers un
  écran-liste intermédiaire. Le popup MUST présenter les détails de la séance
  (groupe, instance, date, heure, base horaire, durée, difficulté) et offrir les
  actions d'édition et d'annulation permises par l'autorité courante, qui MUST
  emprunter les parcours d'écriture existants (éditeur, portées de série,
  confirmations, sémantique d'attente). Aucun nouveau chemin d'écriture n'est
  créé; le blocage d'écriture actuel (décision D3 ouverte) s'applique sans
  exception. Les séances récurrentes MUST être distinguées des ponctuelles et
  ouvrir le parcours de portée existant.
- **FR-080** (cible, dépend des décisions D1/D3): la création et l'édition de
  saison ainsi que les fenêtres d'inscription MUST pouvoir être présentées depuis
  la surface calendrier. Cette exigence est subordonnée à la décision ouverte D1
  (chemin unique de création de saison) et ne crée aucun second chemin d'autorité.
- **FR-081** (cible, extension métier à spécifier): le calendrier MUST pouvoir
  porter des événements de guilde sans instance ni difficulté de raid. Cette
  extension du modèle de données (entités, synchronisation, autorisations,
  migrations) MUST faire l'objet de sa propre révision de spécification avant
  toute implémentation; elle ne modifie ni les séances de raid ni les
  inscriptions existantes.

Non-objectifs confirmés : pas de glisser-déposer, pas de redimensionnement dans
la grille, aucune écriture vers le calendrier Blizzard.

### Vision affinée au test en jeu — popup partout, RSVP joueur (2026-12-24)

Retour utilisateur du test client du 2026-12-24 (build `53ea1fb`) :

1. **Le paradigme popup est total.** Naviguer vers une autre page (la gestion de
   saison de la route Seasons, les écrans-listes) est rejeté : « ça doit ouvrir
   un autre popup de configuration et de gestion comme dans Outlook calendar
   pour les meeting et event ». Toute la gestion — séances de raid, événements
   de guilde, fenêtres d'inscription, configuration de la saison elle-même —
   MUST se faire dans des popups au-dessus de la surface calendrier. Cette
   direction répond de fait à la question D1 dans son esprit : il n'y a qu'une
   seule surface de travail quotidienne, le calendrier-hub; la page Seasons
   séparée est vouée à être absorbée. La création de saison dans l'assistant
   (étape Configure) MUST elle aussi ressembler à la surface de travail
   quotidienne plutôt qu'à un formulaire déconnecté.
2. **RSVP joueur (nouvelle entité métier à spécifier).** Pour les joueurs, le
   même calendrier avec gestion en popup, mais pour **répondre aux convocations**
   : confirmer sa présence au raid, déclarer une absence avec raison, ou se
   déclarer incertain (tentative) avec raison. Les réponses sont par séance (ou
   série), visibles des officiers; leurs règles de synchronisation, de
   permissions, de migration et leur rapport éventuel avec les règles
   d'attribution MUST être spécifiés avant toute implémentation (entité de
   réponse de présence, distincte de l'inscription à la saison).
3. **Abstraction groupe/instance incomprise.** Le retour test : « la création
   des GROUP je comprends, c'est l'instance que je comprends pas ». Rappel du
   modèle actuel : le groupe est l'équipe qui participe (qui), l'instance est
   le raid lui-même (où/quoi). Pour une guilde à une seule équipe, ce niveau
   d'abstraction est perçu comme un obstacle. La simplification du modèle de
   présentation (raid unique avec groupe implicite, groupes multiples en mode
   avancé) est une question métier ouverte — elle ne change pas le modèle de
   données synchronisé, seulement sa présentation.
4. **Rappels de raid (candidat feature future, hors périmètre 029).**
   Notification 15 minutes avant le raid avec options snooze ou fermer —
   souhait utilisateur explicite « nice to have », à traiter dans une feature
   dédiée (notifications/announces), pas dans ce périmètre.

Ces points étendent FR-079/FR-080 et le périmètre de la révision FR-081; ils ne
créent aucun chemin d'écriture ni d'autorité nouveau. Les questions métier
ouvertes sont regroupées en fin de document (D5: présentation groupe/instance;
D6: périmètre et sémantique exacte du RSVP — raisons obligatoires ou non,
visibilité, lien avec l'inscription à la saison et les règles d'attribution;
D7: absorption complète ou coexistence transitoire de la page Seasons).

**Décisions utilisateur du 2026-12-24 (D5/D6/D7 + sémantique RSVP) — actées :**

- **RSVP lié à l'inscription saison.** L'inscription à la saison implique une
  présence par défaut aux séances. Le RSVP ne déclare que les exceptions :
  absence ou incertitude (tentative), chacune avec raison obligatoire. La
  confirmation explicite de présence reste possible et distingue la présence
  confirmée de la présence implicite par défaut. Les réponses n'ont aucun effet
  sur les Dibs ni sur les règles d'attribution dans ce périmètre.
- **Raisons obligatoires** pour absence et incertain.
- **Présentation raid simple + avancé.** Le parcours courant présente un seul
  choix de raid (nom de l'instance) avec groupe implicite; la gestion de
  groupes multiples devient un mode avancé. Le modèle de données synchronisé
  (entités groupe/instance) ne change pas — seule la présentation est
  simplifiée.
- **Absorption complète de la page Seasons.** La page Seasons séparée disparaît
  de la navigation; toute la gestion de saison vit dans les popups de la
  surface calendrier. Cette décision lève D1 dans son principe : il n'existe
  qu'une seule surface de travail quotidienne, le calendrier-hub; l'assistant
  de première installation y conduit et l'embarque visuellement.

**FR-082 (RSVP joueur)** : entité de
réponse de présence par joueur et par séance (ou portée de série), distincte de
l'inscription à la saison; états présent-implicite, présent-confirmé, absent,
incertain; raison obligatoire pour absence/incertain; visibilité officier des
réponses; autorité d'écriture du joueur sur ses propres réponses — première
classe d'écriture non privilégiée du calendrier, dont les règles de validation,
de synchronisation et de migration MUST être spécifiées avec la même rigueur
que les écritures privilégiées. Aucune rétroécriture sur les séances : le RSVP
ne modifie ni la séance ni l'inscription saisonnière.

#### FR-082 — spécification détaillée (révision du 2026-12-24)

**Entité AttendanceResponse.** Une réponse est identifiée par
`(seasonId, occurrenceRef, enrollmentId)` où `occurrenceRef` est soit un
`eventId` de séance ponctuelle, soit la référence logique `(seriesId,
originalDate)` d'une occurrence de série — la même identité logique que le
modèle d'exceptions, de sorte qu'une occurrence déplacée conserve ses réponses.
Contenu : état (`CONFIRMED`, `ABSENT`, `TENTATIVE`), raison texte bornée
(1–200 caractères, obligatoire pour `ABSENT` et `TENTATIVE`, absente pour
`CONFIRMED`), chaîne de révisions avec expected-revision comme les autres
entités du calendrier, horodatages et identité d'auteur. L'absence de réponse
vaut présence implicite — aucune donnée n'est alors stockée. L'annulation
d'une occurrence ne supprime pas les réponses : elles demeurent comme preuve
mais ne sont plus projetées. La suppression d'une inscription saisonnière
conserve également les réponses comme preuve historique sans les réinterpréter.

**Autorité d'écriture non privilégiée.** L'acteur MUST résoudre exactement un
membre du roster rafraîchi (même base de chaîne vérifiée que les écritures
privilégiées), posséder une inscription `APPROVED` à la saison dont le
personnage lie l'acteur, et n'écrire que sa propre réponse — le lien
propriétaire entre l'identité de l'acteur et l'inscription est revérifié à
chaque écriture, y compris les rejeux idempotents. Aucun rôle privilégié n'est
exigé : un simple joueur inscrit écrit sa réponse. Les officiers répondent
pour eux-mêmes par le même chemin, sans prérogative particulière. Non-objectif
de la v1 : la saisie par procuration (un officier enregistrant la réponse
d'un tiers) — extension possible soumise à sa propre décision.

**Synchronisation — dépendance architecturale honnête.** Le RSVP n'a de sens
que partagé : les joueurs répondent sur les séances planifiées par les
officiers et les officiers lisent les réponses. Or le calendrier est
aujourd'hui local-only — les opérations distantes validées ne sont jamais
appliquées (`remoteApplyAvailable = false`, file de diagnostic). FR-082 exige
donc la première fusion distante réelle du calendrier, spécifiée ainsi :

1. **Réponses d'abord.** L'application distante est implémentée d'abord et
   uniquement pour les réponses de présence. Une réponse est une entité à
   rédacteur unique — seul le propriétaire de l'inscription écrit — ce qui
   rend la convergence foncièrement plus simple que pour les séances : à
   réception, le lien émetteur-propriétaire est validé, la révision attendue
   est confrontée au CAS local, et toute branche concurrente incompatible
   (même joueur sur deux clients) demeure un conflit visible, jamais un
   last-write-wins silencieux.
2. **Séances ensuite, décision séparée.** Les joueurs ne peuvent répondre
   qu'aux séances qu'ils voient : la fusion distante des entités séance/série
   (multi-rédacteurs) est une extension architecturale propre, spécifiée et
   décidée séparément de FR-082. En son absence, le périmètre jouable du RSVP
   est restreint aux clients où les séances existent — limite documentée, pas
   un défaut caché.
3. Le transport, l'enveloppe, les bornes de charge et la file de diagnostic
   existants sont réutilisés; aucune nouvelle voie de synchronisation n'est
   créée. Les raisons de rejet restent des codes sûrs.

Contrat d'implémentation de la fusion distante (2026-12-24, mandat
d'orchestration autonome) — la fusion est implémentée pour **toutes** les
entités du calendrier, pas seulement les réponses. Motivation consignée :
séparer réponses et séances n'économisait rien (machinerie partagée) et un
RSVP sans séances synchronisées était injouable; la convergence des séances
repose sur le même CAS que les réponses, la concurrence multi-officiers sur
une même entité étant rare et surfacée, jamais écrasée silencieusement.

- `ApplyRemoteOperation` partage intégralement le chemin de validation et le
  commit des écritures locales (`commitValidatedOperation`) : même validation
  structurelle, même vérification d'acteur rafraîchie au roster (privilège
  pour les entités d'administration, lien propriétaire pour les réponses),
  mêmes gardes CAS. L'acteur enregistré est l'émetteur distant vérifié, jamais
  le joueur local. Aucun relais : les opérations reçues ne sont jamais
  rediffusées.
- Diffusion directe : chaque commit local est diffusé sur le canal guilde
  (`BroadcastSeasonCalendarOperation`), les clients en ligne convergent en
  direct.
- Rattrapage anti-entropie : un digest agrégé (index borné des identifiants
  d'opérations, hachage de contrôle) est annoncé à la cadence heartbeat; le
  récepteur différencie l'index contre son magasin local et ne récupère que
  les opérations manquantes par la machinerie DETAIL_FETCH existante, servie
  par tout pair détenteur.
- Ordre d'arrivée quelconque : les échecs transitoires d'ordre et de
  référence croisée (`REVISION_CONFLICT`, `REFERENCE_NOT_FOUND`,
  `OCCURRENCE_NOT_FOUND`, `ENROLLMENT_NOT_FOUND`, `AUTHORITY_UNAVAILABLE`)
  sont mis en file bornée et rebalayés après chaque application réussie, ce
  qui fait converger les chaînes livrées dans le désordre. Les branches
  réellement divergentes (même entité, même révision attendue, contenu
  distinct) demeurent des conflits visibles dans le diagnostic — jamais
  d'écrasement silencieux.
- Limite résiduelle documentée : la convergence d'une branche divergente
  exige une réécriture humaine par-dessus l'état convergé (pas de rollback
  automatique); une réconciliation anti-entropie complète des branches est
  une extension future possible, non requise pour FR-082.

**Projection officier.** Par occurrence : comptes et listes nominatives par
état (confirmé, absent+raison, incertain+raison) et liste des inscrits
approuvés sans réponse (présents implicites non confirmés). Projection joueur :
sa propre réponse et son état d'inscription. Aucune donnée d'identité
supplémentaire n'est exposée au-delà de ce que la projection publique du
roster saisonnier révèle déjà.

**Migration.** Aucune — entité additive nouvelle; les magasins existants sont
inchangés et l'absence de l'entité chez un client ancien ne corrompt ni ne
bloque la réception (règle de compatibilité de version à arrêter à
l'implémentation du transport).

**FR-083 (présentation simplifiée raid)** : le formulaire de création/édition de
séance MUST pouvoir être parcouru sans exposer la gestion de groupes : choix du
raid par nom, groupe par défaut implicite de la saison, bascule explicite vers
le mode avancé multi-groupes. La migration de présentation ne renomme ni ne
supprime aucune entité existante.

Contrat d'implémentation FR-083 (2026-12-24) :

- L'étape 1 de l'éditeur présente le choix du raid (l'entité instance, libellée
  « Raid » dans toutes les chaînes visibles) avec création inline : saisir un
  nom de raid dans l'éditeur crée l'entité par le chemin d'écriture existant,
  sans quitter le parcours; la création est une opération visible et
  individuellement réconciliée (sémantique d'attente `callService` du
  contrôleur), jamais une écriture cachée ni composite. Le raid créé est
  sélectionné automatiquement lorsque son nom est unique.
- Le choix du groupe est masqué lorsque la saison n'a qu'un seul groupe — il
  est alors présélectionné. Sans aucun groupe, la création inline de l'équipe
  est proposée dans l'éditeur (libellée « équipe de raid »); avec plusieurs
  groupes, le choix reste visible car il ne peut pas être inféré. La gestion
  multi-groupes demeure accessible par l'écran de préparation, qui fait office
  de mode avancé dans ce périmètre.
- La création de séances et de séries est une opération d'amorçage initial au
  même titre que la création de groupes/instances : elle est permise lorsque le
  magasin calendrier de la saison est encore absent (statut « missing »), car
  il n'existe alors aucune donnée avec laquelle entrer en conflit. Les portes
  d'édition et d'annulation, qui exigent une preuve de révision, sont
  inchangées.

**FR-084 (absorption Seasons dans le calendrier-hub)** : la gestion de saison
(configuration, cycle de vie, roster, inscription, règles) MUST être présentée
en popups au-dessus du calendrier; la route Seasons est retirée de la
navigation officier. La migration est progressive à l'intérieur du périmètre —
chaque panneau déplacé conserve ses parcours d'écriture et contrôles existants
sans créer de chemin d'autorité nouveau. L'assistant de première installation
MUST présenter la création de saison dans la même surface visuelle que le
travail quotidien.

#### Revision 2026-12-25 — unified Outlook-style event window with internal tabs (FR-087)

In-game validation of FR-085/FR-086 confirmed the popup interaction model but
rejected the wizard structure: the 3-step wizard transported into a window is
not the Outlook experience. Officer decisions recorded from direct feedback:

1. **One window, everything inside** — the event window carries every
   configuration option of the event itself: kind (raid/guild), title and
   description for guild events, group/instance/difficulty for raids, date,
   time, time basis, duration, and weekly recurrence. No steps, no navigation
   away, no dependence on other season screens.
2. **Internal tabs, never leaving the window** — the window organizes its
   content in tabs (target shape: General / Schedule / Recurrence / Advanced);
   switching tabs never validates, never loses input, never navigates.
3. **Inline creation of missing raid references** — each group/instance
   dropdown carries its inline creation field and button inside the window;
   creating a missing group or raid never leaves the window.
4. **Validation at save, focused feedback** — the step-by-step gating
   disappears. Saving validates everything; the first invalid field is
   surfaced with its tab activated and a clear message. Nothing is written
   until every validation passes, exactly as today.
5. **Unified recurrence** — one form covers punctual events and weekly
   series; the recurrence tab chooses "none" (punctual) or "weekly" (series
   with weekday and optional end date). The wire shape follows the choice,
   preserving every existing service contract — punctual EVENT and weekly
   SERIES remain the same entities with the same validations.
6. **Preserved contracts** — protected write routes, CAS revisions, edit
   confirmation for edits, recurring scope selection (occurrence/future/
   series) for edits of recurring events, guild/raid kind immutability on
   edits, and the kind-aware output shapes all remain byte-for-byte. Only the
   presentation structure of the editor changes.
7. **Dismissal and draft recovery** — unchanged from FR-086: dismissing the
   window never loses the draft; asking to create while a draft lives
   resurfaces the draft's window.

Implementation notes: the existing editor module keeps its state machine
(draft, modes, confirmEdit) but the step dimension disappears from the user
model; validation helpers are reused wholesale by the at-save validator.
The popup hosting, visibility contract, and generation-free liveness from
FR-085/FR-086 remain authoritative. Test migration: controller and routes
specs drive the same scenarios through tabs instead of steps.

## Revision 2026-12-25 — the wizard is a real modal window (FR-086)

Officer feedback: the embedded wizard replaced the calendar page and felt like
being sent back to a menu. The creation/edit wizard now renders in a real
top-level, resizable window — Outlook-style — with every configuration option
scrollable inside it:

- The window is created lazily when a draft opens and reused for the draft's
  lifetime; leaving the editor by any path (save, discard, navigation) closes
  it and releases its widgets so no stale control can act on the draft.
- Successful saves keep the existing contract: the wizard closes itself and
  the calendar behind reflects the written occurrence.
- The wizard content is identical — kind choice, schedule, review, recurring
  scopes, edit confirmation — only its container changes; every write still
  travels the same protected route with the same validations.
- The window close control is recoverable: dismissing the window never loses
  the draft — the existing « return to draft » recovery path reopens it.

## Revision 2026-12-25 — direct calendar creation interactions (FR-085)

In-game feedback showed the embedded creation entry was not discoverable and
the kind dropdown inside the wizard was easy to miss. The calendar now follows
the direct-manipulation model officers expect from Outlook-style calendars:

- **Empty-day click (month view, officer surface)**: clicking a day cell that
  carries no occurrence opens a small creation popup offering the two kinds up
  front — raid session or guild event — instead of requiring the side panel.
  Choosing a kind opens the creation wizard with the date prefilled and the
  kind preselected; the in-wizard type dropdown remains available as a
  redundant switch. Days that already carry occurrences keep the existing
  selection behavior; creation on those days stays available through the day
  panel action.
- **Empty-slot click (week view, officer surface)**: the existing slot click
  now routes through the same creation popup with date and time prefilled,
  replacing the implicit raid-kind draft.
- **Occurrence click**: unchanged — the session popup already exposes edit,
  cancellation, and RSVP actions; this revision documents that contract as
  the canonical modification path.
- The player surface stays read-only: no creation popup ever appears there,
  and the creation popup never grants authority — every save still travels the
  protected route with its own validation.
- The creation popup is a pure presentation entry point: it carries no data
  and performs no writes itself.

## FR-081 — spécification détaillée des événements de guilde (révision du 2026-12-24)

Périmètre : des événements de guilde sans instance ni difficulté de raid —
soirées métiers, événements PvP, activités sociales — portés par le même
calendrier de saison, avec la même machinerie de synchronisation, de révisions
et de réponses de présence. Cette révision ne modifie ni les séances de raid
ni les inscriptions existantes.

**Modèle de données — une seule entité, validation discriminée.** Les entités
EVENT et SERIES existantes portent un champ `kind` additif, valant `RAID` par
défaut ou `GUILD`. Le choix d'une entité unique discriminée plutôt que d'une
entité parallèle est arrêté ainsi : toute la machinerie synchronisée
(révisions, CAS, fusion distante, digest anti-entropie, file de diagnostic,
projection d'occurrences) s'applique sans duplication, et la validation
structurelle devient **conditionnelle** — jamais affaiblie :

- `kind` absent ou `RAID` : le contrat raid actuel, inchangé — `groupId`,
  `instanceId` et `difficulty` obligatoires, pas de titre ni de description
  d'événement.
- `kind` = `GUILD` : `title` obligatoire et borné (1–120 caractères),
  `description` optionnelle bornée (0–2000 caractères); `groupId`,
  `instanceId` et `difficulty` sont **interdits** — un événement de guilde ne
  porte ni équipe ni raid ni difficulté, ce qui garde le modèle étroit et la
  présentation non ambiguë. Les champs de planification (date/heure/durée,
  récurrence hebdomadaire pour les séries) sont identiques aux séances.

Toute combinaison invalide (titre sur une séance raid, instance sur un
événement de guilde, `kind` inconnu) est rejetée en validation structurelle,
locale comme distante — aucune entité hybride n'existe.

Contrat d'implémentation complétant la révision (2026-12-24) :

- **Le `kind` est immutable à l'édition.** Une séance raid ne devient pas un
  événement de guilde ni inversement : les exceptions de séries portent un
  miroir du `kind` (afin que la validation structurelle, sans contexte, puisse
  discriminer le contrat horaire), et la reclassification invaliderait ces
  preuves. Reclasser signifie annuler et recréer, ce qui préserve l'audit.
  Le miroir d'occurrence est revérifié contre la série à chaque commit; les
  occurrences annulées ne portent aucune forme horaire et donc aucun miroir.
- **La résolution des références raid est conditionnelle, jamais affaiblie** :
  groupe/instance ne sont résolus qu'aux entités RAID, puisqu'ils sont
  structurellement interdits — et donc inexistants — sur les entités GUILD.
- **La projection transporte `kind`, `title` et `description`** dans les
  lignes; les occurrences déplacées fusionnent les champs de présentation de
  leur série, le titre ne vivant que sur la série.

**Autorité.** La création, l'édition et l'annulation d'événements de guilde
empruntent le chemin privilégié existant des séances de raid — officiers
vérifiés au roster rafraîchi, sans aucune prérogative nouvelle ni nouvelle
classe d'écriture. Les occurrences de séries d'événements suivent le modèle
d'exceptions existant (édition d'occurrence, de série, du futur, annulation).

**Réponses de présence — même entité, sémantique de présentation distincte.**
Les réponses (FR-082) référencent les occurrences par `eventId` ou
`(seriesId, originalDate)` indifféremment du `kind` : aucune extension de
l'entité réponse n'est nécessaire. La sémantique diffère en revanche dans la
projection :

- Pour les occurrences RAID, l'inscription approuvée vaut présence implicite
  (décision D6 actée) et les non-répondants sont comptés comme tels.
- Pour les occurrences GUILD, **aucune présence implicite n'existe** : une
  activité sociale est opt-in par nature. L'absence de réponse ne signifie ni
  présence ni absence; la projection officier ne compte pas de « sans
  réponse » pour les événements de guilde — seuls les états déclarés sont
  agrégés. La raison bornée reste obligatoire pour ABSENT et TENTATIVE, par
  cohérence du contrat d'entité.
- Restriction v1 actée : le lien propriétaire des réponses demeure l'inscription
  APPROVED à la saison — un membre de guilde non inscrit à la saison ne peut
  pas répondre, même à un événement social. Ouverture documentée : si le besoin
  de réponses de non-inscrits est réel (membres purement sociaux), il s'agit
  d'une extension du lien propriétaire soumise à sa propre décision, pas d'un
  contour à implémenter dans FR-081.

**Migration et compatibilité.** Aucune migration de données : les entités
existantes sans `kind` sont lues comme RAID, ce qui est exactement leur
sémantique actuelle. Compatibilité de version honnêtement documentée : un
client ancien (avant FR-081) qui reçoit un événement de guilde le rejette en
validation structurelle (champs raid obligatoires absents) et le parque en
file de diagnostic bornée — sans corruption ni blocage, mais sans projection
non plus. Les événements de guilde ne sont donc pleinement utilisables qu'une
fois la guilde mise à jour; cette limite est assumée car la fonctionnalité est
additive et non rétrogradable.

**Assignations et surfaces adjacentes.** Les événements de guilde n'ont ni
assignation de groupe ni équipe : ils n'apparaissent pas dans la surface
d'assignations. Leur présentation calendaire est distincte (aucun libellé de
difficulté, titre de l'événement en lieu et place du couple équipe/raid); le
popup partagé affiche titre, description et la section RSVP, et la création
dans l'éditeur propose le choix du type — séance de raid ou événement de
guilde — comme première discriminations du parcours, à la manière des types
de rendez-vous Outlook.

Non-objectifs confirmés : pas de participation chiffrée obligatoire, pas
d'invitation ciblée par membre (les événements sont visibles de toute la
guilde dans le périmètre saison), pas de lien avec les règles d'attribution
DIBS — un événement de guilde ne modifie ni balance ni éligibilité.

## User Scenarios & Testing *(mandatory)*

### User Story 9 — Calendrier de saison et responsables (Priority: P1)

Comme GM, responsable ou joueur, je veux voir les raids sur un calendrier mensuel
et gérer uniquement les séances qui relèvent de mon autorité.

**Independent Test**: Dans une saison synthétique, créer deux groupes et une
instance commune, planifier au même moment une séance ponctuelle et une série,
puis modifier une occurrence sans changer les autres ni les données Dibs.

1. **Given** deux groupes autorisés au même horaire, **When** leurs séances sont
   enregistrées, **Then** les deux apparaissent séparément le jour concerné.
2. **Given** une série hebdomadaire, **When** une occurrence est déplacée,
   **Then** sa date d'origine reste identifiable et les autres restent inchangées.
3. **Given** un responsable désigné par le GM, **When** il modifie son groupe,
   **Then** l'action est auditée; une écriture hors portée ou après révocation
   est refusée localement et à la réception.
4. **Given** des modifications concurrentes ou une version incompatible,
   **When** la synchronisation ne peut pas les concilier, **Then** les données
   existantes sont conservées et le conflit est visible.
5. **Given** une ancienne saison avec un horaire historique, **When** un client
   mis à jour l'ouvre, **Then** l'horaire demeure lisible sans inventer d'équipe.

### Approved guild-neutral configuration revision — 2026-11-15

- **FR-051**: Guild-specific raid days, category names and descriptions MUST come
  from that season's configuration. Thursday, Officer/Core relationships and
  example guild descriptions MUST NOT be presented as universal guild policy.
  A requested progression path remains distinct from the audited approved status;
  this presentation correction does not change promotion or authority contracts.
- **FR-052**: Raid schedules MUST be entered through named day, time and optional
  expected-difficulty controls for both new seasons and draft edits, without
  requiring users to type numeric weekday codes or protocol syntax. A season may
  select any combination of Normal, Heroic and Mythic through the unified signup
  category selector specified by FR-056. Previously published custom catalogs
  remain supported without migration.
  Each scheduled night may independently specify Normal, Heroic or Mythic, or leave
  the difficulty unspecified. Existing schedules without difficulty data MUST remain
  valid. Preserve per-entry duration/time zone and service validation. The seven-entry
  bound remains applicable to the legacy schedule; FR-059–FR-068 define the separate
  calendar model. Adding/editing UI rows must not publish or activate a season.

### Approved season presentation redesign — 2026-11-16

- **FR-053**: Guided preparation, direct season creation and draft editing MUST
  use the same field order: essential identity, required dates and unified signup
  categories/raid difficulties; optional end dates and raid nights; rules and
  supplementary parameters. Direct creation and draft editing MUST present these
  fields in four ordered stages, ending with a review summary. Previous/next
  navigation MUST preserve entered values. Validation MUST return to the stage
  containing the affected field. The final save MUST remain explicit and MUST
  only create or update a draft. Guided Setup retains its existing outer stages
  and MUST NOT nest a second stepper inside Configure.
- **FR-054**: Season management MUST prioritize the selected season and its
  relevant actions. New-season creation, revision history and technical catalog
  editing remain explicitly accessible without occupying the initial view in full.
  Saving configuration, publishing, opening registration and activating MUST remain
  separate operations with unchanged authority and confirmation requirements.
- **FR-055**: This redesign removes visual redundancy, not functionality or data.
  Preserve identifiers, defaults, optional metadata, revision checks and service
  contracts. It introduces neither Markdown support nor timezone/DST conversion;
  actual narrow/wide Retail layout remains a separate validation gate.

### User Story 1 — Un joueur s’inscrit à la saison (Priority: P1)

Comme joueur, je veux inscrire mes personnages et mes choix de raid pour la saison afin que les GM et officiers puissent préparer les équipes à partir d’une liste commune.

**Why this priority**: L’inscription individuelle remplace le processus manuel fondé sur le classeur et constitue la donnée de base du roster.

**Independent Test**: Un joueur crée puis modifie sa propre inscription à une saison ouverte; ses changements sont visibles dans sa fiche et la liste du roster sans modifier les inscriptions des autres.

**Acceptance Scenarios**:

1. **Given** une saison où les inscriptions sont ouvertes, **When** un joueur inscrit un personnage et choisit sa voie demandée, sa spécialisation principale, son deuxième choix et son ou ses rôles, **Then** l’inscription est enregistrée une seule fois pour ce personnage et cette saison avec un statut initial Raider/candidat.
2. **Given** qu’un joueur a une inscription, **When** il la modifie, **Then** ses choix les plus récents sont affichés et l’historique conserve l’auteur et la date de la modification.
3. **Given** que les inscriptions sont fermées ou que le module est désactivé, **When** un joueur tente de créer ou modifier une inscription, **Then** l’action est refusée avec une explication et aucune donnée n’est modifiée.
4. **Given** un personnage non membre de la guilde, **When** son joueur l’inscrit, **Then** il peut être ajouté sans supposer une appartenance à la guilde ni associer des personnages par ressemblance de nom, classe ou compte Battle.net.
5. **Given** une saison offrant plusieurs voies et statuts de participation, **When** le joueur s’inscrit, **Then** il choisit sa voie souhaitée et commence comme Raider/candidat; il voit les explications publiées et AotC est présenté comme Raider.

### User Story 2 — Les joueurs consultent le roster et sa composition (Priority: P1)

Comme membre, je veux consulter les inscriptions et la composition prévue en lecture seule afin de savoir qui participe et quels rôles ou classes sont représentés.

**Why this priority**: La liste commune remplace le partage de feuilles et donne aux joueurs une vue cohérente de la préparation de saison.

**Independent Test**: Un membre qui n’a pas de droits administratifs peut ouvrir la liste, filtrer ou parcourir les inscriptions et consulter les totaux sans modifier une inscription ou voir des notes réservées aux GM/officiers.

**Acceptance Scenarios**:

1. **Given** une saison avec des inscriptions, **When** un joueur consulte le roster, **Then** il voit les champs de participation destinés aux membres et ne peut pas modifier les inscriptions d’autrui.
2. **Given** des inscriptions dont les personnages principaux ont plusieurs rôles, classes, types d’armure et catégories, **When** les statistiques sont affichées, **Then** chaque total correspond aux inscriptions admissibles et la somme par catégorie peut être vérifiée contre la liste filtrée.
3. **Given** un joueur ayant plusieurs personnages liés, **When** les statistiques de composition sont calculées, **Then** un seul personnage principal par joueur contribue au total de composition et un alt n’est pas compté comme un joueur supplémentaire.
4. **Given** une inscription annulée, retirée ou exclue selon les règles de saison, **When** la liste ou les statistiques sont actualisées, **Then** l’état courant est reflété sans effacer son historique administratif.

### User Story 3 — GM et officiers préparent une saison (Priority: P1)

Comme GM ou officier autorisé, je veux créer une saison, définir ses paramètres et gérer les inscriptions afin de préparer le roster sans éditer un classeur externe.

**Why this priority**: Le processus exige une autorité claire sur les périodes, les choix disponibles et les corrections du roster.

**Independent Test**: Un GM/officier prépare un brouillon sans toucher au ledger actif, configure dates, règles, statuts et allocations, puis vérifie qu’il peut publier l’inscription et examiner les demandes avec une trace d’audit.

**Acceptance Scenarios**:

1. **Given** un GM ou officier vérifié, **When** il crée une saison, **Then** il obtient un brouillon complet avec dates, horaires, règlement, statuts de participation, règles de promotion et allocations Dibs sans changer la saison active.
2. **Given** une saison configurée, **When** l’autorité change son état d’inscription, **Then** les joueurs voient si l’inscription est ouverte ou fermée et les nouvelles écritures respectent cet état.
3. **Given** un GM ou officier vérifié, **When** il ajoute, corrige, retire ou annule une inscription, **Then** l’action enregistre qui l’a faite, quand et pourquoi lorsque la donnée d’un joueur est modifiée administrativement.
4. **Given** une personne qui n’est pas GM ou officier de la guilde courante, ou un roster de guilde périmé ou indisponible, **When** elle tente une action d’administration, **Then** l’action est refusée; être chef de raid, assistant, maître du butin ou membre du conseil RCLootCouncil ne suffit pas.
5. **Given** une saison terminée et une nouvelle saison créée, **When** le nouveau roster est préparé, **Then** les inscriptions et paramètres historiques de la saison terminée restent consultables et inchangés.
6. **Given** la date de fin des inscriptions, **When** elle est atteinte, **Then** les inscriptions joueur se ferment sans archiver la saison ni masquer son roster.
7. **Given** une saison avec une date de fin, **When** sept jours se sont écoulés après cette date, **Then** la saison devient archivée en lecture seule; sans date de fin, seul un GM/officier peut la terminer et le même délai de sept jours commence à cet instant.
8. **Given** un catalogue de statuts déjà publié, **When** un GM/officier ajoute ou modifie un statut, **Then** une nouvelle version traçable est créée sans altérer le libellé ni l’explication associés aux inscriptions historiques.
9. **Given** une nouvelle saison de raid, **When** les inscriptions commencent, **Then** chaque joueur choisit de nouveau son statut saisonnier et aucun ancien statut n’est reconduit comme décision confirmée sans nouvelle inscription.
10. **Given** un brouillon incomplet, **When** un officier le consulte ou l’édite, **Then** la saison Dibs actuelle et ses soldes restent inchangés.
11. **Given** les valeurs de la saison précédente, **When** un officier choisit de les réutiliser comme point de départ, **Then** seuls les réglages sont copiés; inscriptions, approbations, allocations courantes et transactions ne le sont pas.

### User Story 4 — Un joueur déclare ses personnages et demande un changement de Main (Priority: P2)

Comme joueur, je veux déclarer mes personnages et demander un changement de Main; comme GM ou officier, je veux examiner ces demandes afin que le statut Main/Alt soit explicite et traçable.

**Why this priority**: Les inscriptions peuvent inclure des personnages hors guilde et la politique Dibs doit suivre les relations déclarées sans inventer d’identités.

**Independent Test**: Déclarer un Main et ses alts, faire approuver une demande de changement, vérifier le statut de probation pendant 14 jours, puis soumettre un autre changement après la fin de la période.

**Acceptance Scenarios**:

1. **Given** un joueur inscrit, **When** il déclare ses personnages et en propose un comme Main, **Then** ces relations restent déclaratives et sont reliées aux identités canoniques existantes sans inférence fondée sur le nom ou le compte.
2. **Given** une demande de changement de Main, **When** un GM ou officier l’approuve, **Then** le nouveau Main est soumis à la pénalité Dibs de 14 jours demandée, la date d’échéance et l’approbateur sont visibles, et le changement est audité.
3. **Given** que la période de 14 jours est écoulée, **When** le joueur soumet une nouvelle demande, **Then** la nouvelle demande peut être examinée et, si elle est approuvée, démarre une nouvelle période de 14 jours.
4. **Given** un groupe Main/Alt existant dans `CharacterEligibility`, **When** le roster saisonnier est activé, **Then** il réutilise ces relations et conserve les données existantes; il ne crée pas une seconde source de vérité Main/Alt.
5. **Given** une période de probation Main/Alt, **When** l’éligibilité est utilisée dans RCLootCouncil, **Then** seule la réponse ou priorité Dibs applicable au personnage candidat est touchée; les autres réponses et boutons RCLootCouncil restent inchangés.
6. **Given** qu’un joueur change de Main après approbation, **When** son nouveau Main devient actif, **Then** son solde courant reste celui de la même personne, sans création ni consommation de Dibs, et l’historique conserve le personnage concerné pour chaque transaction passée.
7. **Given** que le Main et des alts liés ont des soldes Dibs distincts avant leur regroupement, **When** le GM ou l’officier rapproche les soldes, **Then** un solde de personne est établi et toute correction nécessaire est auditée sans réécrire les transactions existantes.

### User Story 5 — Le GM active le module sans perdre son historique (Priority: P2)

Comme GM, je veux activer ou désactiver le module depuis System > Modules afin de contrôler si les inscriptions saisonnières sont utilisées.

**Why this priority**: Le module doit respecter le contrôle des fonctionnalités existant sans rendre la désactivation destructive ni contournable.

**Independent Test**: Désactiver le module, vérifier que ses pages et toutes ses voies d’écriture refusent les actions tout en conservant les saisons; le réactiver et vérifier que les données réapparaissent.

**Acceptance Scenarios**:

1. **Given** un GM autorisé, **When** il désactive le module, **Then** les écritures de roster sont bloquées, les pages indiquent que le module est désactivé et les données historiques sont conservées.
2. **Given** que le module est désactivé, **When** une action est tentée par une autre page, commande, intégration ou message reçu, **Then** aucune voie secondaire ne peut créer ou modifier des données de roster.
3. **Given** que le module est réactivé, **When** une saison encore consultable est ouverte, **Then** ses données et son historique sont disponibles sans réinitialisation.

### User Story 6 — Les joueurs choisissent une voie et consultent les règles de saison (Priority: P1)

Comme joueur, je veux lire les règles publiées et indiquer le parcours de progression configuré par ma guilde; comme officier, je veux pouvoir ajuster ces règles pour chaque saison.

**Independent Test**: Publier une révision de règlement et des options d’inscription dans un brouillon, ouvrir les inscriptions, puis vérifier l’affichage côté joueur, la capture de la révision consultée et l’absence de promotion Core automatique.

**Acceptance Scenarios**:

1. **Given** les inscriptions ouvertes, **When** un joueur s’inscrit, **Then** il peut choisir la voie de progression ou une autre voie configurée selon les noms publiés par sa guilde, et comprend que ce choix ne lui accorde pas encore le statut correspondant.
2. **Given** un joueur inscrit sur la voie Core, **When** il consulte le roster, **Then** son état est présenté comme Raider/candidat Core jusqu’à une promotion explicite d’un GM/officier.
3. **Given** un GM/officier modifie le règlement ou la règle de promotion, **When** il publie la modification, **Then** une nouvelle version saisonnière est créée et les saisons précédentes gardent leur texte et leur règle historiques.
4. **Given** un critère de promotion sans méthode de mesure automatisée, **When** un officier évalue un candidat, **Then** il peut enregistrer sa décision et son motif sans que l’addon prétende avoir mesuré présence, ponctualité ou performance.

### User Story 7 — Les officiers prévisualisent et activent une saison complète (Priority: P1)

Comme GM/officier autorisé, je veux examiner les inscriptions approuvées, les identités Main/Alt, les allocations et les écarts avant d’activer la saison afin de démarrer un seul ledger Dibs cohérent.

**Independent Test**: Préparer une saison avec Main/Alt, participants hors guilde, rangs et soldes historiques distincts; vérifier les blocages et l’aperçu, puis activer et vérifier l’identifiant commun, les allocations et la conservation du ledger précédent.

**Acceptance Scenarios**:

1. **Given** des inscriptions ouvertes ou non révisées, **When** un officier demande l’activation, **Then** l’interface affiche les éléments à résoudre et ne change pas le ledger actif.
2. **Given** un roster prêt, **When** l’officier prévisualise les allocations, **Then** seuls les participants approuvés sont inclus, chaque personne est comptée une seule fois et les alts ne reçoivent pas une seconde allocation.
3. **Given** un personnage participant hors guilde sans rang WoW, **When** l’aperçu est calculé, **Then** l’allocation applicable est explicite et configurée; aucune valeur de rang n’est inventée.
4. **Given** des soldes Main/Alt historiques non rapprochés, **When** l’activation ferait fusionner ces soldes, **Then** l’activation est bloquée jusqu’à l’examen approuvé du GM/officier qui conserve le solde du Main, sans addition automatique.
5. **Given** l’activation validée, **When** elle est confirmée, **Then** le même `seasonId` identifie saison, roster, allocations et ledger actif; le ledger précédent reste archivé et lisible.
6. **Given** une erreur pendant l’activation ou un rejeu de la même opération, **When** le client retente, **Then** aucune demi-activation ni double allocation n’est produite.

### User Story 8 — Les officiers réconcilient les allocations d’une saison (Priority: P1)

Comme GM/officier autorisé, je veux comparer l’allocation attendue au ledger de la saison sélectionnée et appliquer seulement les corrections approuvées afin que la réconciliation ne balaie pas tous les membres historiques de la guilde.

**Independent Test**: Réconcilier une saison avec un petit roster actif au milieu de nombreux personnages inactifs, vérifier les lignes en retard/en trop, puis appliquer une correction auditée avec contrôle de version.

**Acceptance Scenarios**:

1. **Given** une saison active, **When** l’officier demande l’aperçu, **Then** la réconciliation utilise les participants approuvés et le rang/allocation applicables à cette saison, pas le roster complet de guilde par défaut.
2. **Given** une allocation ou un rang modifié, **When** l’aperçu est recalculé, **Then** les valeurs attendues et réelles, la raison de l’écart et la révision utilisée sont visibles avant toute écriture.
3. **Given** un aperçu inchangé et approuvé, **When** l’officier applique une correction avec motif, **Then** un événement append-only est ajouté au ledger de la même saison et un rejeu ne duplique pas l’ajustement.
4. **Given** une saison historique, **When** un officier la consulte, **Then** sa réconciliation ne modifie ni ne remplace le ledger de la saison active.

### Edge Cases

- Le même personnage tente de s’inscrire deux fois à une saison, ou deux inscriptions concurrentes arrivent pour la même identité.
- Un joueur est membre de guilde sur un personnage et inscrit un autre personnage hors guilde.
- Le personnage change de nom ou de royaume, ou une identité devient ambiguë; aucune fusion automatique ne doit modifier les relations existantes.
- L’autorité de guilde change, le roster de guilde n’est pas chargé, ou la guilde courante change pendant une opération.
- Une inscription est modifiée après fermeture, annulée après son approbation ou restaurée par un administrateur.
- Des horaires, catégories ou rôles sont retirés d’une saison après que des joueurs les ont choisis.
- Un statut saisonnier est renommé, retiré ou voit son explication modifiée après avoir été choisi; l’inscription historique doit rester interprétable avec la version qui était publiée au moment du choix.
- Un joueur possède un Main, plusieurs alts, une demande de Main en attente, une demande rejetée ou une probation active.
- Une demande de changement est présentée après l’expiration de la probation précédente.
- Une saison est archivée, le module est désactivé, ou le joueur change de guilde; l’historique ne doit pas être effacé ni exposé à une autre guilde.
- Une activation échoue entre la publication du roster, des allocations et du ledger; aucun composant ne doit annoncer la saison active avant que le manifeste de révision ne soit cohérent.
- Deux officiers modifient le brouillon ou approuvent la même inscription depuis des révisions différentes; l’opération obsolète doit échouer sans écraser la révision plus récente.
- Des membres hors guilde n’ont pas de rang WoW exploitable; l’allocation doit suivre la règle explicitement publiée de la saison.
- Le joueur demande la voie Core, mais n’a pas encore satisfait ou fait vérifier les critères; l’intention ne doit pas être affichée comme promotion acquise.
- La distribution des données n’est pas disponible, échoue ou retourne des versions incompatibles; l’interface doit indiquer l’état et ne pas afficher un roster partiel comme complet.
- Le classeur contient des formules erronées (`#REF!`) ou des plages bornées; ces défauts ne deviennent pas des règles du produit.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: Le produit MUST offrir un cycle de saison complet, du brouillon à l’archive. Roster, règles, allocations et ledger restent des responsabilités de domaine distinctes, mais MUST partager un seul `seasonId` fonctionnel sans liaison manuelle. Le module reste contrôlable dans System > Modules.
- **FR-002**: Le produit MUST conserver les saisons et inscriptions quand le module est désactivé et MUST refuser toutes les actions d’écriture de ce module jusqu’à sa réactivation.
- **FR-003**: Un GM/officier autorisé MUST pouvoir préparer un brouillon de saison comprenant périodes, horaires, règles, statuts de participation, critères de promotion Core configurables et allocations Dibs par rang. La création du brouillon MUST NOT changer le ledger actif.
- **FR-030**: À la création, l’interface GM/officier MUST demander le début de saison et le début des inscriptions. La fin des inscriptions et la fin prévue de la saison MAY être omises; la fin des inscriptions bloque les nouvelles écritures sans archiver la saison.
- **FR-031**: Une saison MUST rester consultable jusqu’à sept jours après sa fin. Une fin prévue atteint ce délai automatiquement; si aucune date de fin n’était définie, un GM/officier MUST pouvoir terminer explicitement la saison. Après sept jours, le roster saisonnier devient en lecture seule sans supprimer son historique.
- **FR-004**: Le produit MUST permettre à un joueur de créer et modifier sa propre inscription à une saison ouverte et MUST empêcher la modification d’une inscription par un autre joueur non autorisé.
- **FR-005**: L’inscription MUST représenter au minimum le joueur, ses personnages/Main proposé pour cette saison, sa voie demandée (dont l’intention Core Raider), son statut saisonnier accordé, la spécialisation principale, un deuxième choix facultatif et le ou les rôles choisis. La voie demandée MUST NOT être traitée comme un statut accordé. Quand la classe du personnage est connue, l’interface MUST proposer les spécialisations WoW de cette classe compatibles avec les rôles choisis, avec les noms localisés fournis par WoW. Si WoW ne peut pas identifier la classe, le joueur MUST pouvoir la choisir pour afficher les spécialisations compatibles. Pour un Prêtre, Healer propose Holy et Discipline, Damage propose Shadow, les deux rôles proposent ces trois spécialisations et Tank n’est pas proposé. Pour un Chaman, Healer propose Restoration, Damage propose Elemental et Enhancement, les deux rôles proposent ces trois spécialisations et Tank n’est pas proposé. Si un changement de rôles rend le choix principal ou secondaire incompatible, le formulaire MUST effacer les choix concernés, afficher un avis localisé et exiger une spécialisation principale compatible avant l’enregistrement. Dans l’interface Officer, la liste des inscriptions MUST afficher les noms localisés de classe et de spécialisation disponibles; le formulaire de correction MUST permettre de choisir la classe et les spécialisations par leurs noms, tout en conservant les identifiants WoW dans les données. La voie demandée MUST être affichée sous son libellé localisé dans l’interface Officer; pour une inscription Mythic avec la voie `CORE_PROGRESSION`, ce libellé MUST indiquer « Core Raider (demande) ». Cette demande MUST rester distincte du statut accordé et du rang de guilde.
  La voie `CORE_PROGRESSION` MUST NOT être proposée comme nouveau choix pour une inscription ou une correction Heroic. Si un formulaire non enregistré passe à Heroic avec cette voie sélectionnée, il MUST sélectionner la voie standard et afficher un avis localisé; aucune modification n’est persistée avant l’action normale d’enregistrement. Une demande Heroic `CORE_PROGRESSION` déjà persistée MUST rester lisible, être libellée comme demande existante et ne pas être réécrite automatiquement.
- **FR-032**: La catégorie de roster MUST représenter un statut saisonnier de participation au raid, distinct du rang natif de guilde, du rôle de combat et de la relation Main/Alt.
- **FR-033**: Le produit MUST distinguer les rangs natifs/autorités de guilde (**Guild Master**, raid leader; **Officer**, responsable des politiques et de l’ordre, sans implication Core), les statuts saisonniers accordés (**Raider**, **Core Raider**, **Member**, **Initiate**, **Alt / Officer Alt**) et la voie demandée par le joueur. Les descriptions fournies par la guilde MUST être présentées comme définitions initiales modifiables par saison; un Officer n’est pas automatiquement Core Raider et un alt reste un personnage d’une personne, pas un participant distinct. La définition Core Raider décrit un joueur qui performe, est présent et ponctuel, suit les directives et mécaniques, atteint les attentes de dégâts/soins et aide les autres; ses critères doivent être configurés par saison et son attribution reste une décision GM/officier dans la première version.
- **FR-034**: Dans la migration conceptuelle du classeur de référence, le choix **AotC** MUST être présenté comme le statut saisonnier **Raider** et MUST NOT devenir un statut concurrent distinct, sauf si un GM/officier crée explicitement une autre option pour une saison ultérieure.
- **FR-035**: Un GM ou officier autorisé MUST pouvoir ajouter, renommer, décrire, ordonner, désactiver et remplacer les statuts proposés pour une saison. Une modification publiée MUST créer une nouvelle version avec auteur, date d’effet et motif facultatif; elle MUST NOT réécrire les versions antérieures.
- **FR-036**: Chaque inscription MUST conserver l’identité stable du statut choisi et la version publiée de son nom et de son explication afin qu’une inscription historique reste compréhensible après une modification du catalogue.
- **FR-037**: Les voies et statuts saisonniers MUST être confirmés de nouveau pour chaque nouvelle saison. Le produit MAY proposer la valeur précédente comme aide visuelle, mais MUST NOT la considérer comme confirmée sans action du joueur ou décision administrative auditée, et MUST NOT modifier automatiquement les rangs de guilde WoW.
- **FR-006**: Le produit MUST accepter un personnage qui n’est pas membre de guilde. L’appartenance au roster de guilde MAY faciliter sa recherche, mais MUST NOT être requise pour une inscription.
- **FR-007**: Le produit MUST NOT inférer une relation Main/Alt depuis une ressemblance de nom, de classe ou une identité Battle.net non accessible à l’addon.
- **FR-008**: Le joueur MUST pouvoir consulter la liste des inscrits en lecture seule, avec les seules informations de roster nécessaires à la préparation de la saison.
- **FR-009**: Le produit MUST fournir aux GM et officiers autorisés une interface de gestion distincte de la vue joueur pour examiner, corriger, retirer ou annuler les inscriptions et voir les détails administratifs pertinents.
- **FR-010**: Les écritures de gestion MUST vérifier l’identité et le rôle GM/officier réels dans la guilde courante selon le système de permissions existant; chef de raid, assistant, autorité de butin ou conseil RCLootCouncil ne MUST NOT accorder ce droit. La délégation opérationnelle limitée du calendrier suit exclusivement FR-063 et FR-064.
- **FR-011**: L’autorisation administrative MUST échouer si le roster de guilde est absent, périmé ou ambigu.
- **FR-012**: Chaque saison, inscription, relation Main/Alt, demande de changement et décision administrative MUST posséder une identité stable et conserver un historique traçable des créations, modifications, approbations, rejets, retraits et annulations.
- **FR-013**: Les statistiques MUST présenter la composition des inscriptions par rôle, classe, type d’armure et catégorie de roster, selon les options configurées dans la saison.
- **FR-014**: Les statistiques MUST être calculées sans limite fixe de lignes et MUST être cohérentes avec les inscriptions visibles après application des mêmes filtres.
- **FR-015**: Pour la composition, chaque joueur MUST contribuer au plus une fois via son personnage Main sélectionné; les alts liés ne MUST NOT gonfler les totaux de joueurs.
- **FR-016**: Le produit MUST rendre explicite l’état de chaque inscription, les filtres appliqués, les totaux, les résultats vides, et l’état de disponibilité ou d’actualisation des données.
- **FR-017**: Le parcours Main/Alt MUST réutiliser les relations gérées par `CharacterEligibility`, y compris leurs identités canoniques et leur historique existant, sans créer de relation concurrente.
- **FR-018**: Le produit MUST permettre à un joueur de demander un changement de Main et réserver l’approbation ou le rejet aux GM/officiers autorisés.
- **FR-019**: Toute approbation d’un changement de Main MUST démarrer une pénalité Dibs de 14 jours pour le nouveau Main. Après expiration, un nouveau changement peut être demandé et approuvé, auquel cas une nouvelle pénalité de 14 jours démarre.
- **FR-020**: La probation Main/Alt MUST s’appliquer uniquement aux règles ou boutons Dibs appropriés pour le personnage candidat. Elle MUST NOT altérer les réponses, boutons ou décisions non-Dibs de RCLootCouncil.
- **FR-021**: Une inscription, une approbation ou une promotion Core MUST NOT ajouter, consommer, rembourser ou ajuster des Dibs. L’activation explicite d’une saison MAY initialiser ses allocations Dibs selon les règles de rang de cette saison pour les participants approuvés; elle MUST NOT modifier l’ancien ledger. Chaque transaction historique MUST garder son personnage d’origine.
- **FR-022**: Le solde courant et l’éligibilité Dibs d’une personne MUST suivre son identité de personne approuvée à travers ses personnages liés et son changement de Main; les personnages MUST NOT recevoir chacun un solde indépendant du seul fait qu’ils sont inscrits comme alts.
- **FR-023**: Avant de regrouper les soldes Dibs historiques de personnages reliés, un GM ou officier autorisé MUST les examiner et rapprocher en un solde de personne. Toute différence nécessaire MUST être enregistrée comme ajustement administratif append-only, avec acteur, date et motif; les transactions existantes MUST rester intactes. Le solde regroupé ne MUST NOT être activé avant la fin de ce rapprochement.
- **FR-024**: Les révisions de configuration, règles, roster approuvé et activation MUST être distribuées avec des références de révision/hash compatibles. Un client MUST NOT considérer une saison active ni un roster complet avant d’avoir les dépendances requises; les transferts restent bornés et l’état « en retard » visible.
- **FR-025**: Une inscription partielle, une synchronisation échouée ou une version incompatible MUST être signalée comme telle; un client MUST NOT présenter des données incomplètes comme un roster complet et confirmé.
- **FR-026**: La création, activation, fin, archive ou migration d’une saison MUST NOT effacer ses données ou celles des saisons précédentes. Les conversions d’identifiants historiques MUST être explicites, idempotentes et vérifiables; l’accès reste limité à la guilde propriétaire.
- **FR-027**: Les professions et équipes Mythic+ MUST rester hors de cette feature et ne MUST NOT être ajoutées au formulaire, aux statistiques ou à l’administration du roster saisonnier.
- **FR-028**: Le produit MUST fournir des validations de totaux par rôle, classe, type d’armure et catégorie, incluant plusieurs centaines d’inscriptions, des alts liés, des joueurs hors guilde, des inscriptions retirées et des filtres.
- **FR-029**: Les pages joueur et gestion MUST rester utilisables à différentes tailles de fenêtre; les listes MUST avoir un défilement ou une pagination bornée, et les colonnes et textes MUST rester lisibles sans débordement.
- **FR-038**: Les règlements visibles aux joueurs MUST être modifiables et versionnés dans la saison, avec date d’effet et auteur. Chaque saison conserve le texte qu’elle a publié; un changement ne modifie pas les saisons antérieures.
- **FR-039**: La voie de progression demandée (`CORE_PROGRESSION`, identifiant compatible conservé) MUST être séparée du statut accordé. Elle exprime une intention de participation selon les règles et horaires de la guilde; un candidat ne reçoit le statut approuvé qu'après décision GM/officier. Aucun jour fixe n'est imposé par le formulaire.
- **FR-040**: Les règles de promotion Core Raider MUST être configurables et versionnées par saison. La première livraison MUST permettre une évaluation et une promotion manuelles auditables; elle MUST NOT prétendre mesurer automatiquement présence, ponctualité, performance ou aide apportée.
- **FR-041**: Les règles de raid informatives MUST être distinguées des paramètres que le logiciel applique. L’interface ne MUST NOT annoncer qu’une règle textuelle est imposée si aucun mécanisme vérifiable ne l’applique.
- **FR-042**: Chaque brouillon MUST posséder une identité saisonnière canonique et des révisions concurrentes contrôlées. Toute inscription, règle, allocation, Main saisonnier et ledger MUST référencer ce même `seasonId`; les objets persistants séparés MUST partager cet identifiant et une révision/empreinte d’activation.
- **FR-043**: Un brouillon MUST pouvoir réutiliser des paramètres d’une saison antérieure sans recopier ses inscriptions, décisions, soldes courants ou transactions.
- **FR-044**: Les allocations de rang MUST être configurées par saison et rang WoW, avec une règle explicite pour un participant sans rang WoW. La voie Core/Raider ne change pas l’allocation, sauf règle explicite de cette saison.
- **FR-045**: La prévisualisation des allocations et la réconciliation MUST être limitées aux personnes approuvées du roster sélectionné, regroupées par identité Main/Alt approuvée; les personnages inactifs de la guilde ne MUST NOT être ajoutés simplement parce qu’ils figurent dans le roster complet WoW.
- **FR-046**: La réconciliation MUST distinguer l’initialisation d’une allocation de saison, les écarts de rang/allocation en cours de saison et le rapprochement de soldes historiques Main/Alt. Chaque écriture exige un aperçu révisé, une autorisation, un motif lorsque requis et un événement append-only idempotent.
- **FR-047**: L’activation MUST exiger une prévalidation des dates/règles, inscriptions approuvées, Main/Alt ambigus, rapprochements nécessaires et allocations. Elle MUST être idempotente et échouer sans exposer une activation ou un ledger partiel.
- **FR-048**: L’activation MUST garder l’ancien ledger et son historique consultables; les allocations de la nouvelle saison sont établies selon ses règles et son roster approuvé, sans importer silencieusement les soldes de l’ancienne saison.
- **FR-049**: Une saison MUST suivre les états Brouillon, Inscriptions ouvertes, Révision, Prête, Active, Terminée et Archivée, avec transitions autorisées et historique de l’acteur. L’archive intervient sept jours après la fin de saison, pas sept jours après la fermeture des inscriptions.
- **FR-050**: La migration des saisons existantes MUST préserver chaque saison Dibs, chaque saison roster, ses inscriptions et ses transactions. Toute ancienne liaison roster→Dibs MUST être conservée comme alias historique; la migration MUST NOT deviner un nouveau lien ni fusionner des soldes.

### Approved unified registration categories — 2026-11-16

- **FR-056**: For new seasons and draft editing, registration categories ARE the
  supported raid difficulties: Normal, Heroic and Mythic. One group of checkboxes
  MUST replace the free-text category field and separate difficulty selector in
  Guided Setup and direct creation/editing. At least one choice is required. Saving
  MUST supply the same selected identifiers for signup choices and raid difficulties;
  each raid night retains its independent optional expected difficulty. During open
  registration, players MUST be able to select one of the published unified raid
  categories when several choices are offered, without changing requested-path or
  Officer-approval semantics.
- **FR-057**: Apply this change only to new seasons and explicitly saved drafts,
  as confirmed by the user. Published seasons, existing registrations, historical
  category identities and revisions MUST NOT be migrated or rewritten. A legacy
  draft with unrecognized categories MUST require an explicit supported selection;
  opening its form alone MUST NOT modify authoritative data. Historical catalog
  descriptors remain retained as inactive entries when removed from a draft.
  The draft UI MUST NOT offer a competing custom-category editor. Before publishing,
  a legacy or locally edited draft MUST have its displayed selection explicitly saved.

This approval supersedes the independent signup/difficulty setup decision from
2026-11-15 for new and draft forms only. Existing published custom-catalog workflows
and the compatible domain APIs remain available; no schema or accounting rule changes.

### Approved registration date boundaries — 2026-11-16

- **FR-058**: New seasons and explicitly saved drafts MUST open registration
  strictly before the season starts (`registrationStartAt < startAt`), comparing
  full timestamps. If both end dates are configured, registration MUST close no
  later than the season ends (`registrationEndAt <= endAt`). End dates remain
  optional and MUST NOT precede their respective start dates. An omitted
  registration end MUST NOT allow registration past a configured season end;
  the existing lifecycle continues to enforce closure. The shared form and
  Guided Setup MUST validate before writes and provide localized errors; direct
  service calls and publication of a draft MUST enforce the same boundaries.
  Historical revisions, dates, hashes, replay receipts, synchronization and
  ledger transactions MUST NOT be rewritten or rejected solely by this new
  chronology rule. This refinement does not change lifecycle transitions.

### Faits de référence et limites de portée

- Le classeur `Raid Team Planner For 12.1.xlsx` présente une feuille « Week Raid » avec inscription/catégorie, joueur, classe ou spécialisation, deuxième choix, rôle, type d’armure, champs « token », « Dibs Used » et « Raid Token », et des totaux de composition. Ces éléments sont des exemples de contenu observé, pas des règles automatiques approuvées.
- Le classeur contient également des feuilles Profession et Mythic+ Teams, explicitement exclues de cette feature.
- Certaines formules du classeur sont cassées ou reposent sur des plages bornées. La nouvelle fonction doit valider les résultats avec les lignes réelles du roster et ne pas reproduire ces limites.
- Les exigences d’inscription, de gestion saisonnière, d’accès hors guilde, de lecture seule et de pénalité Main de 14 jours proviennent de la demande utilisateur et prévalent sur toute interprétation du classeur.
- L’architecture actuelle inclut un service `CharacterEligibility` pour les relations et la probation Main/Alt, `Permissions` pour l’autorité fondée sur la guilde, et des interfaces Player/Officer. Le transport des nouvelles données n’est pas confirmé et doit être étudié pendant le plan.

### Règlements initiaux de raid — configurables par saison

Les exemples suivants sont des valeurs initiales demandées par la guilde, pas des règles codées en dur. Les GM/officiers peuvent les modifier, les publier et les versionner pour une saison. Les textes informatifs sont séparés des paramètres réellement appliqués par l’addon.

- Communication pendant les pulls : instructions par le raid leader ou les personnes désignées; limiter le bavardage pendant les pulls; garder les échanges constructifs.
- Besoin, cupidité/transmog et passe : Need pour équiper en spécialisation principale, option Greed/Transmog pour hors-spécialisation, et passe pour les autres cas avant AotC, selon la règle publiée.
- Dibs : un appel par personne par saison, priorité Need++, appels avant le pull, et consommation seulement par le gagnant lorsque plusieurs personnes appellent.
- Pièces de set : une pièce par personne jusqu’à ce que toutes les personnes admissibles du groupe de jetons en aient une, toutes difficultés incluses.
- Alts : accès après AotC et priorité hors-spécialisation, avec exception lorsqu’un officier demande un changement de personnage pour combler un rôle ou une classe manquante.
- Changement de Main : approbation GM/officier, seuil d’écart d’ilvl configurable — 10 actuellement selon la règle fournie —, probation de deux semaines et règle de butin associée configurable, avec exception de rôle si elle est approuvée.

Une règle non automatisable ou non vérifiable dans WoW reste un règlement publié; le produit ne prétend pas l’imposer. Le joueur peut toujours voir la version applicable à la saison choisie.

### Key Entities *(include if feature involves data)*

- **Saison**: identité canonique, cycle de vie, calendrier, révisions des règles, roster, allocations et ledger associé.
- **Règles de saison**: règlement informatif et paramètres appliqués, chacun versionné et clairement distingué.
- **Manifeste d’activation**: révisions/empreintes exactes du règlement, roster approuvé, allocations et ledger rendus actifs ensemble.
- **Catalogue de statuts saisonniers**: ensemble versionné des niveaux de participation proposés pour une saison, avec identité stable, nom, explication, ordre, état actif, auteur et date d’effet.
- **Inscription saisonnière**: joueur/personne, personnages, Main saisonnier, voie demandée, statut accordé, spécialisation, rôles, révision de règle et historique d’approbation.
- **Évaluation Core Raider**: candidat, règle saisonnière applicable, décision manuelle, motif, auteur, date et version.
- **Allocation saisonnière**: règle par rang de guilde et état/solde attendu par personne approuvée, avec cas sans rang.
- **Réconciliation saisonnière**: aperçu versionné d’écarts entre roster approuvé, allocation attendue et ledger réel, puis décision auditée.
- **Personne**: identité canonique à laquelle appartiennent les relations de personnages, l’éligibilité et le solde courant de Dibs.
- **Relation Main/Alt**: association déclarée entre une personne et ses personnages, statut de revue, Main courant et historique des changements.
- **Demande de changement de Main**: ancien et nouveau Main, demandeur, décision, approbateur, dates d’effet et de fin de probation, motif et audit.
- **Rapprochement initial des soldes**: soldes historiques examinés par un GM/officier autorisé, solde de personne approuvé et audit de tout ajustement append-only nécessaire avant regroupement.
- **Roster publié**: projection des inscriptions autorisées à la consultation des membres, distincte des données administratives privées.
- **Statistiques de composition**: agrégats cohérents avec les inscriptions admissibles et la saison sélectionnée.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Un joueur peut compléter, modifier et consulter sa propre inscription à une saison ouverte sans qu’une inscription d’un autre joueur soit modifiée.
- **SC-002**: Dans un scénario de validation contenant au moins 1 000 inscriptions, 100 % des inscriptions admissibles apparaissent dans la liste paginée ou filtrée et les statistiques concordent avec les lignes correspondantes.
- **SC-003**: Pour chaque scénario de validation, les totaux par rôle, classe, armure et catégorie égalent le nombre d’inscriptions admissibles selon la règle de comptage et n’ajoutent aucun alt comme joueur supplémentaire.
- **SC-004**: 100 % des tentatives d’écriture par un joueur non autorisé, une personne hors guilde, ou avec un roster d’autorité indisponible sont refusées sans changement de données.
- **SC-005**: Toutes les approbations de changement de Main appliquent une échéance de probation à 14 jours; les demandes suivantes sont autorisées à être examinées après cette échéance et une approbation recommence la période.
- **SC-006**: La désactivation du module bloque chaque voie de création et de modification testée sans supprimer les saisons, puis la réactivation rend ces mêmes données accessibles.
- **SC-007**: L’inscription ou l’administration générale du roster ne produit aucune mutation Dibs ou loot; un changement de Main approuvé conserve exactement le solde courant de la personne et ne réécrit aucune transaction historique.
- **SC-008**: Les joueurs peuvent parcourir le roster en lecture seule et les GM/officiers peuvent effectuer les tâches de gestion sans exposition de champs privés dans la vue publique.
- **SC-009**: La validation en jeu vérifie l’inscription d’un personnage hors guilde, la consultation par un joueur, le refus des permissions non valides, l’actualisation après synchronisation, et les interfaces aux tailles de fenêtre prises en charge.
- **SC-010**: Dans 100 % des scénarios de modification d’un statut publié, les nouvelles inscriptions utilisent la nouvelle version tandis que les inscriptions historiques continuent d’afficher le nom et l’explication de la version choisie initialement.
- **SC-011**: Lors d’une nouvelle saison, aucune désignation saisonnière antérieure n’est comptée comme inscription confirmée sans une nouvelle action du joueur ou une décision administrative auditée.
- **SC-012**: Créer et éditer un brouillon, fermer les inscriptions ou publier un règlement ne modifie jamais l’identifiant ou le solde du ledger actif.
- **SC-013**: L’activation validée référence un seul `seasonId` et des révisions cohérentes pour règlement, roster approuvé, allocations et ledger; une erreur injectée ou un rejeu ne crée ni demi-activation ni double allocation.
- **SC-014**: Dans un test de saison contenant 30 participants approuvés et au moins 900 membres/personnages historiques non inscrits, l’aperçu et la réconciliation ne calculent/affichent que les 30 participants, avec une ligne par personne Main/Alt.
- **SC-015**: Un candidat inscrit sur la voie Core reste Raider/candidat jusqu’à une promotion explicite auditée; une modification de la règle de promotion ne change pas les décisions passées.
- **SC-016**: Les règlements historiques restent affichables dans la langue disponible et identiques à la révision publiée pour chaque saison, même après modification de la saison active.
- **SC-017**: Dans 100 % des scénarios testés, la consultation d'une révision affiche
  le contenu exact de cette révision avec auteur, date/heure et motif, et un
  joueur ne peut obtenir ni l'historique ni le détail.
- **SC-018**: Chaque restauration testée crée exactement une nouvelle révision par
  portée restaurée, laisse les révisions antérieures identiques, est refusée sans
  motif, confirmation valide ou avant activation pour le calendrier, et est
  acceptée par un client récepteur existant.
- **SC-019**: Enregistrer, recevoir ou abandonner un brouillon laisse les révisions
  publiées, les inscriptions et le ledger identiques; un brouillon reçu d'un
  joueur, hors canal OFFICER ou par un client local non officier est refusé sans
  changement de données.

## Assumptions

- Une inscription appartient à une saison, une personne canonique et un personnage; un joueur peut inscrire plusieurs personnages, mais un seul Main contribue aux statistiques de composition par saison.
- Les catégories et horaires trouvés dans le classeur restent configurables. `AotC` est interprété comme le statut `Raider`; `Sunday` décrit une équipe ou un horaire plutôt qu’un niveau d’autorité; `Casual` peut rester un statut configurable si le GM le souhaite.
- Les descriptions fournies pour Guild Master, Officer, Core Raider, Raider, Member, Initiate et Alt / Officer Alt constituent le catalogue initial demandé, pas des règles immuables. Une politique d’inactivité de cinq mois ou des avantages de banque/réparation restent informatifs tant qu’une feature distincte ne les automatise pas explicitement.
- Les champs « Dibs Used » et « Raid Token » sont omis de cette feature pour le moment.
- L’inscription et les approbations ne mutent pas le ledger. L’activation crée un nouvel espace d’allocation par saison; les soldes ne sont pas reportés implicitement de la saison précédente. Le solde d’une personne est distinct de son personnage affiché; les transactions historiques restent append-only.
- Les allocations restent fondées sur les rangs WoW par saison selon la constitution. Le roster approuvé limite les personnes ciblées; la demande de voie Core et le statut Core Raider accordé ne sont ni une permission ni un facteur d’allocation automatique.
- Un participant hors guilde reçoit l’allocation « sans rang » explicitement définie par saison; aucun rang ou identité Battle.net n’est inféré.
- La saison logique peut continuer à utiliser des stockages/synchronisations distincts par domaine. Un manifeste d’activation et un identifiant canonique garantissent leur cohérence sans devoir transférer le roster entier dans chaque message.
- La période de probation est exactement 14 jours à compter de l’approbation, sauf clarification ultérieure; l’application de cette pénalité suit les règles Dibs existantes et ne désactive pas globalement le personnage dans RCLootCouncil.
- Les données historiques restent conservées lorsqu’une saison se termine, quand un module est désactivé ou lorsque le joueur change de guilde; leur visibilité reste limitée à leur guilde d’origine et aux accès autorisés.
- Le plan doit confirmer les limites des API WoW Retail et du transport addon-à-addon disponibles avant de choisir comment distribuer le roster, particulièrement pour les personnages hors guilde.

## Références transverses (documentaires, non normatives)

- **020-multi-ledger-independent-raid** : les ledgers de guilde multiples
  représentent la comptabilité séparée d'équipes ou de programmes de raid. Les
  groupes du calendrier saisonnier de la présente feature sont des étiquettes
  organisationnelles sans lien avec un ledger. L'activation écrit les
  allocations initiales dans le ledger actif au moment de l'activation. La
  question de lier explicitement un groupe de calendrier à un ledger pour les
  guildes à plusieurs équipes est une décision produit ouverte suivie hors de
  ce document ; tant qu'elle n'est pas tranchée, les deux features ne doivent
  pas coupler implicitement l'identité d'un ledger aux groupes du calendrier.
- Terminologie : une occurrence de raid du calendrier n'est ni une
  `IndependentRaidSession` (contexte comptable éphémère de 020) ni une session
  de loot RCLootCouncil ; aucune ne crée ni n'implique l'autre.
