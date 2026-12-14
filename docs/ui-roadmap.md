# Roadmap UI/UX — Terranova (PM, 2026-07-06)

> **Historique, ne fait plus foi pour la v2 (2026-12-13).** Ce document date de l'interface v1 Hotwire et prend pour méthode les passes du CDO Basecamp, qui n'est plus la position produit (voir [`PRODUCT.md`](../PRODUCT.md) et [`design-direction-basecamp.md`](design-direction-basecamp.md)).

> Objectif : chaque app commencée offre une UI/UX que l'équipe trouve attractive et utile AU QUOTIDIEN.
> Méthode : passes design/produit par le CDO Basecamp (agent `basecamp-cdo`), un worktree + une PR vérifiée (Playwright, captures, tests verts) par app. Les données réelles importées (DB de build) servent de juge de paix visuel.

## En cours

| # | App | Périmètre | Statut |
|---|---|---|---|
| 1 | **Academio** | passe design complète, tous les écrans (11 sections) + **SYSTÈME DE FORMULAIRES partagé** (feedback Michael 2026-07-06 : « beaucoup de formulaires raw » — form builder/partials tokens Humus & Prune, documenté pour toutes les apps) | ✅ livré — **PR #243 en revue Michael** (TnFormBuilder + 12 écrans, 1166 tests verts) |
| 2 | **Planto** | frontend intégral : 6 gestes botaniste sans friction sur 1 113 espèces réelles + **PRIORITÉ 1 : réparer l'édition grid « Google Sheet »** (feedback Michael : non fonctionnelle — repro navigateur réel + test système de bout en bout) | ✅ livré — **PR #242 en revue Michael** (grid réparé + fiches + recherche, 1174 tests verts) |

## À venir (ordre PM)

| # | App / surface | Pourquoi cet ordre | Périmètre pressenti |
|---|---|---|---|
| 3 | **Transversaux quotidiens** : home hub, Ma journée (my_tasks, my_timesheets), activité, « Tout », calendrier, recherche | La porte d'entrée de CHAQUE journée de CHAQUE membre — petit périmètre (1-2 vues chacun), énorme qualité perçue | cohérence, densité, états vides, vitesse perçue |
| 4 | **Projecto (spine)** : projects (11 vues) + outils (messages, todos, docs/vaults, schedule, campfire, card tables, check-ins) | La plus grande surface — MAIS épinglée par les tests de parité et le backlog #183/#17/#19 : la passe design doit se coordonner avec la parité, pas la doubler | après merge Academio (partials partagés), en s'appuyant sur les issues de parité existantes |
| 5 | **Contacto** | 2 vues seulement pour 717 contacts réels — quick win | liste dense + fiche + fusion doublons |
| 6 | **Administratio** | déjà récent (#223-230, finitions faites) — polish final | grand livre, rapprochement, comptoir quand il naîtra |

## Hors périmètre (« pas commencées »)
Conceptio (home seul), In Situ, Pépinière, comptoir, Gouvernance — leurs UI naîtront avec leurs phases.

## Règles de coordination
- Un seul run CDO à la fois peut toucher `app/views/shared/*`, helpers globaux, tokens — les autres runs les ont en INTERDIT et remontent leurs besoins au PM.
- `docs/design-sweep-log.md` = journal append-only partagé (conflits résolus au merge, trivial).
- Chaque PR : captures desktop (+ mobile écrans clés) dans `docs/screenshots/<app>/`, tests verts, libellés FR du canon.

## Audit exhaustif (2026-07-06 soir — PR #244)

47 surfaces hors Academio/Planto · **74 problèmes : 8 bloquants, 26 majeurs, 40 mineurs** · 5 pages orphelines/routes mortes · détail : `docs/ui-audit-2026-07.md` + 128 captures. **10 issues nocturnes `agent:ready` en cours de création** depuis les findings (card table, fusion contacts, chatbots, anglais résiduel, registre d'en-tête, vault download, archivés, formulaires raw hors-Academio [prérequis #243], formats FR, avatars+pagination Contacto). Préversion intégrée main+#242+#243 : port 3999 local.
