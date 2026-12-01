# Sweep vérif design ↔ Hotwire — journal vivant

> Boucle « Sweep vérif tous écrans » (choix Michael, 2026-06-25). Méthode par écran :
> rendu **Playwright desktop (1280) + mobile (iPhone 13)** connecté, comparaison au design
> Claude « Projet Terranova », correction des **vrais écarts** uniquement, commit, coche.
> Harnais : `/tmp/sweep/shot.ts` (login → `storageState` réutilisé ; `targets.json`).
> Légende : ✓ vérifié on-brand · ⚠ écart corrigé · ✗ écart ouvert · ▢ pas encore balayé.

## Découvertes transverses (à traiter)
- **Emoji utilisés comme icônes** (viole « pas d'emoji, `nav_icon` SVG ») — **audit robuste :
  ~37 occurrences / 17 fichiers**, y compris des **valeurs i18n** (`views.fr.yml`, `fr.yml`),
  pas seulement des templates. Helper : ajout `bell` / `bell_off` / `comment` (Lucide stroke).
  - **Fait + vérifié Playwright** : `projects/show` pastilles membres (🔔🔕💬 → bell/bell_off/comment)
    + action-row (🔒 Sur invitation → lock, 🌐 Tout le hub → globe, 🌐/🤝 réseau Nova → share, 📋 Template → template) ;
    `hill_charts/history` (💬 → comment). Helper : +bell/bell_off/comment/lock/globe/share/template.
  - **Décidé (Michael)** : libellés d'action → **icône SVG en préfixe** (`nav_icon`) ; **auto-push** chaque lot vérifié.
  - **✅ `corbeille` (🗑️) fait + vérifié** (passe coordonnée) : escape `\U` ôté de `ui.corbeille` (clé partagée) ;
    `nav_icon('trash')` ajouté sur projects/show + card_tables/_column ; cards/show avait déjà un `<svg>` inline
    (le strip retire le doublon). Vérif **curl/text** (pas d'image) : `trash_emoji=0`, `<svg>` présent, 200 sur
    /projects/2 + /card_tables/20 + /cards/25. Helper : +trash.
  - **✅ `tg_suivi`/`tg_suivre` (🔔🔕 Suivi/Suivre) + 🗑️ hardcodé `messages/show`** : escape `\U` ôté (clé
    partagée « suivre ») ; `cards/show` avait déjà un `<svg>` bell inline (strip retire le doublon) ;
    `nav_icon(bell/bell_off)` ajouté sur `messages/show` + `hill_chart_snapshots/show` ; bouton 🗑️ hardcodé
    `messages/show` → `nav_icon('trash')`. Vérif curl/text : `bell=0`, `trash=0`, `<svg>` présent, 200 sur
    /cards/25 + /messages/26 + /hill_chart_snapshots/18.
  - **✅ Adminland dashboard** : 🧭🔑🤖👥📊 → `nav_icon` (compass/key/robot/users + `reporting` réutilisé) ;
    helper +compass/key/robot/users. **⚠ icônes neuves render-vérifiées seulement** (esthétique envoyée à
    Michael — image non lisible de mon côté, contexte saturé). Vérif /adminland : 200, svg=12, i18nmiss=false.
  - **✅ Bugs i18n FR** (le locale FR contenait de l'anglais + emoji) : `new_for_you` « ✨ New for you » →
    « Nouveautés pour toi » ; `bubbled_up` « 🔼 Bubbled up » → « Remonté » ; `previous` « 🕰️ Previous » →
    « Précédents » ; `tu_es_a_jour` « …🎉 » → sans emoji. *(perl -CSD avait corrompu les accents → réparé en Ruby UTF-8.)*
    **Reste anglais/emoji repérés** dans le locale : `groupes_2` (👥), `nova_skills_2` (🤖), `bee_amp_terranova` (🌱),
    `bubbled_up` doublon ailleurs — à traiter.
  - **✅ Shell/sidebar** : `📨 Pings` (en-tête de section présent sur CHAQUE page via `_notifications_sidebar`)
    → « Pings » (cohérent avec les en-têtes voisins sans icône) ; en-têtes admin `groupes_2` (👥) + `nova_skills_2` (🤖)
    → texte. Vérif `find_emoji.ts` : ne reste que `✕` (dingbat fermeture, conservé) sur /adminland + /adminland/groups
    + /adminland/nova_skill_repos. **Laissé** : `bee_amp_terranova` (🌱 = signature email, brand). **Reporté** :
    `s_abonner_ical` (📅) → lot Schedule (icône `calendar` + seed d'un schedule pour vérifier).
  - **Note encodage** : beaucoup d'emoji sont des **escapes YAML `\U0001XXXX`** (26 rien que dans les locales) → compte réel **> 37**.
  - **Reste** (par écran, au fil du sweep) : `adminland/dashboard` (5), `vaults/show` (📁📄📎), `messages/show` (🗑️),
    `calendar/index`, `cards/show`, `pings/*`, `inboxes`/`inbox_forwards`, `documents/show`, `projects/index`,
    `_needle`, `people/show`, `nova_skill_repos`, + clés partagées `tg_suivi/tg_suivre` (🔔🔕), `tg_bookmark` (★☆), `s_abonner_ical` (📅).
- **G3 — grille d'outils** : la page projet liste les outils en **une colonne** (pas de
  drag & drop multi-colonnes). Backend `Tool#column/position` présent. → feature, pas polish.

## Findings infra (2026-06-25 soir)
- **Staging inexistant** : `new.terranova.semisto.org` ne résout pas (DNS). L'app Hatchbox staging +
  DNS reste à créer (SEQUENCING 0.1, accès Michael). → les push vont sur **GitHub `main`** (sûrs)
  mais **rien à déployer/vérifier** côté staging pour l'instant. Prod (ancienne app) répond.
- **Revue visuelle bloquée en cours de session** : le contexte a accumulé des captures > 2000 px
  (desktop ×2 = 2560 px de large, mobiles fullPage hauts) → l'API refuse toute **nouvelle** lecture
  d'image (limite many-image 2000 px). Reprise de la revue visuelle après compaction du contexte.
  Parade : capturer en **dsf:1, hauteur plafonnée**, et vérifier les swaps mécaniques (emoji→SVG)
  par **curl + grep HTML** (`<svg` présent, emoji absent) en attendant.

## Phase largeur — lot 1 (captures, harness-OK, revue visuelle en attente)
17 écrans capturés desktop+mobile, **tous 200, sans `translation missing` ni page d'erreur** :
adminland (dashboard/people/contacts/poles/api_tokens), people&team, palette, plan, reporting,
my-bar (tasks/events/bookmarks/timesheets), notes, drafts, activité, everything.
→ rendu OK confirmé ; **parité visuelle à revoir** une fois la lecture d'images rétablie.

## Matrice par écran
| Écran | Desktop | Mobile | Notes / preuve |
|-------|:------:|:------:|----------------|
| Hill Charts (todoset + composer + historique) | ✓ | ✓ | Déjà construit + FR-canon par pipeline nocturne. Doc G1 périmé. |
| Shell / header | ✓ | ⚠ | **Corrigé** : wordmark centré chevauchait la pastille hub sur mobile → masqué < sm. |
| Home (liste projets) | ✓ | ✓ | Cartes à bordure-pôle, My Bar, bell FAB. |
| Projet (dashboard outils) | ✓ | ▢ | On-brand ; voir G3 (grille) + emoji 🔔💬 (lot 2). |
| Message Board (vide) | ✓ | ▢ | Empty state propre. |
| Chat / Campfire | ✓ | ▢ | Composer + ligne, avatar. |
| Calendrier général | ✓ | ▢ | Parité Basecamp : sidebar projets, Moi/Tous, Évén./+tâches, Filtrer, S'abonner, grille mois. |
| Compte & réglages (G7) | ✓ | ▢ | Onglets Profil/Mot de passe/Langue/Préférences. |

## Restant à balayer (lots suivants)
Projet-mobile, Card Table (détail), Docs & Files (vault), Check-ins (questionnaire),
Schedule projet, Email Forwards (inbox + reader), Palette, Plan, Reporting, Adminland
(dashboard/people/contacts/poles/tokens/groups), People & Team, My Bar (tasks/events/
bookmarks/timesheets/notes/drafts), Activité, Everything, Recherche, Pings sidebar.

---

# Planto — frontend intégral pour les botanistes (CDO, 2026-07-06)

Passe produit + design sur le catalogue botanique, jouée sur les **vraies données**
(`terranova_2026_import` : 423 genres, 1 113 espèces, 766 variétés, 9 363 noms communs,
3 600 réfs, 2 030 photos, 400 silhouettes ActiveStorage). Branche `cdo/planto-frontend`.

## Journal des 6 gestes du botaniste (frictions trouvées → corrigées)

1. **Chercher** — 🔴 CASSÉ. `?q=pommier` renvoyait **500** sur les 3 tableurs :
   `LEFT JOIN common_names + DISTINCT + ORDER BY LOWER(latin_name)` viole une règle
   PostgreSQL (l'expression d'ordre doit figurer dans le SELECT d'un DISTINCT). Aucun
   test ne passait `q`. → scope `matching` réécrit en sous-requête (`id IN …`, plus de
   DISTINCT) ; les genres cherchent désormais aussi les noms vernaculaires annexes.
2. **Chercher, suite** — la recherche « instantanée » (débounce 300 ms) **rechargeait
   toute la page** et éjectait le curseur du champ à chaque frappe : inutilisable au
   clavier. → résultats (compteur + grille + pagination) isolés dans un **Turbo Frame**
   ciblé par la barre d'outils ; le focus reste dans le champ, l'URL avance, tri et
   pagination naviguent le frame, les liens de fiche s'échappent en `_top`.
3. **Corriger sans quitter sa liste** — l'édition inline « Google Sheet » était perçue
   « pas fonctionnelle » (retour Michael). Reproduction en vrai navigateur (Capybara) :
   la mécanique Turbo est **saine**. La casse vécue = **provisioning** — 0 grant `planto`
   sur 28 users dans la DB importée → tout le monde en lecture seule, pastille muette.
   → l'état lecture seule **explique** comment obtenir l'accès (Réglages du hub →
   Personnes) ; Échap annule une cellule ; 4 tests système STRICTS verrouillent le geste.
   ⚠️ **Besoin PM** : provisionner le grant `planto` aux botanistes après import (voir bas).
4. **Naviguer la taxonomie** — 🔴 `species#show` ne rendait **AUCUN template** (204 No
   Content) : cliquer une fiche tombait dans le vide. → **trois vraies fiches** créées
   (genre / espèce / variété), registre Projecto, drill-down genre→espèce→variété.
5. **Consulter photos & silhouettes** — les 2 030 photos (URLs externes Wikimedia/
   iNaturalist) et 400 silhouettes n'étaient exposées nulle part. → galerie sur la fiche,
   silhouette en hero, **fallback élégant** (une image externe morte s'efface au lieu de
   montrer une icône brisée — contrôleur `planto-photo`).
6. **Ajouter proprement** — 🔴 impossible : routes `index/show/update` seulement. →
   formulaires **new/create** genre / espèce / variété (courts, épicentre d'abord, niveau
   Basecamp) + ajout/retrait de **nom vernaculaire** en Turbo Stream sur la fiche. Écritures
   grant-gatées. CTA « Ajouter » en tête de tableur ; état vide qui propose la création.
7. **Trier / filtrer** — fonctionnait ; conservé, re-câblé dans le Turbo Frame (l'URL suit).

## Décisions de design
- **Fiche = registre Projecto**, pas le plum d'identité : titre **serif italique**
  `text-brand-700` (nom scientifique), sections à filet via `shared/_section_header`,
  données en `dl` aérées, ratings en pastilles, calendrier en **bandes 12 mois**.
- **Donnée d'import digérée sans jamais choquer** : jsonb string-encodé décodé, codes
  EN/FR mêlés humanisés, valeurs fréquentes traduites en FR (i18n), dimensions basculées
  **cm→m** au-delà du mètre, mois reconnus EN+FR.
- **Formulaires courts** (Getting Real) : on ne demande que l'épicentre à la création ;
  l'enrichissement se fait dans le tableur / la fiche.

## Bug de garde corrigé (transverse Planto)
Re-déclarer `before_action :require_planto_grant!` dans un contrôleur incluant `Griddable`
**écrasait** le `only:` du concern (Rails dédoublonne par symbole) → les cellules
n'étaient plus gardées. Gate unifié dans le concern (`new create cell update batch`),
verrouillé par le test « reader cannot edit a cell ».

## Besoins de niveau partagé (arbitrage PM — non touchés dans ce run)
- **Provisioning du grant `planto`** après import : décider qui, et l'exécuter (côté data /
  Réglages du hub). Sans ça, l'édition du catalogue est invisible à l'usage.
- **Form builder / partials de formulaire globaux** : les formulaires Planto sont propres
  mais faits main (labels + `.input`/`.select` à la main). Un helper `form_field` partagé
  (label + input + hint + erreur inline) éliminerait la répétition ici et ailleurs — je ne
  l'ai PAS créé (fichiers partagés hors périmètre). À arbitrer avec le run Academio.

---

# Passe CDO — Academio, tous les écrans (2026-07-06)

> Méthode : serveur local sur la **DB d'import réelle** (43 formations, 252 inscrits,
> 288 présences, 237 paiements), captures Capybara/Selenium desktop 1280 + mobile 390,
> audit contre les principes de `design-direction-basecamp.md`, corrections écran par
> écran sur `cdo/academio-design-pass`. La vraie donnée a révélé ce que les fixtures
> cachaient : les écrans « référentiels » explosent en volume réel.

## Constat transversal — LES FORMULAIRES SONT LE CHANTIER (retour direct Michael)
- Chaque vue improvise sa structure de champ : labels tantôt `text-xs text-loam-500`
  nus, tantôt CAPITALES espacées ; aucune erreur inline (tout passe par le flash) ;
  hints ad hoc ; suppressions en liens `text-loam-400 hover:text-red-500` improvisés.
  Le CSS a une belle base (`.input`, `.select`, `.btn`) mais **aucun vocabulaire de
  structure** — d'où l'impression « raw ».
- → **Fondation livrée** : `TnFormBuilder` (`tn_form_with`) + classes `.field`,
  `.field-label`, `.field-hint`, `.field-error`, `.field-check`, `.form-actions`,
  `.fieldset`, `.btn-danger` — labels chauds en bas-de-casse, erreurs inline sous le
  champ (aria-invalid + aria-describedby), un bouton primaire par formulaire.
  Documenté dans `design-direction-basecamp.md` § Formulaires, épinglé par
  `test/helpers/tn_form_builder_test.rb`. Appliqué à TOUT Academio.

## Audit écran par écran (vraie donnée)
| Écran | Écart au standard | Verdict |
|---|---|---|
| Activités (43 réelles) | Tri alphabétique qui mélange archives 2023 et saison 2026 ; carte = grosse tuile-initiale qui répète la couleur du bord (soupe de C/F/G) ; « 1 membre » partout (compte l'équipe, pas les inscrits) = bruit. | ⚠ corrigé : tuile ôtée, méta calmée |
| Fiche activité | **Épicentre inversé** : 1 400 px de formulaires d'admin avant Participants/Sessions (le vrai contenu). « Type & lieu » montre valeur + formulaire en double. Formulaires raw. | ⚠ corrigé : contenu d'abord, admin ensuite, formulaires système |
| Présences (matrice réelle 15×15) | Rien à redire — lisible, calme, la donnée respire. | ✓ |
| Retours de séance | 15 sessions sans retour = 15 gros encadrés pointillés « Pas encore de retour » empilés. Le label « Aucun retour » du header dit déjà tout. | ⚠ corrigé : encadré → ligne discrète |
| Planning | Le bloc congés **crie** : ~60 pastilles ambre individuelles (« 6 juil. », « 7 juil. »…) avant le contenu ; ambre = registre alerte pour une info calme ; année absente des jours (déc → jan ambigu sur données multi-années). | ⚠ corrigé : plages compressées (« 6 juil. – 23 août »), registre humus, année affichée |
| Packs (43 activités, 0 pack) | **Naufrage** : 43 cartes « Aucun pack » portant chacune un formulaire complet et un bouton primaire « Créer le pack » — 43 boutons primaires, page de 12 500 px. | ⚠ corrigé : sans-packs = ligne compacte + disclosure « Nouveau pack » |
| Reporting | Table correcte ; pastille de type mal alignée quand le nom passe sur 2 lignes. | ⚠ retouche mineure |
| Bilan financier | Tout « 0,00 € » est teinté (vert recettes / rouge dépenses) : la couleur doit porter de l'information, pas la colonne ; montants qui **cassent en 2 lignes** (« 26 246,59 / € »). | ⚠ corrigé : zéros muets loam, `whitespace-nowrap` |
| Lieux (27 réels) | 27 cartes avec formulaire d'édition ouvert en permanence = 27 boutons primaires « Enregistrer ». La fiche complète existe déjà : la liste doit LISTER. | ⚠ corrigé : liste calme, édition via la fiche |
| Types (13 réels) | Même maladie : 13 formulaires ouverts ; le select couleur affiche des hex bruts (#6B7280) — UI de programmeur. | ⚠ corrigé : liste calme + noms de couleurs FR, édition via le gabarit |
| Congés (114 réels) | 114 cartes d'une ligne (8 450 px), la plus lointaine (jan 2027) EN PREMIER, formulaire d'ajout au fond du puits. | ⚠ corrigé : groupé par mois, à-venir d'abord, ajout en tête |
| Idées (vide) | État vide déjà chaleureux ; formulaire raw. | ⚠ formulaire système |
| Fiches d'édition (lieu/type/idée) | Pas d'eyebrow d'identité de lentille ; formulaires raw (labels CAPITALES, pas d'erreur inline). | ⚠ corrigé : formulaires système |

## Décisions notables
- **Un bouton primaire par écran** rétabli partout (listes référentiels = zéro).
- Les libellés restent le FR canon du design — aucune clé i18n de titre/onglet touchée ;
  ajouts uniquement (`inscrits_count`, hints, « À venir »/« Jours passés » en defaults).
- Aucun `data-testid` supprimé (`location-name`/`type-name` déplacés sur le champ
  équivalent de la fiche) ; aucun changement de comportement métier ni de schéma.
- **Cartes d'activités → compteur d'inscrits** (une requête groupée, même définition
  que le reporting) : le « 1 membre » partout était le pire bruit de la lentille.
- Bugs silencieux corrigés au passage : `--color-danger-600` manquait au nuancier
  (utilisé en vues → utilitaire non généré) ; `text-prune-500` inexistant (étoiles
  des retours sans couleur) → or humus ; descriptions legacy avec HTML brut →
  `strip_tags` ; débordement horizontal mobile de la fiche activité (enfants de
  grille sans `min-w-0`).
- Ce qui n'est PAS touché : le tri alphabétique des activités (proposition à
  trancher : « à venir d'abord, archives ensuite » — c'est un choix métier) ; la
  matrice de présences (déjà juste) ; les contrôleurs (sauf la requête de compteur).

## Vérification (2026-07-06)
- `bin/rails test` : **1166 runs, 5354 assertions, 0 failure** (complet, après passe).
- Nouveau test : `test/helpers/tn_form_builder_test.rb` épingle la structure du
  système de formulaires (4 tests).
- Captures **vraie donnée** (import) : `docs/screenshots/academio/` — 12 écrans
  desktop 1280 + mobile 390 pour activités/fiche/planning.
- Hauteurs de page (desktop, vraie donnée) : packs 12 505 → 2 972 px · congés
  8 453 → 1 319 px · lieux 5 194 → 2 339 px · types 2 744 → 1 346 px · retours
  2 283 → 1 830 px (formulaire système plus généreux, encadrés vides supprimés).
