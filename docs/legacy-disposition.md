# Matrice de disposition — modèles legacy (`~/code/terranova`)

> **But (SEQUENCING Phase 10.1, ISC-250)** : au cutover, **CHAQUE** modèle legacy porte UNE disposition datée. **Gate : zéro modèle legacy sans disposition** — vérifié mécaniquement par `bin/rails legacy:disposition_gate` (`lib/legacy_disposition_gate.rb`, testé `test/lib/legacy/disposition_gate_test.rb`).
> **Périmètre** : **158 modèles** (`app/models/**/*.rb` de l'ancienne app, hors `concerns/` et `application_record`). Volumes réels au snapshot prod 2026-07-06 → [`LegacyVolumes-2026-07-06.md`](LegacyVolumes-2026-07-06.md). Importeurs 2026 audités dans `app/lib/legacy/`.
> **Statuts (4)** :
> - **migré ✓ (#PR)** — importeur livré ET testé (prouvé sur fixtures ; exécution réelle = Phase 10.3 cutover).
> - **migré-planifié (phase X)** — importeur à écrire, phase identifiée.
> - **archive-gel** — conservé en lecture seule dans l'ancienne app, aucune reprise 2026.
> - **abandonné** — donnée morte / régénérée / no-op (0 ligne), assumée perdue.

## ⚖️ Décision Michael — 2026-07-08 (à consigner en tête)

**Conceptio et In Situ sont des PROTOTYPES.** Tout le domaine legacy `design/*` (analyses de site, échantillons de sol, interventions, visites de suivi, annotations, palettes/plans liés) **et** les chantiers/plantations réalisées (`location`, `location/zone`, `plant_record` racine) sont **archive-gel / différés** : **AUCUN modèle 2026 pour le moment**, **non bloquant** pour la migration. Les importeurs `conceptio/*` déjà écrits (tests présents) sont **gelés** — code conservé, non exécuté au cutover. Une reprise structurée reste possible depuis le dump 2026-07-06.

---

## 📊 Récapitulatif chiffré

**158 modèles : 73 migré ✓ · 11 migré-planifié · 44 archive-gel · 30 abandonné.** *(M.4, 2026-07-08 : +3 migré ✓ · −3 migré-planifié — comptoir 8.3b livré, cf. changelog en bas.)*

| Statut | N | Détail |
|---|---:|---|
| **migré ✓** | 70 | Contacts/Members (4) · Academy (14) · Planto botanique (8) · Nurserio sites/contenants/lots/commandes (5) · finances de base + notes de frais + banque (9) · Knowledge topics/sections (2) · Stratégie aplatie en Docs (11) · Structurel cercles/pôles/tâches/agenda/albums/idées (14) · **M.3 : academy idea_note (1) · bank_connection→CashAccount (1) · timesheet_service_type dénormalisé (1)** |
| **migré-planifié** | 11 | Semos wallet (1, ph. 9.2) · finances restantes billing_config/bank_matching_rule (2, ph. 8.4) · organization émettrice (1, ph. 8.4, contenu consigné) · pépinière + plant/nursery_stock (7, ph. 7d — **0 ligne, no-op**) |
| **archive-gel** | 44 | Design `design/*` prototype (27, décision 2026-07-08) · In Situ chantiers (3, décision 2026-07-08) · palettes catalogue (2) · Notion (3) · knowledge révisions/éditeurs/bookmarks/commentaires (4) · academy setting (1) · credential/comment/chat_message vides (3) · **bucket_transaction budget/projet (1, M.3)** |
| **abandonné** | 30 | Shape-Up (8) · flux régénérés activity/notif/subscription/reaction/mention (5) · Semos ledger 0-ligne (3) · IA régénérable + activité plant (4) · economic_* + lab_* 0-ligne (4) · marketplace/post_it/shop-sans-table (3) · event_attendee/action_item/hill_chart 0-ligne (3) |

## 🚧 TROUS BLOQUANTS pour le cutover (migré-planifié avec données réelles)

Les importeurs suivants restent **à écrire** et portent des **données non nulles** — ils bloquent le cutover tant qu'ils ne sont pas livrés+testés :

| Modèle(s) | Table(s) | Lignes | Phase | Enjeu |
|---|---|---:|---|---|
| `shop/product` · `shop/sale` · `shop/sale_item` | shop_products / shop_sales / shop_sale_items | 23 / 64 / 64 | migré ✓ (M.4) | module comptoir → revenus + caisse |
| `wallet` | wallets | 29 | 9.2 | ledger Semos + gouvernance d'émission (décision ouverte) |

> **M.3 (2026-07-08) — 6 trous « décision-libres » soldés** (ne bloquent plus) : `academy/idea_note` (64 → importeur livré, migré ✓) · `bank_connection` (5 → déjà migré via CashAccountImporter, migré ✓) · `timesheet_service_type` (25 → dénormalisé dans `Timesheet.phase`, migré ✓) · `bucket_transaction` (29 → budget/projet sans cible v1, archive-gel) · `billing_config` (1 → contenu consigné + déjà dans `hubs.settings`, migré-planifié 8.4) · `organization` (2 → contenu consigné, migré-planifié 8.4). Restent bloquants : **shop (comptoir 8.3b)** et **wallet (gouvernance Semos 9.2)** — hors périmètre M.3 (build dédié / décision Michael).

**Non bloquants** (planifiés mais **0 ligne** au snapshot → no-op) : `nursery/mother_plant`, `nursery/transfer`, `nursery/team_member`, `nursery/schedule_slot`, `nursery/timesheet_entry`, `nursery/documentation_entry`, `plant/nursery_stock`, `bank_matching_rule`.

> ⚠️ **Gate delta** (rappel LegacyVolumes) : un volume 0 au 2026-07-06 est un fait instantané. Au delta final, re-compter vs baseline ; toute table passée de 0 → N **ré-ouvre sa disposition** avant la copie.

---

## Identité · contacts · membres — Phase 6 (Contacto)

| Modèle | Table | Lignes | Disposition | Justification | Réf. |
|---|---|---:|---|---|---|
| `contact` | contacts | 720 | migré ✓ | Contact CRM, fusion par email + orgs depuis self-FK | #153 |
| `contact_tag` | contact_tags | 26 | migré ✓ | étiquettes contacts reprises telles quelles | #153 |
| `member` | members | 31 | migré ✓ | Member + MemberEnrollment, fusion par email | #154 |
| `member_role` | member_roles | 15 | migré ✓ | rôle hub + InterfaceGrants ; rôles obsolètes non mappés | #154 |
| `organization` | organizations | 2 | migré-planifié (8.4, contenu consigné) | entités émettrices de factures (iban/vat/n° d'entreprise) — PAS le CRM, PAS de modèle 2026 ; contenu consigné ci-dessous pour la couche facturation 8.4 | — |
| `credential` | credentials | 0 | archive-gel | identifiants chiffrés partagés, gérés hors app ; 0 ligne | — |
| `lab` | labs | 0 | abandonné | ancêtre mono-lab ; le Hub cible existe déjà ; 0 ligne | — |
| `lab_membership` | lab_memberships | 0 | abandonné | adhésions dérivées de members+roles ; 0 ligne | — |

## Academy — Phase 6b (Academio, parité complète)

| Modèle | Table | Lignes | Disposition | Justification | Réf. |
|---|---|---:|---|---|---|
| `academy/training` | academy_trainings | 74 | migré ✓ | formation → projet `kind: academy` + couche Academio | #159 |
| `academy/training_session` | academy_training_sessions | 98 | migré ✓ | séance → ScheduleEntry, chaînée LegacyRef | #159 |
| `academy/training_registration` | academy_training_registrations | 302 | migré ✓ | inscription → Participant, fusion email contact | #159 |
| `academy/training_attendance` | academy_training_attendances | 297 | migré ✓ | présences → Attendance (matrice Turbo) | #159 |
| `academy/participant_category` | academy_participant_categories | 76 | migré ✓ | catégories/tarifs → Category | #159 |
| `academy/registration_item` | academy_registration_items | 283 | migré ✓ | lignes d'inscription → finances Academio | #186 |
| `academy/registration_pack` | academy_registration_packs | 0 | migré ✓ | pack acheté par participant, prix figé | #186 |
| `academy/training_pack` | academy_training_packs | 2 | migré ✓ | pack catalogue par activité | #186 |
| `academy/training_pack_item` | academy_training_pack_items | 4 | migré ✓ | contenu de pack (pack↔catégorie) | #186 |
| `academy/training_location` | academy_training_locations | 54 | migré ✓ | lieux enrichis (capacité/géoloc) | #163 |
| `academy/training_type` | academy_training_types | 14 | migré ✓ | types d'activité + templates | #163 |
| `academy/training_document` | academy_training_documents | 59 | migré ✓ | docs → Docs du projet, partage membre ON (ISC-229) | #159 |
| `academy/session_feedback` | academy_session_feedbacks | 0 | migré ✓ | feedback recordable de l'activité | #171 |
| `academy/holiday` | academy_holidays | 114 | migré ✓ | congés/vacances → planning Academio | #172 |
| `academy/idea_note` | academy_idea_notes | 64 | migré ✓ | backlog → IdeaNote (hub-scopé) ; `Legacy::Academy::IdeaNoteImporter` livré+testé (M.3, 2026-07-08) ; scories Notion non reprises | #217 |
| `academy/setting` | academy_settings | 1 | archive-gel | config globale legacy ; re-paramétré à neuf ; 1 ligne | — |

## Botanique — Phase 7 (Planto, catalogue global)

| Modèle | Table | Lignes | Disposition | Justification | Réf. |
|---|---|---:|---|---|---|
| `plant/genus` | plant_genera | 423 | migré ✓ | genre botanique global, sans hub | #190 |
| `plant/species` | plant_species | 1113 | migré ✓ | espèce (62 champs legacy) → catalogue Planto | #190 |
| `plant/variety` | plant_varieties | 766 | migré ✓ | variété → catalogue Planto | #190 |
| `plant/common_name` | plant_common_names | 9363 | migré ✓ | annexe polymorphe, chaînée LegacyRef | #205 |
| `plant/reference` | plant_references | 3600 | migré ✓ | annexe polymorphe (sources) | #205 |
| `plant/photo` | plant_photos | 2030 | migré ✓ | annexe polymorphe (blobs ré-attachés) | #205 |
| `plant/note` | plant_notes | 1 | migré ✓ | annexe polymorphe (note botanique) | #205 |
| `plant/contributor` | plant_contributors | 1 | migré ✓ | annexe polymorphe (contributeur) | #205 |
| `plant/activity_item` | plant_activity_items | 2770 | abandonné | flux d'activité du catalogue, régénéré par Event | — |
| `plant/ai_summary` | plant_ai_summaries | 1 | abandonné | cache de résumés IA régénérable | — |
| `plant/illustration_job` | plant_illustration_jobs | 821 | abandonné | suivi de jobs IA ; images vivent dans plant/photo | — |
| `plant/location` | plant_locations | 0 | abandonné | localisation botanique ; 0 ligne | — |
| `plant/nursery_stock` | plant_nursery_stocks | 0 | migré-planifié (7d) | stock pépinière par variété ; 0 ligne, no-op | — |
| `plant/palette` | plant_palettes | 6 | archive-gel | palette catalogue → Conceptio différé (décision 2026-07-08) | — |
| `plant/palette_item` | plant_palette_items | 21 | archive-gel | items de palette catalogue → Conceptio différé | — |

## Design — `design/*` : PROTOTYPE, archive-gel (décision Michael 2026-07-08)

> Importeurs `conceptio/*` écrits + testés mais **gelés** : aucun modèle 2026, non bloquant. Volumes conservés pour reprise éventuelle.

| Modèle | Table | Lignes | Disposition | Justification | Réf. |
|---|---|---:|---|---|---|
| `design/project` | design_projects | 49 | archive-gel | projet de design ; prototype Conceptio différé | 2026-07-08 |
| `design/project_client` | design_project_clients | 6 | archive-gel | client du projet ; prototype différé | 2026-07-08 |
| `design/team_member` | design_team_members | 26 | archive-gel | équipe du design ; prototype différé | 2026-07-08 |
| `design/project_meeting` | design_project_meetings | 2 | archive-gel | réunions ; prototype différé | 2026-07-08 |
| `design/project_document` | design_project_documents | 45 | archive-gel | documents projet ; prototype différé | 2026-07-08 |
| `design/media_item` | design_media_items | 0 | archive-gel | médias projet ; prototype différé ; 0 ligne | 2026-07-08 |
| `design/project_palette` | design_project_palettes | 37 | archive-gel | palette du projet ; prototype différé | 2026-07-08 |
| `design/project_palette_item` | design_project_palette_items | 610 | archive-gel | items de palette projet ; prototype différé | 2026-07-08 |
| `design/planting_plan` | design_planting_plans | 35 | archive-gel | plan de plantation ; prototype différé | 2026-07-08 |
| `design/plant_marker` | design_plant_markers | 11 | archive-gel | marqueurs de plan ; prototype différé | 2026-07-08 |
| `design/plant_record` | design_plant_records | 0 | archive-gel | plante du design ; prototype différé ; 0 ligne | 2026-07-08 |
| `design/project_template` | design_project_templates | 0 | archive-gel | templates de projet ; prototype différé ; 0 ligne | 2026-07-08 |
| `design/project_timesheet` | design_project_timesheets | 711 | archive-gel | heures sur design ; prototype différé | 2026-07-08 |
| `design/client_contribution` | design_client_contributions | 35 | archive-gel | apports du client ; prototype différé | 2026-07-08 |
| `design/calendar` | design_calendars | 70 | archive-gel | calendriers récolte/maintenance ; prototype différé | 2026-07-08 |
| `design/methodology` | design_methodologies | 0 | archive-gel | arbre méthodo ; prototype différé ; 0 ligne | 2026-07-08 |
| `design/methodology_item` | design_methodology_items | 4 | archive-gel | état to-do d'un projet ; prototype différé | 2026-07-08 |
| `design/site_analysis` | design_site_analyses | 0 | archive-gel | analyse de site ; prototype différé ; 0 ligne | 2026-07-08 |
| `design/analysis_section` | design_analysis_sections | 0 | archive-gel | section d'analyse ; prototype différé ; 0 ligne | 2026-07-08 |
| `design/soil_sample` | design_soil_samples | 0 | archive-gel | échantillon de sol ; prototype différé ; 0 ligne | 2026-07-08 |
| `design/observation_note` | design_observation_notes | 0 | archive-gel | note d'observation ; prototype différé ; 0 ligne | 2026-07-08 |
| `design/annotation` | design_annotations | 0 | archive-gel | annotation ; prototype différé ; 0 ligne | 2026-07-08 |
| `design/interview` | design_interviews | 0 | archive-gel | interview client ; prototype différé ; 0 ligne | 2026-07-08 |
| `design/intervention` | design_interventions | 0 | archive-gel | intervention terrain (In Situ) ; prototype différé ; 0 ligne | 2026-07-08 |
| `design/follow_up_visit` | design_follow_up_visits | 0 | archive-gel | visite de suivi (In Situ) ; prototype différé ; 0 ligne | 2026-07-08 |
| `design/quote` | design_quotes | 24 | archive-gel | devis ; pas de devis en v1 ; prototype différé | 2026-07-08 |
| `design/quote_line` | design_quote_lines | 7 | archive-gel | lignes de devis ; prototype différé | 2026-07-08 |

## In Situ — chantiers / plantations réalisées : archive-gel (décision Michael 2026-07-08)

| Modèle | Table | Lignes | Disposition | Justification | Réf. |
|---|---|---:|---|---|---|
| `location` | locations | 53 | archive-gel | lieu physique ; In Situ prototype différé | 2026-07-08 |
| `location/zone` | location_zones | 121 | archive-gel | zones d'un lieu ; In Situ prototype différé | 2026-07-08 |
| `plant_record` | plant_records | 1696 | archive-gel | plante située (inventaire du planté) ; In Situ différé | 2026-07-08 |

## Pépinière — Phase 7d (Nurserio, app dédiée)

| Modèle | Table | Lignes | Disposition | Justification | Réf. |
|---|---|---:|---|---|---|
| `nursery/nursery` | nursery_nurseries | 5 | migré ✓ | site de pépinière (FK Planto) | #295 |
| `nursery/container` | nursery_containers | 12 | migré ✓ | contenants → domaine pépinière | #295 |
| `nursery/stock_batch` | nursery_stock_batches | 1386 | migré ✓ | lots de stock, garde de commande | #295 |
| `nursery/order` | nursery_orders | 1 | migré ✓ | commandes gardées + emails | #295 |
| `nursery/order_line` | nursery_order_lines | 2 | migré ✓ | lignes de commande | #295 |
| `nursery/mother_plant` | nursery_mother_plants | 0 | migré-planifié (7d) | plants-mères ; importeur à écrire ; 0 ligne, no-op | — |
| `nursery/transfer` | nursery_transfers | 0 | migré-planifié (7d) | transferts ; importeur à écrire ; 0 ligne, no-op | — |
| `nursery/team_member` | nursery_team_members | 0 | migré-planifié (7d) | équipe → ProjectMembership ; 0 ligne, no-op | — |
| `nursery/schedule_slot` | nursery_schedule_slots | 0 | migré-planifié (7d) | créneaux ; importeur à écrire ; 0 ligne, no-op | — |
| `nursery/timesheet_entry` | nursery_timesheet_entries | 0 | migré-planifié (7d) | heures → Timesheet ; 0 ligne, no-op | — |
| `nursery/documentation_entry` | nursery_documentation_entries | 0 | migré-planifié (7d) | documentation ; importeur à écrire ; 0 ligne, no-op | — |

## Finances — Phase 8 (Administratio)

| Modèle | Table | Lignes | Disposition | Justification | Réf. |
|---|---|---:|---|---|---|
| `expense` | expenses | 521 | migré ✓ | dépense HT/TVA/TTC + justificatif | #225 |
| `expense_category` | expense_categories | 38 | migré ✓ | catégorie de dépense, référentiel repris | #225 |
| `expense_note` | expense_notes | 3 | migré ✓ | note de frais → Administratio | b1f76eb |
| `expense_note_line` | expense_note_lines | 3 | migré ✓ | lignes de note de frais | b1f76eb |
| `expense_project_allocation` | expense_project_allocations | 69 | migré ✓ | ventilation dépense par projet | b1f76eb |
| `revenue` | revenues | 238 | migré ✓ | recette (miroir dépense, crédit caisse) | #226 |
| `bank_transaction` | bank_transactions | 1263 | migré ✓ | grand livre bancaire | b1f76eb |
| `bank_reconciliation` | bank_reconciliations | 427 | migré ✓ | rapprochement bancaire | b1f76eb |
| `timesheet` | timesheets | 1094 | migré ✓ | feuilles d'heures → Timesheet | 8d65891 |
| `bank_connection` | bank_connections | 5 | migré ✓ | compte (bank_name/iban/provider→kind) → CashAccount via `CashAccountImporter` (étape 8) ; facette sync/secrets = **0 donnée au snapshot** (provider IDs NULL), service reconfiguré à la main au cutover | b1f76eb |
| `bank_matching_rule` | bank_matching_rules | 0 | migré-planifié (8.4) | règles de rapprochement ; 0 ligne, no-op | — |
| `billing_config` | billing_config | 1 | migré-planifié (8.4, contenu consigné) | contenu déjà miroité dans `hubs.settings["legacy_billing"]` (`AdministratioImporter#apply_billing_config`) ; couche facturation dédiée (numérotation ISC-223) = 8.4. **Contenu : `hourly_rate` 60,00 € · `asbl_support_rate` 0,15 (15 %)** | b1f76eb |
| `bucket_transaction` | bucket_transactions | 29 | archive-gel | budget crédit/débit **par projet** — pas de cible v1 (≠ `Transaction`, qui est le grand livre de **trésorerie**) ; 22/29 pointent `Design::Project` (gelé), 8/29 `Academy::Training` (finances déjà migrées via Payment/Expense/Revenue) | 2026-07-08 |
| `timesheet_service_type` | timesheet_service_types | 25 | migré ✓ | référentiel **dénormalisé** dans `Timesheet.phase` (via `service_type_label` pré-joint par `StructurelExtractor`) — patron `expense_category`, pas de table cible | 8d65891 |
| `economic_input` | economic_inputs | 0 | abandonné | entrée économique ; 0 ligne | — |
| `economic_output` | economic_outputs | 0 | abandonné | sortie économique ; 0 ligne | — |

## Boutique — Phase 8.3b (module comptoir d'Administratio)

| Modèle | Table | Lignes | Disposition | Justification | Réf. |
|---|---|---:|---|---|---|
| `shop/product` | shop_products | 23 | migré ✓ (M.4) | produits (prix TTC, TVA, stock) → `Shop::Product` (`Legacy::Shop::ProductImporter`) | — |
| `shop/sale` | shop_sales | 64 | migré ✓ (M.4) | ventes → `Shop::Sale` ; finalisation → recette(s) + caisse (`Legacy::Shop::SaleImporter`) | — |
| `shop/sale_item` | shop_sale_items | 64 | migré ✓ (M.4) | lignes de vente → `Shop::SaleItem` (snapshot produit) | — |
| `shop` | (aucune table) | — | abandonné | module code sans table, aucune donnée | — |
| `marketplace_listing` | marketplace_listings | 2 | abandonné | marketplace hors-périmètre v1 | — |

## Semos — Phase 9 (ledger)

| Modèle | Table | Lignes | Disposition | Justification | Réf. |
|---|---|---:|---|---|---|
| `wallet` | wallets | 29 | migré-planifié (9.2) | 29 wallets à solde 0 ; seed après gouvernance d'émission | — |
| `semos_transaction` | semos_transactions | 0 | abandonné | ledger reconstruit à neuf sous gouvernance 9.2 ; 0 ligne | — |
| `semos_emission` | semos_emissions | 0 | abandonné | émissions reconstruites à neuf ; 0 ligne | — |
| `semos_rate` | semos_rates | 0 | abandonné | taux créés à neuf ; 0 ligne | — |

## Knowledge — Phase 10 lot B (Docs & Files d'un projet HQ, ≠ Notion)

| Modèle | Table | Lignes | Disposition | Justification | Réf. |
|---|---|---:|---|---|---|
| `knowledge_topic` | knowledge_topics | 198 | migré ✓ | articles → Documents du projet archive HQ | 850ae07 |
| `knowledge_section` | knowledge_sections | 1 | migré ✓ | sections → dossiers (Vault) | 850ae07 |
| `knowledge_topic_revision` | knowledge_topic_revisions | 1 | archive-gel | révisions non reprises (perte actée) ; archive | — |
| `knowledge_topic_editor` | knowledge_topic_editors | 1 | archive-gel | co-éditeurs non repris ; archive | — |
| `knowledge_bookmark` | knowledge_bookmarks | 1 | archive-gel | bookmarks non repris ; archive | — |
| `knowledge_comment` | knowledge_comments | 0 | archive-gel | commentaires ; 0 ligne ; archive | — |

## Stratégie & gouvernance — Phase 10 (Q4 : archive aplatie dans Docs)

| Modèle | Table | Lignes | Disposition | Justification | Réf. |
|---|---|---:|---|---|---|
| `strategy/proposal` | strategy_proposals | 10 | migré ✓ | proposition → Document aplati (vault archive HQ) | cab51ff |
| `strategy/proposal_version` | strategy_proposal_versions | 14 | migré ✓ | versions de proposition, aplaties | cab51ff |
| `strategy/deliberation` | strategy_deliberations | 15 | migré ✓ | délibération → Document aplati | cab51ff |
| `strategy/deliberation_comment` | strategy_deliberation_comments | 9 | migré ✓ | commentaires de délibération, aplatis | cab51ff |
| `strategy/deliberation_decider` | strategy_deliberation_deciders | 14 | migré ✓ | décideurs de délibération, aplatis | cab51ff |
| `strategy/axis` | strategy_axes | 5 | migré ✓ | axe stratégique, aplati | cab51ff |
| `strategy/framework` | strategy_frameworks | 12 | migré ✓ | framework, aplati | cab51ff |
| `strategy/key_result` | strategy_key_results | 11 | migré ✓ | OKR, aplati | cab51ff |
| `strategy/resource` | strategy_resources | 6 | migré ✓ | ressource, aplatie | cab51ff |
| `strategy/reaction` | strategy_reactions | 5 | migré ✓ | réactions, aplaties | cab51ff |
| `strategy/comment_reaction` | strategy_comment_reactions | 2 | migré ✓ | réactions de commentaire, aplaties | cab51ff |

## Structurel & collaboration — Phase 10.0 lot D (« structurel + photos »)

| Modèle | Table | Lignes | Disposition | Justification | Réf. |
|---|---|---:|---|---|---|
| `guild` | guilds | 4 | migré ✓ | cercle vivant → projet `kind: circle` | 8d65891 |
| `guild_document` | guild_documents | 6 | migré ✓ | docs de cercle → Docs & Files | 8d65891 |
| `pole_project` | pole_projects | 31 | migré ✓ | porteur de tâches → projet (pole_id) | 8d65891 |
| `project_membership` | project_memberships | 76 | migré ✓ | adhésions projet → ProjectMembership | 8d65891 |
| `task` | tasks | 267 | migré ✓ | tâches → Todo | 8d65891 |
| `task_list` | task_lists | 50 | migré ✓ | listes → Todolist | 8d65891 |
| `action` | actions | 502 | migré ✓ | to-dos hiérarchiques (dédup task↔action) | 8870abf |
| `event` | events | 500 | migré ✓ | réunions → ScheduleEntry + CR | 8d65891 |
| `event_type` | event_types | 23 | migré ✓ | types de réunion, référentiel | 8d65891 |
| `album` | albums | 6 | migré ✓ | album photo → Docs & Files (uploads) | 8d65891 |
| `album_media_item` | album_media_items | 2 | migré ✓ | médias d'album → uploads | 8d65891 |
| `idea_list` | idea_lists | 3 | migré ✓ | brainstorms → Card Table / To-dos | 8d65891 |
| `idea_item` | idea_items | 6 | migré ✓ | items de brainstorm | 8d65891 |
| `post` | posts | 1 | migré ✓ | annonce → Message | 8d65891 |
| `comment` | comments | 0 | archive-gel | commentaires historiques ; 0 ligne ; archive conversationnelle | — |
| `chat_message` | chat_messages | 0 | archive-gel | chat historique ; 0 ligne ; archive conversationnelle | — |
| `event_attendee` | event_attendees | 0 | abandonné | participants de réunion ; 0 ligne | — |
| `event_action_item` | event_action_items | 0 | abandonné | points d'action de réunion ; 0 ligne | — |
| `hill_chart_snapshot` | hill_chart_snapshots | 0 | abandonné | snapshots de hill chart ; 0 ligne | — |

## Notion — Phase 11 (archive-gel, 11.1 FERMÉE 2026-07-06)

| Modèle | Table | Lignes | Disposition | Justification | Réf. |
|---|---|---:|---|---|---|
| `notion_record` | notion_records | 10961 | archive-gel | brouillon migré deux fois ; compte Notion + dump conservés | 2026-07-06 |
| `notion_asset` | notion_assets | 1264 | archive-gel | médias Notion ; photos pointent Wikimedia/iNaturalist (URLs stables) | 2026-07-06 |
| `note` | notes | 51 | archive-gel | artefact d'import Notion (notion_id) ; suit notion_record | 2026-07-06 |

## Flux dérivés & Shape-Up — abandonné (régénérés / donnée morte)

| Modèle | Table | Lignes | Disposition | Justification | Réf. |
|---|---|---:|---|---|---|
| `activity_event` | activity_events | 6 | abandonné | flux d'activité régénéré (Event) | — |
| `notification` | notifications | 3 | abandonné | notifications régénérées | — |
| `subscription` | subscriptions | 7 | abandonné | abonnements régénérés (Subscription spine) | — |
| `reaction` | reactions | 0 | abandonné | réactions régénérées (Boost) ; 0 ligne | — |
| `mention` | mentions | 0 | abandonné | mentions régénérées (@mentions spine) ; 0 ligne | — |
| `post_it` | post_its | 0 | abandonné | mort, zéro référence code ; 0 ligne | — |
| `bet` | bets | 0 | abandonné | Shape-Up abandonné (2026-06-20) ; 0 ligne | — |
| `bet_team_membership` | bet_team_memberships | 0 | abandonné | Shape-Up abandonné ; 0 ligne | — |
| `pitch` | pitches | 0 | abandonné | Shape-Up abandonné ; 0 ligne | — |
| `cycle` | cycles | 0 | abandonné | Shape-Up abandonné ; 0 ligne | — |
| `cycle_period` | cycle_periods | 3 | abandonné | Shape-Up abandonné ; rien d'archivable | — |
| `scope` | scopes | 0 | abandonné | Shape-Up abandonné ; 0 ligne | — |
| `scope_task` | scope_tasks | 0 | abandonné | Shape-Up abandonné ; 0 ligne | — |
| `chowder_item` | chowder_items | 0 | abandonné | Shape-Up abandonné ; 0 ligne | — |

---

## Contenu consigné (M.3, 2026-07-08) — donnée de référence couche facturation 8.4

Ces modèles n'ont **pas de cible 2026** au moment du cutover ; leur contenu (faible volume, quasi-statique) est **consigné ici** comme source de vérité pour l'implémentation de la couche facturation (8.4), plutôt que de construire un importeur prématuré.

**`billing_config` (1 ligne)** — tarifs de devis Design (couche K). Déjà miroité dans `hubs.settings["legacy_billing"]` par `AdministratioImporter#apply_billing_config` :

| `hourly_rate` | `asbl_support_rate` |
|---|---|
| 60,00 € | 0,15 (15 %) |

**`organization` (2 lignes)** — entités émettrices de factures (≠ CRM). À re-paramétrer dans la couche facturation 8.4 (n° d'entreprise, IBAN, assujettissement TVA) :

| name | legal_form | registration_number | iban | email | vat_subject |
|---|---|---|---|---|---|
| Semisto | ASBL | BE0790.631.657 | (IBAN en base) | admin@semisto.org | oui (défaut) |
| Jardin-forêt et Pépinière-école Yggdrasil | ASBL | BE1034.989.802 | (IBAN en base) | (adresse en base) | non |

## Règle transversale ActiveStorage

> **Les blobs suivent la disposition de leur record.** `active_storage_attachments`/`_blobs` legacy ne migrent jamais « en tant que tables » : elles servent de **mapping** record→fichier pour ré-attacher chaque blob depuis `LEGACY_STORAGE_ROOT` via `attach()` (finding C1, PR 9e32b8e/c130073). Les moteurs techniques (`active_storage_*`, `solid_queue_*`) sont **hors matrice modèle** (14 tables, éphémères ou mapping). Cf. [`LegacyVolumes-2026-07-06.md`](LegacyVolumes-2026-07-06.md).

## Changelog

- **2026-07-08 (M.3)** — soldé les 6 trous « décision-libres » du DryRunReport (T7). `academy/idea_note` → migré ✓ (importeur `Legacy::Academy::IdeaNoteImporter` livré+testé). `bank_connection` → migré ✓ (compte déjà migré via `CashAccountImporter` ; secrets 0 donnée au snapshot). `timesheet_service_type` → migré ✓ (dénormalisé dans `Timesheet.phase`). `bucket_transaction` → archive-gel (budget/projet sans cible v1 ; 22/29 pointent Design gelé). `billing_config` + `organization` → migré-planifié 8.4, **contenu consigné** ci-dessus. Compte : 67→70 migré ✓, 18→14 migré-planifié, 43→44 archive-gel. Hors périmètre M.3 : `shop/*` (8.3b) et `wallet` (9.2).

- **2026-07-08 (M.4)** — **module comptoir livré (8.3b)**. `shop/product` · `shop/sale` · `shop/sale_item` → migré ✓ : modèles `Shop::Product`/`Shop::Sale`/`Shop::SaleItem` (hub-scopés, exclus API), UI Administratio (produits + saisie de vente rapide + liste), importeur `legacy:shop` (`Legacy::Shop::ProductImporter`/`SaleImporter`, idempotent) branché au `legacy:cutover_replay` (après `administratio`). Une vente finalisée génère sa/ses `Revenue` + le mouvement de caisse via le bookkeeping existant. **Double-comptage écarté par audit** : les 64 ventes legacy ont `revenue_id = NULL` et aucune `revenues.revenue_type='shop_sale'` n'existe → l'import Administratio n'a importé aucune recette de vente ; le comptoir les crée sans doublon (garde-fou de liaison si `revenue_id` présent). Compte : 70→73 migré ✓, 14→11 migré-planifié.

*Dernière mise à jour : 2026-07-08 (M.4 — module comptoir 8.3b). Gate : `bin/rails legacy:disposition_gate`.*
