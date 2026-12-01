# Parité Design ↔ Backend — worklist de la boucle

> Source UI : Claude Design **« Prototype Terranova Hill Charts »** (`b6e2e027-…`, fichier `Projet Terranova.dc.html`), design-system **Semisto** (plum `#5b5781`, pôles, fruits ; Lato (Instrument Sans jusqu'au 2026-10-05) / Major Mono — la serif EB Garamond a été retirée par #878, 2026-08-25).
> Source backend : `terranova-2026` (Rails 8.1, spine Recording, ~155 modèles / 85 controllers — **~90 % des outils déjà live**).
> Méthode : boucle par feature. Pour chaque feature → (1) backend manquant construit, (2) UI alignée sur le design, (3) **vérif**, (4) **passe Directrice Artistique** (`sg-directrice-artistique`), (5) commit. Gate SEQUENCING : une feature `[x]` seulement après vérif + DA.

## Composants partagés du design — RÉUTILISER, ne pas réinventer (maj 2026-06-25)

Briques communes construites pendant le reskin « shell-first ». Tout nouvel écran (boucle **et** pipeline nocturne) DOIT s'appuyer dessus :

- **Avatar utilisateur** → `render "shared/avatar", user: <User>, size: "h-8 w-8 text-xs"` (helpers `avatar_bg` / `avatar_initial`, couleur déterministe par user). **Ne pas** recoder une pastille d'initiales ad-hoc.
- **Panneau de page** : le contenu authentifié est **déjà enveloppé** par le layout dans le panneau blanc signature (bordure-pôle + ombre `shadow-panel` + padding). **Ne pas** re-wrapper un écran dans un 2ᵉ panneau ; pour colorer la bordure au pôle du projet : `content_for(:pole_color) { pole_hex(@project.kind) }`.
- **FR canon** : libellés en **français d'après le design** (cf. `CLAUDE.md` § « Design = source FR canonique »), jamais l'anglais Basecamp verbatim.
- **Icônes** : `nav_icon("<clé>", size:)` (SVG inline, pas d'emoji).
- **Ligne de notification (sidebar Hey! + page Hey!)** → `render "shared/notification_item", n: <Notification>, unread: <bool>` — écrite **une fois**, rendue au chargement, par la diffusion Turbo et par les réponses `turbo_stream`. Deux décisions y sont figées (#1274, ISC-1347→1356) : **« le type avant l'acteur »** (Michael, 2026-09-17) — la ligne s'ouvre sur la **tuile de famille** (`NotificationsHelper::GLYPHES`, teinte + glyphe) et l'avatar de l'acteur devient un badge qui la chevauche ; et **« marquer lue au survol »** (parité art. 1150, « hover → click X ») — le ✕ vit **sur** la ligne, le ••• ne garde que « marquer comme non lue », les quatre presets de remontée et « couper les notifications ». Aucune action de la sidebar ne recharge la page.

## Écrans du design (inventaire)
Shell (top bar, panel, breadcrumb, **Accueil** haut-gauche, **Terranova** jump menu, **santé/needle** dropdown), Home (grille d'outils **drag & drop**), My Bar (compte, mes événements, mes tâches, à faire aujourd'hui, bookmarks, notes, timesheet), Sidebar **Pings**.
Outils : Message Board, **To-dos + Hill Chart (+ historique)**, Card Table (détail carte, on-hold, watch/collapse/couleur, drag), Plan (design), Docs & Files (reader + browser), Chat/Campfire (composer, files overlay, **chatbots overlay**), Check-ins (answers feed + questions), Email Forwards (reader + list), Palette, Participants/Academy.
Calendar (month + agenda, settings drawer, **new event / event detail / subscribe** modals).
Settings perso (profil, connexion, notifications, préférences/**densité**), People & Team (invite, liste, groupes).

## Backlog ordonné (gaps réels)

> **MAJ 2026-06-26 — ce backlog est largement périmé.** Le sweep de vérif (2026-06-25/26) a constaté que **la quasi-totalité des outils sont déjà construits ET stylés** (livrés par le pipeline nocturne) ; les « Manque » ci-dessous ne reflètent plus l'état réel. **Statut vivant du sweep + reste à faire : [`docs/design-sweep-log.md`](design-sweep-log.md).** Le sweep s'est recentré sur une **vérif par écran** (Playwright desktop+mobile) + un **nettoyage systématique emoji→`nav_icon` SVG** (règle « pas d'emoji ») + correction de **bugs i18n** (anglais résiduel dans le locale FR). Déploiement : push `main` → **prod `app.semisto.org`** (502 à diagnostiquer au 2026-06-26).

### A — Novautés / UI riche (backend en place, design ajoute interactions)
- [x] **G1 — Hill Charts** (CENTRE, namesake) — ✅ **déjà construit + stylé FR-canon** (vérifié Playwright 2026-06-25) : `tracked_on_hill`, snapshots/historique daté, flow *Mettre à jour* (note + notifier), dots draggables, libellés **Montée/Descente**. *(Le « Manque » d'origine était périmé.)*
- [ ] **G2 — Card Table détail** — vue carte (colonne/move, assignés, échéance, notes, sous-tâches, thread + réactions), zone **On hold**, watch/collapse/couleur de colonne, drag cartes. Backend supporte la plupart → upgrade UI.
- [ ] **G3 — Grille d'outils drag & drop** (page projet) — **gap confirmé 2026-06-25** : les outils s'affichent en **liste 1 colonne**, pas de drag & drop multi-colonnes (backend `Tool#column/position` prêt).
- [~] **G4 — Needle / Santé projet** — dropdown **« Santé »** présent sur la page projet (observé 2026-06-25 ; valeurs/note à confirmer en revue visuelle).

### B — Gaps backend (UI dans le design, backend manquant/partiel)
- [ ] **G5 — Email Forwards** — backend **stubé** (pas d'ingestion). Design : reader + list. Action Mailbox → `InboxForward` + vues.
- [ ] **G6 — Check-ins automation** — backend **partiel** (`due?`, pas de scheduler). Design : answers feed + questions list. Job planifié + UI.
- [~] **G7 — Settings perso** — écrans construits (onglets **Profil / Mot de passe / Langue / Préférences**, observé 2026-06-25) ; densité/accent à confirmer en revue visuelle.
- [ ] **G8 — People & Team** — panneau d'invitation + liste + **groupes**. Backend people/groups → écrans.
- [ ] **G9 — Chatbots overlay** (Chat) — sélecteur Nova/bots dans le Campfire.

### C — Calendrier (modales)
- [ ] **G10 — Modales calendrier** — *new event* / *event detail* / *subscribe* (iCal). Backend calendrier live → modales.

> Mise à jour vivante : cocher au fur et à mesure, statut détaillé dans les commits.
