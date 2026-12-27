# Mode d'emploi joueur

Ce guide explique l'utilisation quotidienne de RCLootCouncil_dibs pour un joueur.

Il decrit le code actuel. Consultez les [versions et telechargements](../../README.md#downloads)
avant l'installation : le deplacement et la taille de l'icone ont ete ajoutes
dans la version publiee 0.8.9. Les chemins de captures en attente
inventorient des images Retail manquantes, pas des preuves de validation.

## A quoi sert Dibs ?

### Corrections des retours Retail — 2026-12-04

En inscription Mythique, **Core Raider (demande)** est une voie souhaitée, pas
un statut attribué. Seuls le GM ou les officiers décident des promotions selon
les critères publiés pour la saison. Les critères absents sont signalés; aucun
seuil de présence ni Dib n'est attribué automatiquement.
Le résumé Mes Dibs explique maintenant la disponibilité et la différence entre
la saison comptable et une saison de raid ouverte aux inscriptions, avec des
raccourcis sûrs. Cliquer **Insc. ouvre / Insc. ferme** dans le calendrier ouvre
Inscription pour cette même saison, même si vous étiez dans un autre sous-onglet.
Ce clic ne vous inscrit pas. Les corrections restent à reconfirmer dans Retail.

### Répondre à un officier — candidat 0.9.1-dev.5

Quand un officier attend des informations sur votre signalement, Mes Dibs propose
« Répondre à un officier » après le résumé du solde. Le raccourci ouvre votre dossier;
il n’envoie aucune réponse et ne change pas vos Dibs à lui seul. Une réception
confirmée signifie livraison à un responsable autorisé, pas acceptation de la
demande, correction du solde ou réception par toute la guilde. Rendu Retail à vérifier.

### Configuration initiale de la guilde

Si vous ne voyez que « Configuration de guilde », le maître de guilde ou un
officier doit terminer les étapes requises de Guided Setup. Les pages apparaissent
ensuite selon leur configuration. Une inscription saisonnière peut être ouverte
avant l'activation comptable; les noms et descriptions de statuts proviennent du
catalogue publié par votre guilde. Une voie demandée n'accorde pas automatiquement
un statut approuvé. Aucun jour de progression n'est imposé par le formulaire.

Dibs est un registre saisonnier de priorite de butin gere par la guilde. Il
affiche votre solde, conserve les demandes Pre-Dib et ajoute un debit lorsqu'un
gain eligible est valide.

Dibs ne fait pas les choses suivantes :

- il ne remplace pas le vote RCLootCouncil ;
- il ne garantit pas qu'un joueur gagnera un objet ;
- il ne depense pas un Dib lors de la creation d'une demande ;
- il ne permet pas a un joueur de modifier le registre Dibs de guilde ou les regles ;
- il ne partage pas les votes, candidats ou reponses live avec un autre raid.

> **Attention :** un Master Looter RCLootCouncil n'a pas automatiquement les
> droits d'administration Dibs. Le GM et les Officers verifies restent les
> autorites pour les regles et les corrections.

_Capture Retail en attente : vue Joueur, solde, saison, selecteur de ledger et
Preferences de mini-carte — `docs/assets/guides/screenshots/fr/player/player-overview.png`._

## 1. Ouvrir l'interface

Commandes principales :

```text
/dibs ui          Ouvre la fenetre Joueur
/dibs balance     Affiche votre solde
/dibs requests    Ouvre vos signalements (page Signalements)
/dibs vault <lien|[Nom]|itemID> <LFR|Normal|Heroic|Mythic>  Enregistre manuellement un objet du Grand Coffre
/dibs minimap show|hide  Affiche ou masque l'icone Dibs sur la mini-carte
/dibs minimap scale <50-200>  Regle la taille de l'icone (en %)
/dibs minimap reset  Remet l'icone a sa position et sa taille par defaut
/dibs help        Affiche l'aide des commandes
```

Glissez l'icone Dibs avec le clic gauche pour la deplacer autour de la mini-carte. La taille se regle aussi dans **Joueur > Preferences**; ces choix sont enregistres pour ce personnage.

Vous pouvez aussi utiliser `/dibs options`, puis les boutons de lancement des fenetres Joueur et Demandes.

Apres la connexion, le clic gauche sur l'icone Dibs ouvre/ferme la vue Officer
si autorise, sinon la vue Joueur. Le clic droit ouvre/ferme la vue Joueur.
Elle ne donne aucun droit d'Officer ou de GM : c'est seulement un
raccourci. Vous pouvez aussi l'afficher ou la masquer dans **Joueur >
Preferences**. Ce choix est enregistre pour le personnage et l'icone est
affichee par defaut.

## Installation et premier lancement

1. Installez le dossier `RCLootCouncil_dibs` dans `Interface/AddOns/`.
2. Activez l'addon sur l'ecran de selection du personnage.
3. Faites `/reload` apres une installation ou une mise a jour.
4. Demandez au GM ou a un Officer de confirmer la saison et les regles actives.
5. Lancez `/dibs ui` et verifiez la saison, le solde et l'etat de l'integration.

RCLootCouncil est optionnel. En mode Standalone, Dibs gere le registre et les
demande localement ; en mode RCLootCouncil, RCLootCouncil gere le vote et la
finalisation du butin.

## Regles de butin de guilde

Dans DIBS, le maitre de guilde adopte explicitement les regles de butin
de guilde et publie leurs modifications. Les officiers verifies peuvent
modifier un brouillon local et appliquer le preset Dibs, mais seul le GM peut
adopter ou publier les regles de guilde. Les anciennes valeurs locales ne
constituent pas une autorite de guilde. Raid Readiness distingue les etats suivants :

- `GUILD_LOOT_RULES_READY` : une version de guilde valide est presente ;
- `LOCAL_LEGACY_ONLY` : les anciennes regles restent un repli local avant
	adoption, pas une decision partagee ;
- `GUILD_LOOT_RULES_NOT_CONFIGURED` : le GM n'a pas encore adopte les regles ;
- `GUILD_LOOT_RULES_SYNC_BEHIND` : conservez la derniere version recue et
	laissez la synchronisation se retablir ;
- `GUILD_LOOT_RULES_INCOMPATIBLE` : mettez DIBS a jour avant d'utiliser les
	regles partagees ;
- `UNAVAILABLE` : les types de butin pris en charge n'ont pas pu etre charges.

La synchronisation de ce candidat exige la famille 0.9.x des deux cotes. Les
clients en 0.8.x ou plus anciens doivent passer en 0.9.x pour rejoindre ces pairs.

## Allocations par rang

Votre allocation de depart est enregistree pour la saison. Si votre rang de
guilde change, un Officer peut valider un complement lorsque la nouvelle
allocation attendue est superieure. Une allocation attendue plus faible ne
retire jamais les Dibs deja attribues, ne cree aucune dette et ne modifie pas
votre solde par un ajustement negatif. Contactez un Officer si votre allocation
de depart semble incorrecte.

## 2. Comprendre les Dibs

Un Dib est une unite de priorite definie par la guilde pour la saison active.

- Votre solde est propre a la guilde et a la saison.
- Une nouvelle saison peut avoir de nouvelles allocations.
- Un changement de grade ne reecrit pas l'historique passe.
- Avoir le plus de Dibs ne garantit pas de gagner un objet.
- Le GM et les Officers definissent les regles et les allocations.

Dans la fenetre Joueur, verifiez :

- la saison active et le ledger sélectionné (menu déroulant en haut du tableau si la guilde gère plusieurs rosters) ;
- votre solde disponible ;
- vos derniers mouvements ;
- vos demandes Pre-Dibs actives ;
- l'etat de l'integration RCLootCouncil, si elle est utilisee.

Utilisez la recherche et les filtres de l'historique pour retrouver les objets,
les details de rencontre enregistres, la source, le statut et les dates.
Saisissez les dates au format `YYYY-MM-DD`; les dates de debut et de fin sont
inclusives. La recherche ne porte que sur les metadonnees presentes dans
l'enregistrement : un ancien enregistrement sans raid ni boss ne correspondra
pas a une valeur de remplacement. Effacer un filtre conserve les autres; tout
effacer restaure le perimetre initial de la page. La recherche est en lecture
seule et n'expose ni les donnees d'autres joueurs ni les preuves privees des
Officers.

### Raids Indépendants et PUGs

Si vous participez à un raid indépendant mené par un Master Looter avec Dibs :
- Vous avez seulement besoin de l'addon RCLootCouncil standard.
- Cliquer sur le bouton "DIB" dans la fenêtre de vote RCLootCouncil consomme un point de la session temporaire du raid.
- Ces attributions n'affectent pas votre solde de guilde habituel (sauf réconciliation ultérieure par un officier).

## 3. Faire une demande Pre-Dib

Une demande Pre-Dib signale que vous souhaitez un objet. Elle ne depense aucun Dib au moment de sa creation.

### Depuis l'interface

1. Ouvrez l'Adventure Guide ou la ligne de butin RCLootCouncil.
2. Selectionnez un objet eligible.
3. Cliquez sur l'action Dibs ou Pre-Dib.
4. Verifiez l'objet, la difficulte et la saison.
5. Confirmez la demande.

### Depuis une commande

```text
/dibs pre <itemID> [nom de l'objet]
```

La commande depend de la configuration de la guilde et de la saison active.

Une meme demande active pour le meme joueur, objet, saison et difficulte n'est pas dupliquee.

## 4. Suivi du Grand Coffre

Ouvrez `/dibs ui`, puis **Grand coffre**. Cette page en lecture seule affiche
vos objets enregistres, toutes saisons confondues dans le perimetre de guilde
actuel, du plus recent au plus ancien, avec 10 entrees par page. Les colonnes
montrent la date, l'objet, la difficulte et la verification; survolez une ligne
pour la source, la semaine de reset, la synchronisation et l'explication des
preuves. Les preuves privees des officiers ne sont pas affichees.

Le haut de la page indique si la capture automatique est **active**,
**indisponible sur ce client** ou **desactivee par la politique de guilde**.
Quand elle est active, le compteur indique les choix d'equipement lisibles du
coffre actuellement ouvert, pas le nombre d'objets deja acquis. Une cle
mythique ou un autre supplement reconnu ne compte pas comme un choix
d'equipement et ne bloque pas la capture de l'objet choisi.
La ligne **Derniere capture** explique la derniere tentative de la session;
c'est un diagnostic temporaire, pas un historique conserve apres rechargement.

La fenetre Joueur affiche les acquisitions du Grand Coffre avec l'objet, la
source, la semaine de reset, l'etat de verification, l'explication
d'eligibilite et l'etat de synchronisation. Ouvrir le coffre ou regarder un
choix ne constitue pas une acquisition confirmee.
La detection automatique exige le choix effectivement reclame, la reception
du meme objet par votre personnage et la fin de disponibilite des recompenses.
Elle doit etre active avant le retrait; elle ne reconstruit pas les retraits
passes a partir du chat ou du contenu des sacs. Si une de ces preuves manque,
utilisez le secours manuel ci-dessous. Si l'infobulle de l'objet charge en
retard, Dibs reessaie la meme capture prouvee lorsque les donnees arrivent,
tant que son contexte reste valide. L'historique ouvert se rafraichit apres
l'enregistrement.

Chaque membre doit avoir Dibs actif lors du retrait et le module **Pre-Dibs**
active. L'acquisition enregistree est ensuite synchronisee periodiquement
dans la guilde vers **OfficerUI > Vault Review**; elle n'apparait donc pas
necessairement instantanement chez les officiers. La transmission respecte
l'identite du proprietaire et les autorisations de revue des officiers.
Les anciens retraits jamais enregistres ne sont pas recuperes automatiquement.
La validation reelle joueur vers officier reste en attente : suivez la
[liste des tests Retail du candidat](../audits/0.8.12-TESTS-RETAIL-FR.md).

Les filtres de l'historique du Grand Coffre portent sur l'objet, la source, le
statut et les dates enregistres. Les dates `YYYY-MM-DD` sont inclusives. Une
metadonnee absente ne correspond pas a une valeur de remplacement; effacer un
filtre conserve les autres. Les resultats restent limites a votre perimetre de
guilde/personnage et n'incluent pas les preuves privees des Officers.

Si le client Retail ne fournit pas de signal fiable, utilisez :

```text
/dibs vault <lien | [Nom de l'objet] | itemID> <LFR | Normal | Heroic | Mythic>
```

Avec le lien complet seul (Maj-clic), Dibs lit l'infobulle de cette variante exacte :

- Un objet de **raid** garde son origine **Raid Finder (LFR)**, **Normal**, **Heroic** ou **Mythic**, meme
  si sa piste d'amelioration est superieure : **Heroic** avec **Mythe 5/6** reste **Heroic**.
  **Raid Finder** sur la piste **Veteran** est enregistre comme **LFR**.
- Un objet de **donjon** (marque **Mythic+**, ou **Mythic** sur la piste Champion
  pour un Mythique 0, ou **Heroic** sur la piste Veteran) suit sa piste :
  un objet de donjon **Heroic** sur **Veteran** reste **Heroic** ;
  **Champion** = Normal, **Heros** = Heroic,
  **Mythe** = Mythic. **Mythic+** avec **Heros 6/6** donne Heroic.
- Une piste inferieure a **Veteran**, des lignes contradictoires ou une combinaison
  origine/piste inattendue ne sont pas classees automatiquement.

L'ilvl et le niveau de l'activite du coffre ne sont pas utilises. Si le client ne
fournit aucun classement lisible via `C_TooltipInfo.GetHyperlink`, la difficulte est obligatoire
(`LFR`/`Raid Finder`, `Hero`/`Heroique` et `Myth`/`Mythique` sont acceptes) ; sans difficulte valide, rien n'est enregistre et l'aide s'affiche.
Un nom tape entre crochets, par exemple `[Nom de l'objet] Heroic`, doit etre
connu du client ; sinon utilisez le lien (Maj-clic) ou l'ID.

L'enregistrement manuel reste `MANUAL_RECORDED` jusqu'a la revue d'un Officer.
Pour conserver la variante exacte, tapez `/dibs vault `, faites Maj-clic sur
l'objet dans vos sacs ou votre equipement pour inserer son lien complet,
Ajoutez ` LFR`, ` Mythic`, ` Heroic` ou ` Normal` seulement pour un classement manuel
explicite ; une difficulte saisie explicitement est prioritaire. La detection automatique
utilise la meme regle et exige toujours la preuve du retrait effectif.
Si aucune difficulte ne peut etre classee (par exemple un objet de donjon Aventurier),
rien n'est enregistre automatiquement ; utilisez la commande avec une difficulte
explicite pour une revue manuelle. Une difficulte absente ne devient jamais Normal par defaut.
Les classements deja enregistres ne sont pas reecrits.
Les noms d'objets et les textes de verification reviennent a la ligne au lieu
d'etre coupes. Survolez le nom pour afficher l'infobulle ou cliquez pour ouvrir
le lien. La date est compacte ; l'aide de ligne conserve l'heure complete.
Un lien de base marque **reference d'objet** ne prouve pas la variante acquise.
Une saisie par identifiant seul charge le nom mais ne retrouve pas la variante
acquise. Si une seule variante de cet ID est equipee ou dans les sacs, un
**apercu possede** affiche son infobulle sans modifier l'enregistrement ni prouver
son origine Grand Coffre. Plusieurs variantes differentes laissent la variante
exacte indisponible. Ressaisir la commande ne remplace pas une acquisition existante.
Pour invalider une saisie erronee, un Officer peut la rejeter dans Vault Review
avec une raison. L'entree et la trace de revue sont conservees; il ne s'agit
pas d'une suppression definitive ni d'une annulation libre par le joueur.
Une acquisition du Grand Coffre est une preuve d'eligibilite et ne depense
jamais de Dib. L'historique est propre a la guilde actuelle, ou au personnage
lorsqu'il est sans guilde.

_Capture Retail en attente : historique et statut du Grand Coffre —
`docs/assets/guides/screenshots/fr/player/player-vault-history.png`._

## Drop-Dib : quand l'objet tombe

Le Drop-Dib est le debit lie a un gain finalise, et non la demande initiale.

1. L'objet est propose dans la session de butin.
2. Les joueurs et Officers utilisent le workflow de vote configure.
3. Le Master Looter valide le gain dans RCLootCouncil, si l'integration est active.
4. Dibs verifie l'objet, le gagnant, la reponse, l'autorite et l'identite de la session.
5. Un seul debit est ajoute au ledger si toutes les conditions sont valides.

Un objet gagne en mode test, un callback incomplet, un doublon ou un objet exclu
ne doit pas reduire le solde.

_Capture Retail en attente : action Pre-Dib ou Drop-Dib —
`docs/assets/guides/screenshots/fr/player/player-loot-action.png`._

## 4. Gerer ses demandes

Dans **Mes Dibs** (**My Dibs** sur le client EN), **Résumé** présente vos Dibs
restants, votre allocation et les Dibs utilisés. Choisissez **Pré-Dibs** pour
les demandes actives, gagnées et passées. Si la même saison existe dans le roster,
**Gérer les personnages de cette saison** ouvre **Mes personnages** dans le
roster, au lieu d'afficher un deuxième formulaire Main/Alt. **Personnages** reste
disponible pour une saison comptable sans équivalent dans le roster ou lorsque
le module est indisponible ; aucune autre saison de raid n'est substituée.
Changer d'onglet n'envoie aucune demande et ne modifie pas les comptes.
Une déclaration exige toujours l'approbation d'un officier. La probation et le
raccourci vers un signalement nécessitant une réponse restent visibles.

Dans cette page (Pre-Dibs actifs, Pre-Dibs gagnés et Pre-Dibs passés), vous pouvez :

- consulter le statut d'une demande ;
- annuler votre propre demande active ;
- voir l'objet et la difficulte associes ;
- suivre une demande confirmee ou accomplie.

Une demande qui ne gagne pas l'objet reste active sauf si vous l'annulez ou si la politique de la guilde la ferme.

Vous ne pouvez pas annuler la demande d'un autre joueur.

### Statuts d'une demande

- **pending** : demande creee mais pas encore confirmee ;
- **confirmed** : demande active et confirmee ;
- **invalidated** : demande rendue invalide par la politique ou les donnees ;
- **fulfilled** : demande associee a un gain finalise ;
- **cancelled** : demande annulee par son proprietaire ou la politique.

## Signalements et suivi (0.8.8)

La page **Signalements** (`/dibs requests`) est distincte des réservations Pre-Dib, qui restent sur **My Dibs**.
Signalez uniquement votre propre problème. L'enregistrement ne prouve pas la
réception : les détails indiquent **En attente d'envoi**, **Envoyée ; réception
attendue**, **Reçue** ou **Erreur de livraison**. Reçue ne signifie pas résolue.
Un destinataire hors ligne ou ancien ne reçoit aucun chuchotement ; la demande
reste enregistrée après rechargement. La livraison nécessite un coordinateur
vérifié compatible et les deux clients connectés.

Répondez à une question de l'officier dans le même fil. Ses réponses publiques
et la conclusion restent visibles, mais pas les preuves administratives internes.
**Réessayer la livraison** reprend le travail en attente ; une réponse devenue
obsolète utilise la dernière révision reçue. Un changement d'autorité bloque
la reprise automatique pour éviter les doubles corrections.

Les rappels de suivi fonctionnent uniquement lorsque WoW est ouvert et respectent
la préférence locale de notifications. Reporter le rappel ne concerne que ce
personnage. Les étapes Résolue/Rejetée, Clôturée, puis Archivée conservent le
dossier et ne modifient jamais le solde.

## Solde et historique

Le solde est calcule a partir des transactions du ledger pour la saison active.
L'historique indique notamment le type d'operation, la quantite, la raison, la
date et la reference du gain quand elle existe.

La fenetre Joueur est en lecture seule pour les soldes et les regles de guilde.
Vous pouvez envoyer ou annuler vos propres demandes Pre-Dib; un GM ou un
Officer autorise doit effectuer toute correction de solde.

Une correction ne supprime pas l'operation originale : elle ajoute une nouvelle
operation auditee. Ne comparez donc pas seulement le solde; ouvrez l'historique
lorsque le resultat semble inattendu.

## 5. Quand un Dib est-il depense ?

Un Dib est depense uniquement lorsqu'un gain eligible est finalise et valide.

Ne depensent pas automatiquement de Dib :

- la creation d'une demande Pre-Dib ;
- un objet simplement propose ou vote ;
- un gain de test ;
- un gain invalide, incomplet ou duplique ;
- une acquisition de la Grande chambre forte ;
- un objet personnel ou exclu par la politique.

Avec RCLootCouncil, le Master Looter finalise le gain. Dibs enregistre ensuite le debit si toutes les verifications sont valides.

## 6. Signaler un probleme

Ouvrez **Signalements** dans la fenetre Joueur, ou utilisez `/dibs requests`, puis remplissez **Signaler un probleme** : type de probleme (par exemple debit incorrect ou objet/joueur incorrect), entree du registre concernee si possible, et note. Dans **Historique**, un clic gauche sur une ligne ouvre ses details; le clic droit conserve **Voir les details**. Les details proposent **Signaler un probleme sur cette operation**, qui preselectionne la transaction. Vos signalements apparaissent ensuite dans **Mes demandes de revision**.

Ajoutez si possible :

- l'objet concerne ;
- le joueur concerne ;
- la transaction ou le gain concerne ;
- une explication courte et precise.

Le signalement est prive. Un Officer peut demander des informations supplementaires. Une correction ne supprime pas l'ancien historique : elle ajoute une nouvelle operation auditee.

## 7. Messages courants

- **Aucune saison active** : la guilde doit activer une saison.
- **Objet non eligible** : l'objet n'est pas dans les categories autorisees.
- **Pre-Dibs desactive** : la fonction est desactivee par le GM.
- **Contexte de raid requis** : le mode Encounter exige d'etre dans le raid correspondant.
- **Integration indisponible** : RCLootCouncil est absent, desactive ou pas encore pret. Le mode Standalone peut rester utilisable.
- **En combat** : certaines fenetres protegees s'ouvriront apres la fin du combat.

- **Permission refusee** : les actions d'administration sont reservees au GM et aux Officers.
- **Historique indisponible** : RCLootCouncil est absent, non charge ou ne fournit pas de preuve exploitable.
- **Gain non finalise** : un vote ou une proposition ne suffit pas pour un debit.

## Depannage et FAQ

### Pourquoi ma demande n'apparait-elle pas ?

Verifiez la saison active, la difficulte, la categorie de l'objet et le mode
Pre-Dib. En mode `ENCOUNTER`, vous devez etre dans le raid correspondant.

### Pourquoi mon solde n'a-t-il pas baisse ?

Le gain peut etre en attente, en test, invalide, duplique ou exclu. Demandez a
un Officer de verifier la reference du gain et l'historique.

### Puis-je modifier directement mon solde ?

Non. Contactez un Officer avec le nom de l'objet, l'heure, le joueur gagnant et
la reference RCLootCouncil si disponible.

### Que faire si RCLootCouncil est absent ?

Le mode Standalone peut continuer a afficher les soldes et les demandes. Les
fonctions qui exigent une preuve RCLootCouncil restent indisponibles.

### Que signifie ``Unavailable`` ou ``Blocked`` ?

`Unavailable` indique souvent qu'un contexte optionnel manque. `Blocked` indique
qu'une condition de securite ou de configuration empeche une action. Ne tentez
pas de contourner l'etat ; demandez une verification GM/Officer.

## 8. Bonnes pratiques

- Verifiez l'objet et la difficulte avant de confirmer.
- N'envoyez pas de donnees de guilde ou d'historique dans un canal public.
- Consultez votre historique apres un gain ou une correction.
- Contactez un Officer avec l'heure, l'objet et le contexte si un resultat semble incorrect.

## Inscription au roster saisonnier

Selectionnez la saison et lisez ses regles publiees. Utilisez **Inscription**
pour voir la **révision publiée** : ce numéro décrit les règles enregistrées,
pas la version de l'éditeur. Les aperçus locaux des officiers restent privés
jusqu'à une publication réussie et sa réception sur votre client. Utilisez ce même onglet
pour votre formulaire, **Mes personnages** pour les
relations Main/Alt et **Roster de guilde** pour consulter le roster public.
Si une nouvelle révision est reçue pendant que la vue des règles est ouverte,
elle s'actualise automatiquement et indique la révision publiée. Un client hors
ligne récupère les règles à sa prochaine synchronisation valide.
Changer d'onglet n'enregistre rien et conserve les saisies en cours tant que la
page reste ouverte.

Pendant les inscriptions, vous pouvez soumettre ou modifier votre personnage,
ses spécialisations, ses rôles et la voie demandée. La classe est détectée par
WoW lorsque possible; sinon, choisissez-la pour afficher les spécialisations
compatibles avec les rôles. Par exemple, un Prêtre peut choisir Holy ou
Discipline en rôle Soigneur, Shadow en Dégâts, et ne voit pas Tank. Un Chaman
peut choisir Restoration en Soigneur, Elemental ou Enhancement en Dégâts, et ne
voit pas Tank. Si vous retirez un rôle incompatible, le formulaire efface la
spécialisation concernée et vous demande un choix principal compatible.
Si la saison propose plusieurs catégories de raid
unifiees, choisissez Normal, Heroic ou Mythic parmi ses choix publies. Demander
la progression Core ne donne pas le statut Core Raider : une decision distincte
GM/Officer est necessaire. L'inscription ne change jamais vos Dibs.

Declarez explicitement les relations Main/Alt et demandez les changements de
Main dans le formulaire de saison. Une approbation commence une probation Dibs
de 14 jours, sans modifier les reponses ordinaires de RCLootCouncil. Le roster
public reste en lecture seule; les filtres s'appliquent aux lignes et aux totaux.
Changer de saison recharge son inscription avant toute sauvegarde.

La desactivation du module conserve l'historique et bloque les ecritures. Une
synchronisation incomplete ne confirme pas l'activation; un apercu seul
n'alloue aucun Dib.

## Calendrier de saison — essai local

La vue **Calendrier de saison** affiche les données présentes sur votre client
et les anciens horaires séparément. Chaque journée montre jusqu'à deux aperçus ;
sélectionnez-la pour voir la liste complète paginée. Les anciens horaires
hebdomadaires ne sont pas des événements datés. Le statut des inscriptions de
la saison choisie et ses dates d'ouverture et de fermeture s'affichent au-dessus
du mois, même sans données de séance ; elles suivent le jour civil local de cet
ordinateur et sont marquées dans la grille. **Ouvrir mon inscription** mène à la
page d'inscription de cette saison sans vous inscrire. Elle ne modifie pas vos Dibs. Le calendrier
n'est pas synchronisé : une séance absente ici n'indique pas qu'elle n'existe
pas chez un officier. Cette vue n'a pas encore été validée dans WoW Retail.
