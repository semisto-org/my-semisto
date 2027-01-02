module Api
  module V1
    # ISC-224 — registre déclaré de la surface API non-recordable.
    #
    # Les recordables sont exposés PAR CONSTRUCTION (`Recording::RECORDABLE_TYPES`
    # → `RecordingsController` polymorphe). Ce fichier couvre le reste : chaque
    # modèle AR du domaine est soit **recordable**, soit **au registre** (ressource
    # non-recordable avec endpoint API), soit **exclu** avec une raison explicite.
    #
    # Le test de complétude (`test/integration/api_completeness_test.rb`) échoue si
    # un modèle échappe aux trois cases, ou si une ressource du registre perd son
    # endpoint / son entrée OpenAPI. Garde-fou anti-oubli : ajouter un modèle sans
    # décider de son exposition API casse la CI.
    module ResourceRegistry
      # Le CRUD complet d'une ressource. Ce qui n'y est pas doit être NOMMÉ dans
      # `missing:` — sinon le gate rougit. Sans cette contrainte, une ressource en
      # lecture seule passait le test exactement comme une ressource complète : le
      # gate ne vérifiait que l'existence d'une route index, en GET.
      CRUD = %w[index show create update destroy].freeze

      # Ressources non-recordables exposées à l'API privée.
      #   path    — l'endpoint index
      #   actions — ce qui EST routé (comparé aux routes réelles par le gate)
      #   missing — ce qui ne l'est pas, et pourquoi (défaut : rien ne manque)
      # `actions + missing.keys` doit couvrir exactement CRUD.
      RESOURCES = {
        # #344 — le bucket lui-même. Les recordings se composent DANS un projet : sans
        # cet endpoint, un agent externe ne peut ni retrouver ni créer le conteneur.
        # `update` était déclaré absent à dessein — « reconfigurer un projet engage son
        # dock et ses accès » — et ISC-395 prévoyait de le rouvrir pour le CLI. La vague
        # Notion 11.3 l'a rouvert plus tôt : ISC-580 demande qu'un design clos soit repris
        # PUIS archivé, et rien ne savait archiver hors de l'écran. L'objection d'origine
        # tenait au dock et aux accès : ni l'un ni l'autre ne passe par ici. `kind` est
        # exclu (il déplacerait les recordables sous une lentille qui ne les attend pas),
        # les outils s'installent par leur propre route, les accès par les leurs, et
        # `status` n'accepte que `active`/`archived` — jeter reste un geste d'écran, avec
        # sa confirmation.
        "Project" => { path: "/projects", actions: %w[index show create update], missing: {
          "destroy" => "un projet ne se supprime pas : il s'archive ou va à la corbeille, via la spine"
        } },
        # ISC-1600 — les règles Semos du hub, datées : ce que le guide montre à chaque
        # membre. Lues par tout jeton du hub.
        "SemosPolicy" => { path: "/semos/policies", actions: %w[index show], missing: {
          "create"  => "une règle se ratifie par le collectif puis s'ouvre par la tâche `semos:open`, jamais par un jeton",
          "update"  => "une règle entrée en vigueur ne se corrige jamais : on en pose une nouvelle, à une date annoncée",
          "destroy" => "une règle porte les écritures passées sous elle : elle ne s'efface pas"
        } },
        # 2026-10-29 — la marketplace des membres en lecture (étape 4) : les annonces
        # du hub du jeton, et les échanges du porteur. Écrire, ce sont des gestes du
        # membre dans My Semisto.
        "MarketplaceListing" => { path: "/marketplace/listings", actions: %w[index show], missing: {
          "create"  => "publier une annonce est un geste du membre dans My Semisto (session Member), avec l'engagement « en lien avec le jardin-forêt »",
          "update"  => "corriger, retirer ou remettre en ligne une annonce se fait par son auteur dans My Semisto ; la modération aussi",
          "destroy" => "une annonce ne s'efface pas : son auteur la retire de la marketplace, elle garde ses échanges"
        } },
        # 2026-11-27 — l'inscription publique à un événement : le formulaire et
        # ses inscriptions (scope projecto, événements visibles du porteur).
        "EventRegistrationForm" => { path: "/event_registration_forms", actions: %w[index show create update], missing: {
          "destroy" => "un formulaire ne se supprime pas : il se ferme (enabled false), ses inscriptions restent"
        } },
        "EventRegistration" => { path: "/event_registrations", actions: %w[index show update], missing: {
          "create"  => "s'inscrire est le geste public du formulaire (sans compte), jamais celui d'un jeton",
          "destroy" => "une inscription ne s'efface pas : elle se désinscrit (cancelled true), la trace reste"
        } },
        "MarketplaceOrder" => { path: "/my/marketplace/orders", actions: %w[index show], missing: {
          "create"  => "demander est un geste du membre dans My Semisto (session Member), vers un autre membre",
          "update"  => "accepter, refuser, annuler et confirmer « Reçu » (qui verse des Semos ou paie un don) sont des gestes des deux membres dans My Semisto",
          "destroy" => "un échange ne s'efface pas : il s'annule, et reste dans l'historique des deux membres"
        } },
        # 2026-11-03 — les missions des Food Forest Heroes en lecture : celles du
        # hub du jeton que le membre voit dans My Semisto, avec leurs résultats,
        # indicateurs, photos et « Ça m'intéresse ». Écrire se fait dans My Semisto.
        "Mission" => { path: "/missions", actions: %w[index show create update], missing: {
          "destroy" => "une mission ne s'efface pas : elle s'archive, et garde l'histoire de ses Heroes"
        } },
        # 2026-10-27 — les rappels personnels de « Mes tâches » : ceux du porteur, dans
        # le hub du jeton. Tout le CRUD — un rappel est à soi, rien ne le garde d'autre.
        "PersonalReminder" => { path: "/my/reminders", actions: %w[index show create update destroy] },
        # 2026-11-04 — « Garder de côté » un message de la Messagerie : les marques du
        # porteur, dans le hub du jeton. Tout le CRUD, comme un rappel.
        "SavedMessage" => { path: "/my/saved_messages", actions: %w[index show create update destroy] },
        "InterfaceGrant" => { path: "/interface_grants", actions: %w[index create destroy], missing: {
          "show"   => "un grant n'a pas de détail propre — il est lu dans l'index du hub",
          "update" => "un grant s'accorde ou se retire ; le muter reviendrait à en créer un autre"
        } }, # ISC-202
        "Member" => { path: "/members", actions: %w[index show create], missing: {
          "update"  => "l'identité d'un membre s'édite dans Contacto/My Semisto, pas par la surface d'annuaire",
          "destroy" => "un membre ne se supprime pas (RGPD = anonymisation), son adhésion se termine"
        } }, # ISC-207
        "MemberEnrollment" => { path: "/member_enrollments", actions: %w[index create destroy], missing: {
          "show"   => "lu dans l'index, indexé par membre",
          "update" => "un changement de type passe par MembershipTypeChange, qui journalise — écraser la ligne perdrait l'historique"
        } }, # ISC-207
        # Phase 7 — catalogue botanique GLOBAL (Planto). Lecture ouverte (tout
        # token valide) ; la hiérarchie genre → espèce → variété est exposée.
        "Plant::Genus"   => { path: "/plant/genera",    actions: CRUD },
        "Plant::Species" => { path: "/plant/species",   actions: CRUD },
        "Plant::Variety" => { path: "/plant/varieties", actions: CRUD },
        # Nurserio (pépinière) — surface dédiée hub-scopée (scope `nurserio`). Le lot
        # de stock est l'unité vendue, écrite par la sync du catalogue fournisseur ;
        # sites et contenants sont ses référentiels de rattachement (lecture seule).
        "Nursery::StockBatch" => { path: "/nurserio/stock_batches", actions: %w[index show create update], missing: {
          "destroy" => "un lot vendu ou réservé ne s'efface pas : on le met à zéro (ISC-417 tranchera pour le CLI)"
        } },
        "Nursery::Site" => { path: "/nurserio/sites", actions: %w[index], missing: {
          "show"    => "référentiel de quelques lignes, lu en entier par l'index",
          "create"  => "un site de production se crée dans la lentille Nurserio, avec ses contenants",
          "update"  => "renommer un site déplace les lots qui s'y rattachent — geste d'interface",
          "destroy" => "un site porte des lots vivants ; on l'archive dans la lentille"
        } },
        "Nursery::Container" => { path: "/nurserio/containers", actions: %w[index], missing: {
          "show"    => "référentiel de quelques lignes, lu en entier par l'index",
          "create"  => "un format de contenant se déclare dans la lentille Nurserio",
          "update"  => "changer un format réécrit le prix des lots qui l'utilisent",
          "destroy" => "un contenant est référencé par des lots existants"
        } },
        # Administratio (finances) — surface dédiée hub-scopée (scope `administratio`).
        # La dépense est la porte d'entrée de l'import des factures fournisseurs.
        # Parité interface ↔ API (2026-10-05) : l'écran Administratio supprime une
        # pièce, saisit/corrige/supprime un mouvement, gère les structures — l'API
        # le fait aussi, par les mêmes appels de modèle (et les mêmes refus : une
        # structure qui porte des pièces reste indestructible, restrict au modèle).
        "Expense" => { path: "/administratio/expenses", actions: CRUD },
        # Mandat autonomie (2026-07-22) : corrections de données par l'API, plus
        # de scripts runner — recettes + grand livre/rapprochement exposés.
        "Revenue" => { path: "/administratio/revenues", actions: CRUD },
        "Transaction" => { path: "/administratio/transactions", actions: CRUD },
        # 2026-10-20 — les factures à traiter (ventes Billit d'hier, achats Peppol
        # reçus par Recommand) : une personne crée la pièce (convert) ou la rattache
        # (attach). Billit est retiré depuis le 2026-10-29 ; la table garde son nom.
        "BillitInvoice" => { path: "/administratio/billit_invoices", actions: %w[index show], missing: {
          "create"  => "une facture naît de la boîte Recommand (RecommandInboxJob), jamais d'un appel direct",
          "update"  => "ses données sont celles de la facture reçue ; seuls convert et attach la font avancer",
          "destroy" => "une facture se traite (convert, attach) ou s'écarte (ignore), elle ne se jette pas"
        } },
        # 2026-10-27 — les factures de vente émises dans Administratif (Billit →
        # Recommand.eu) : brouillon (CRUD), puis `issue` (numéro, PDF, recette).
        "SalesInvoice" => { path: "/administratio/sales_invoices", actions: CRUD },
        # Audit comptable 2026-10-20 (priorité 1) — le journal des pièces : il
        # s'écrit tout seul à chaque geste sur une pièce, ne se réécrit jamais.
        "FinanceAuditEvent" => { path: "/administratio/journal", actions: %w[index show], missing: {
          "create"  => "une ligne naît du geste sur la pièce (dépense, recette, mouvement), jamais d'un appel direct",
          "update"  => "journal en ajout seul : une ligne ne se réécrit pas (chaîne d'empreintes)",
          "destroy" => "journal en ajout seul : une ligne ne se supprime pas (conservation légale)"
        } },
        # Audit comptable 2026-10-20 (priorité 2) — les exercices : créés à la
        # demande (années civiles), clôturés et rouvert par leurs gestes nommés.
        # Priorité 3 : PATCH porte l'annexe (le reste ne change que par close/reopen).
        "FiscalYear" => { path: "/administratio/fiscal-years", actions: %w[index show update], missing: {
          "create"  => "un exercice naît à la demande (année civile suivant le précédent) en listant /administratio/fiscal-years",
          "destroy" => "un exercice ne se supprime pas : il porte le bilan figé de sa clôture"
        } },
        # Gouvernance (priorité 4) — mandats au conseil d'administration.
        "BoardMandate" => { path: "/administratio/mandates", actions: %w[index create update destroy], missing: {
          "show" => "quelques mandats par structure — l'index les rend entiers (filtre structure_id, current)"
        } },
        # TVA (priorité 5) — dépôts de déclaration inscrits.
        "VatDeclaration" => { path: "/administratio/vat-declarations", actions: %w[index create update destroy], missing: {
          "show" => "quatre dépôts par an et par structure — l'index les rend entiers ; GET /administratio/vat montre celui d'un trimestre"
        } },
        # TVA (2026-10-22) — régularisations d'un trimestre (grilles 61/62).
        "VatAdjustment" => { path: "/administratio/vat-adjustments", actions: %w[index create destroy], missing: {
          "show"   => "une poignée par trimestre — l'index les rend entières ; GET /administratio/vat les montre avec le trimestre",
          "update" => "une régularisation erronée se retire et se ressaisit (le journal garde les deux gestes)"
        } },
        # Priorité 6 — le budget annuel par structure (avec le réalisé) et ses lignes.
        "Budget" => { path: "/administratio/budgets", actions: %w[index show create update destroy] },
        "BudgetLine" => { path: "/administratio/budget_lines", actions: %w[index update destroy], missing: {
          "show"   => "les lignes se lisent avec leur budget (GET /administratio/budgets/{id}), réalisé compris",
          "create" => "une ligne s'ajoute à son budget : POST /administratio/budgets/{id}/lines"
        } },
        "Subsidy" => { path: "/administratio/subsidies", actions: %w[index show create update destroy] },
        # 2026-10-29 — l'échéancier administratif : l'index rend l'exercice d'une
        # structure (état déduit + états posés) ; les lignes sont ce qu'on y pose.
        "AdministrativeDeadline" => { path: "/administratio/deadlines", actions: %w[index create update destroy], missing: {
          "show" => "une ligne n'a de sens que dans son exercice : l'index rend l'échéancier entier, avec deadline_id"
        } },
        # Priorité 8 — les défraiements forfaitaires de volontaires.
        "VolunteerAllowance" => { path: "/administratio/volunteer_allowances", actions: %w[index show create destroy], missing: {
          "update" => "un défraiement se retire (tant qu'il n'est pas payé) et se ressaisit : le barème se revérifie à chaque saisie"
        } },
        # Priorité 7 — l'import CODA (DELETE défait l'import).
        "CodaImport" => { path: "/administratio/coda_imports", actions: %w[index show create destroy], missing: {
          "update" => "un import ne se corrige pas : on le défait (DELETE) et on réimporte l'extrait"
        } },
        "Structure" => { path: "/administratio/structures", actions: %w[index create update destroy], missing: {
          "show"    => "deux entrées (Semisto ASBL, Yggdrasil) — l'index les rend entières"
        } },
        # T10 Réunions (ISC-834) — le type de réunion CESSE d'être un simple mot
        # dans la charge utile d'un événement : il porte désormais une page (ses
        # éditions, le taux de complétion de leurs actions, le registre des
        # décisions), et cette page doit se lire par jeton comme elle se lit à
        # l'écran (mandat autonomie). 2026-11-27 (Michael) : la création sort du
        # composer d'événement, trop de types y naissaient sans qu'on mesure ce
        # que ça implique. Créer, renommer, supprimer = admins du hub, ici comme
        # dans les Réglages du hub. `update` écrit aussi `topics_call_enabled` (appel
        # à sujets J-7) et `organizer_reminder_enabled` (rappel J-5), éteints par défaut.
        "MeetingType" => { path: "/meeting_types", actions: %w[index show create update destroy] },
        # #372 — notes de frais kilométriques. Parité interface ↔ API (2026-10-05) :
        # le jeton EST la personne, la décision et le paiement passent donc aussi
        # par l'API, avec les gardes de l'écran (actions membres approve, reject,
        # mark_paid). 2026-10-20 — `update` (admin, ou l'auteur tant qu'à valider ;
        # km et tarif figés si une dépense est liée) et suppression par un admin
        # d'une note sans dépense.
        "MileageClaim" => { path: "/administratio/mileage_claims", actions: %w[index show update destroy], missing: {
          "create"  => "plus aucune saisie manuelle (#749) : la note naît du timesheet, générée le 1er du mois"
        } }
      }.freeze

      # ISC-435 — la dette de surface API, NOMMÉE. `EXCLUDED` sert aux modèles qui
      # n'ont pas à être joignables ; il servait aussi, en pratique, à ranger ceux
      # dont l'API restait à faire — dix entrées disaient « surface API à venir ».
      # Le test n'exigeait qu'une raison de dix caractères : il ne distinguait donc
      # pas une décision d'un report, et l'API paraissait complète alors qu'elle
      # laissait dehors toute la mécanique Academy et toute l'adhésion ASBL.
      # Ici, chaque entrée porte l'ISC qui la fermera. Le gate refuse tout report
      # qui se cacherait dans EXCLUDED.
      PENDING = {
        "Attendance"         => "ISC-436 — présences Academy : la matrice n'existe que dans la lentille",
        "RegistrationPack"   => "ISC-436 — packs choisis par un participant (recettes attendues)",
        "Payment"            => "ISC-437 — paiements Academy",
        "PaymentPlan"        => "ISC-437 — échéanciers de paiement",
        "PaymentInstallment" => "ISC-437 — échéances d'un plan",
        "MembershipFee"      => "ISC-438 — cotisations datées (Epic #355)",
        "MembershipFeeRate"  => "ISC-438 — barème de cotisation",
        "MembershipApplication" => "ISC-438 — demandes d'adhésion en autonomie (/join)",
        "GeneralAssembly"    => "ISC-438 — assemblées générales",
        "FullMemberRequest"    => "ISC-438 — demandes de statut effectif",
        "Nursery::Order"     => "ISC-439 — commandes de pépinière"
      }.freeze

      # Formules qui trahissent un report déguisé en décision, dans EXCLUDED.
      DEFERRAL_TELLS = /surface API (à venir|à cadrer)|API avec|idem Administratio/i.freeze

      # Modèles NON exposés à l'API, par décision — chacun commenté.
      EXCLUDED = {
        # -- La spine elle-même ------------------------------------------------
        "Recording" => "spine polymorphe — EST l'endpoint /recordings",
        # 2026-10-29 : un réglage par (structure, pôle), lu et écrit d'un bloc par
        # GET/PUT/DELETE /administratio/invoice_email_templates (pas de ressource à :id).
        "InvoiceEmailTemplate" => "réglage exposé par /administratio/invoice_email_templates (upsert par structure et pôle)",

        # -- Annexes de la spine (couche collaboration, héritées par les recordables)
        "Boost"            => "annexe spine — boosts hérités par les recordables",
        "Subscription"     => "annexe spine — abonnements hérités",
        "Mention"          => "annexe spine — @mentions dérivées du contenu",
        "Bookmark"         => "annexe spine — bookmarks perso par recordable",
        "UpNextItem"       => "annexe spine — liste « À suivre » personnelle, comme le bookmark : elle pointe des recordings déjà joignables",
        "Read"             => "annexe spine — état lu/non-lu par utilisateur",
        "ProjectVisit"     => "annexe perso — récence « j'étais là » qui trie l'accueil (1159/H4) ; se déduit de l'usage et se reconstruit seule, l'exposer figerait un détail d'interface",
        "RecordingVisit"   => "annexe perso — jumeau de ProjectVisit pour les ÉLÉMENTS (#822, ⌘J) ; même raison : la récence se déduit de l'usage, se reconstruit seule, et l'exposer figerait un détail d'interface. Ce n'est pas non plus un recordable : une visite n'a ni auteur public, ni corbeille, ni abonnement, ni activité",
        "CampfireRead"     => "annexe perso hors-spine — le seuil « j'ai lu ce salon jusqu'ici » (#1262, ISC-1320). Il n'a pas de CRUD public : il se pose en ouvrant le salon et ne se lit qu'à travers le compte de lignes nouvelles, que l'API expose déjà là où il compte (les lignes du salon). L'exposer en ressource offrirait un moyen de marquer lu sans lire, et figerait un seuil d'interface",
        "Draft"            => "annexe spine — brouillons de composition",
        "Notification"     => "annexe spine — dérivée des Events (poussée, pas CRUD)",
        "Event"            => "journal d'activité (append-only) — pas de CRUD",
        "RecordingReference" => "annexe spine — références entre recordables",
        # #818 — l'index de threading des e-mails transférés : les Message-ID que
        # nous avons émis ou reçus sur un fil. Ce n'est pas une donnée métier mais
        # la plomberie d'ActionMailbox — elle se lit depuis un en-tête de courrier
        # entrant et n'a aucun sens hors de ce chemin. Le fil lui-même est déjà
        # joignable : c'est le recording du transfert et ses commentaires.
        "ForwardMessageId" => "plomberie de threading e-mail — index des Message-ID d'un fil, le fil est joignable via /recordings",
        # Vocabulaire d'un projet, pas une ressource à piloter : un message porte
        # sa catégorie dans sa charge utile (`category`), et le référentiel se
        # règle depuis l'écran « Modifier les catégories ». L'exposer en CRUD
        # inviterait un agent à inventer des catégories au fil de l'eau, ce que le
        # référentiel existe précisément pour empêcher.
        "MessageCategory" => "vocabulaire de projet — la catégorie voyage dans la charge utile du message",
        # #1325 (ISC-1372/1377) — LE FOND DE PLAN D'UNE SCÈNE. Ce n'est pas un
        # recordable, et c'est une décision : un fond est un RÉGLAGE de la scène,
        # au même titre que la calibration — on ne le commente pas, on ne
        # l'@mentionne pas, on ne le met pas à la corbeille. Il se LIT déjà par
        # l'API, imbriqué dans le recording `Concept` qui le porte (attribut
        # `concept.backgrounds` : id, nom, défaut, pose, URL de la variante
        # d'affichage). Son ÉCRITURE reste hors API par décision de l'issue :
        # déposer une ortho de 15 ha passe par l'éditeur, qui fabrique la variante
        # d'affichage DANS la requête — une porte d'API qui accepterait le blob
        # sans ce travail servirait l'original au premier affichage, exactement le
        # défaut mesuré en production (une minute d'attente sur 72 Mo).
        "ConceptBackground" => "réglage de la scène (comme la calibration) — lu imbriqué dans le recording Concept (concept.backgrounds) ; le dépôt d'image passe par l'éditeur, qui précalcule la variante d'affichage",
        # -- Tables de jointure / assignation (exposées via leurs parents) -----
        # ISC-1496 — la trace d'un passage de Nova sur une fiche : état interne du
        # travail en cours, lu sur la fiche ; les PROPOSITIONS qu'il produit sont le
        # résultat, et c'est par elles qu'on tranche.
        "Plant::Documentation"      => "trace d'un passage de Nova (sources lues, état) — état de travail interne, lu sur la fiche Planto",
        "Plant::DocumentationBatch" => "lot de documentations (périmètre + total) — état de travail interne, suivi dans l'espace « À valider » ; se LANCE par POST /plant/documentation_batches, qui rend le lot créé",
        "ExpenseAllocation"       => "jointure dépense×projet (ventilation HT) — imbriquée dans /administratio/expenses (allocations)",
        "RecordSequence"           => "compteur interne des numéros de pièce (structure × sorte × année) — le numéro se lit sur la pièce (piece_reference)",
        "ExpenseLine"             => "ligne multi-taux d'une dépense (HT+taux) — imbriquée dans /administratio/expenses",
        "FinanceCategory"         => "référentiel de config hub (catégories de saisie) — géré dans les Réglages et par /hub_settings/finance_categories (admins, jamais supprimé : désactivé), pas de FK côté pièces",
        "ExpensePole"             => "jointure dépense×pôle (multi-pôles) — imbriquée dans /administratio/expenses (pole_ids), miroir lisible via pole_id",
        "SalesInvoiceLine"        => "ligne d'une facture de vente — imbriquée dans /administratio/sales_invoices (lines)",
        "RevenueLine"             => "ligne multi-taux d'une recette (HT+taux) — la recette est elle-même hors API (voir Revenue)",
        "RevenueAllocation"       => "jointure recette×projet (ventilation HT) — imbriquée dans /administratio/revenues (allocations)",
        "CardAssignment"          => "jointure carte×utilisateur",
        "TodoAssignment"          => "jointure tâche×utilisateur",
        "TodoCompletionWatcher"   => "jointure tâche×utilisateur (#600 « Quand c'est fait ») — écrite et lue par la spine Recording (completion_watcher_ids), pas d'endpoint propre",
        "ScheduleEntryParticipant" => "jointure événement×participant",
        # #746 — même nature que sa sœur ci-dessus : une jointure, exposée par le
        # recording de l'événement (`event.organizers`), jamais en ressource propre.
        "ScheduleEntryOrganizer" => "jointure événement×organisateur",
        # ISC-811 — annexe de l'événement (ordre du jour), exposée imbriquée via
        # son recording : /recordings/{id}/agenda_items (CRUD + reorder).
        "AgendaItem"              => "ordre du jour d'un événement — exposé imbriqué via son recording (agenda_items)",
        # ISC-1584 — les PROPOSITIONS de points, annexe de l'événement au même titre
        # que l'ODJ : /recordings/{id}/agenda_proposals (lire, déposer, retirer) et
        # leurs deux gestes d'organisateur (accept, postpone). Pas de PATCH : une
        # proposition ne se réécrit pas, on la retire et on en dépose une autre.
        "AgendaProposal"          => "proposition de point d'ordre du jour — exposée imbriquée via son recording (agenda_proposals : index, create, destroy, accept, postpone, refuse, refusal_note, support)",
        "AgendaProposalSupport"   => "soutien (« 👍 ») d'une proposition de point : exposé par agenda_proposals/{id}/support (POST, DELETE) et lu dans `supporters`",
        # ISC-1069 (#1169) — la note PARTAGÉE d'un point d'ordre du jour, annexe
        # de l'annexe : exposée en ressource SINGULIÈRE sous le point, lui-même
        # imbriqué sous son recording — /recordings/{id}/agenda_items/{id}/note
        # (GET lit, PUT écrit). Hors-spine et délibérément : comme `AgendaItem`,
        # `MeetingNote` et `MeetingAction`, elle n'a ni commentaires, ni boosts,
        # ni abonnements, ni corbeille propre — toute la vague Réunions tient ce
        # parti pris.
        "AgendaNote"              => "note partagée d'un point d'ordre du jour — exposée imbriquée sous son point (agenda_items/{id}/note)",
        # T4 (ISC-812) — même patron : la note de réunion par personne, annexe de
        # l'événement, exposée imbriquée via son recording : /recordings/{id}/
        # meeting_notes (lire toutes, écrire LA SIENNE — garde auteur au modèle).
        "MeetingNote"             => "note de réunion par personne — exposée imbriquée via son recording (meeting_notes)",
        # T3 — la présence sur la page d'une réunion : un BATTEMENT, pas une
        # ressource. Ce qui en reste de durable — les présents réels — se lit
        # dans `event.attendees` ; le point courant se pilote via
        # /recordings/{id}/current_agenda_item.
        "MeetingPresence"         => "battement de présence (canal Cable) — les présents réels se lisent dans event.attendees",
        # ISC-1437 (2026-09-21) — le document Yjs co-édité et son journal : des
        # charges OPAQUES relayées par `CollabDocChannel`, jamais une ressource.
        # La note lisible, elle, est `AgendaNote#body` (agenda_items/{id}/note).
        "CollabDoc"               => "document Yjs co-édité (canal Cable, charges opaques) — le texte lisible est la note du point (agenda_items/{id}/note)",
        "CollabUpdate"            => "mise à jour Yjs opaque du journal d\x27un CollabDoc (canal Cable) — sans sens hors du document",
        # ISC-1569 — lu dans la charge utile du type (`links`), écrit par la route
        # imbriquée — même patron que les points d'ordre du jour.
        "MeetingTypeLink"         => "lien utile d'un type de réunion — lu imbriqué dans /meeting_types (links), écrit par /meeting_types/{meeting_type_id}/links (admins du hub)",
        # T5 — le relevé d'actions d'une réunion : annexe de l'événement, exposée
        # imbriquée via son recording : /recordings/{id}/meeting_actions (CRUD +
        # done_inline + promote — la promotion crée un VRAI Todo de la spine).
        "MeetingAction"           => "relevé d'actions d'un événement — exposé imbriqué via son recording (meeting_actions)",
        "MeetingDecision"         => "décisions consignées en séance, exposées imbriquées via le recording de l'événement (meeting_decisions)",
        "AgendaSlideDeck"         => "slides d'un point de l'ordre du jour, exposées imbriquées sous le point (agenda_items/{id}/slides)",
        "MeetingActionSuggestion" => "action oubliée suggérée par Nova — exposée imbriquée via son recording (meeting_action_suggestions)",
        # T7 (ISC-816/824) — le transcript d'une réunion : annexe de
        # l'événement, exposée imbriquée via son recording : /recordings/{id}/
        # transcript (lire, déposer un JSON `{speaker, text}`, attribuer les
        # voix). Le dépôt d'AUDIO n'y est pas : un fichier de plusieurs
        # centaines de Mo ne voyage pas dans une charge utile JSON.
        "MeetingTranscript"       => "transcript d'une réunion — exposé imbriqué via son recording (transcript)",
        "MeetingTranscriptSpeaker" => "voix d'un transcript — lue et attribuée via /recordings/{id}/transcript/voices",
        # T7 (ISC-825/D16) — l'empreinte vocale : BIOMÉTRIE scellée au hub. Ni
        # lue ni écrite par l'API : elle ne s'enrôle que par l'attribution
        # humaine d'une voix, et le vecteur ne sort jamais de la base. C'est
        # une exclusion DÉLIBÉRÉE, pas un oubli du mandat d'autonomie.
        "VoicePrint"              => "empreinte vocale (biométrie scellée au hub, D16) — jamais exposée : elle s'enrôle par l'attribution des voix, le vecteur ne sort pas",
        "ContactList"             => "a network list (CRM): read by GET /my/contact-lists and /my/contact-lists/{id}, written by POST/PATCH/DELETE /my/contact-lists",
        "ContactNovaSummary"      => "« Où en est-on » written by Nova on a contact (CRM): POST and GET /my/contacts/{id}/nova-summary",
        "ContactSuggestion"       => "what is missing on a contact (CRM): read by GET /my/contacts/suggestions, decided by POST /my/contacts/suggestions/accept and /dismiss",
        "ContactListEntry"        => "a contact in a network list (CRM): written by /my/contact-lists/{id}/entries, read in the list",
        "ContactRequest"          => "a request that came in (CRM): read by GET /my/contact-requests and /my/contact-requests/{id}, written by POST/PATCH /my/contact-requests",
        "ContactRequestInterest"  => "« Ça m'intéresse » on a request (CRM): written by POST /my/contact-requests/{id}/interest, read in the request",
        "ContactInteraction"      => "what was said with a contact (CRM): read by GET /my/contacts/{id}/relationship, written by POST/PATCH/DELETE /my/contacts/{id}/interactions",
        "ContactTask"             => "the next action with a contact (CRM): a Todo or a reminder, written by POST /my/contacts/{id}/tasks, read by GET /my/contacts/{id}/relationship",
        "ContactEmail"            => "another address of a contact (CRM), read on its card, written by POST /mail/contacts/{id}/emails, removed by DELETE /my/contacts/{id}/emails/{email_id}",
        "ContactLink"             => "jointure personne×organisation (CRM)",
        "ContactTag"              => "jointure contact×tag (CRM)",
        "GroupMembership"         => "jointure groupe×utilisateur — écrite par /hub_settings/groups/{id}/members (lot, refus du modèle traduits)",
        "ProjectMembership"       => "jointure projet×utilisateur (accès)",
        # #1021 — la jointure projet×groupe : exposée IMBRIQUÉE via son projet
        # (/projects/{id}/groups : lister, lier, délier), comme les personnes du
        # projet le sont via /projects/{id}/people. Elle n'a pas d'existence hors
        # de son projet — une ressource CRUD propre offrirait un second chemin
        # vers le même geste.
        "ProjectGroup"            => "jointure projet×groupe (accès par groupe) — exposée imbriquée via son projet (/projects/{id}/groups)",
        "ProjectHolder"           => "jointure projet design×contact (le porteur, D8) — se lit par le projet et par My Semisto",
        "Membership"              => "jointure User×Hub (accès Projecto) — invitée, promue et retirée par /hub_settings/people (admins), dont l'id est le membership_id",
        "PingParticipant"         => "jointure ping×utilisateur",

        # -- Auth / tenancy (infrastructure) -----------------------------------
        "User"     => "identité/auth — création via invitations web, pas de CRUD API",
        "MemberEmail" => "identité/auth — adresse SECONDAIRE d'une personne (2026-10-21) : une clé de connexion, donc jamais posée par jeton (même règle que l'adresse principale, cf. AccountController) ; lue dans /members (`secondary_emails`, `?email=`), /account et /me, gérée à l'écran (Mon compte, Administratif › Membres)",
        "UserEmailAlias" => "identité/auth — trace d'une fusion de comptes (#549), consommée par la résolution d'email entrant ; naît de la fusion, jamais d'un CRUD",
        "Session"  => "session d'authentification (infra)",
        "EmailDelivery" => "journal des emails sortants (2026-10-27) — lu par GET /hub_settings/email_deliveries, réservé aux admins et borné aux adresses des personnes du hub ; une ressource générique l'ouvrirait sans ce périmètre",
        "LoginCode" => "demande de connexion sans mot de passe (ISC-1554) — empreintes d'un lien et d'un code à usage unique ; exposer ces lignes par l'API ouvrirait une porte d'authentification, pas une ressource",
        "BackupOrphan" => "infrastructure: files the off-server backup keeps for a while after their deletion (FileBackup), written by the nightly job only",
        "ApiToken" => "mécanisme d'auth de l'API lui-même",
        "OauthAuthorizationCode" => "code de consentement OAuth du serveur MCP — empreinte à usage unique, dix minutes ; l'exposer ouvrirait une porte d'authentification, pas une ressource",
        "Hub"      => "tenant — provisioning via superadmin (Phase 5.7), pas de CRUD API",
        "ImpersonationSession" => "journal d'impersonation superadmin (audit cross-hub, #131) — consultable dans /network, pas de CRUD API",
        # #813 — l'export EST le format humain (HTML navigable) ; le format machine,
        # c'est cette API elle-même. Exposer l'export en CRUD offrirait un second
        # chemin vers les mêmes données, moins précis et plus lourd. L'objet ne
        # porte d'ailleurs aucune donnée métier : un statut, deux compteurs et une
        # archive, tous produits par un job d'Adminland.
        "HubExport" => "artefact d'Adminland (réversibilité) — l'archive HTML est le format humain, cette API est le format machine ; rien à piloter en CRUD",

        # -- État perso / préférences UI ---------------------------------------
        "ColumnCollapse" => "état d'UI privé (colonnes repliées)",
        "FolderExpansion" => "état d'UI privé (dossiers ouverts du coffre, #569)",
        "Mute"           => "silence perso d'une personne (Shhh)",
        "ChannelMute"    => "sourdine perso d'un canal (#1447) — pilotée par POST/DELETE /channel_mutes, pas de CRUD",
        "ChannelFavorite" => "favori perso d'un canal ou d'un message direct (Messagerie, 2026-12-23), piloté par POST/DELETE /my/messaging/{channels|pings}/:id/favorite, pas de CRUD",
        "PushSubscription" => "abonnement Web Push (infra navigateur)",

        # -- Versioning (annexes de documents/uploads) -------------------------
        "DocumentVersion" => "version d'un Document (exposée via le document)",
        "UploadVersion"   => "version d'un Upload (exposée via l'upload)",
        # ISC-1302 (#1259) — la transcription serveur d'un fichier audio/vidéo :
        # annexe du fichier, exposée IMBRIQUÉE sous lui — POST
        # /uploads/{id}/transcript lance, GET lit l'état et le document produit.
        # Pas de CRUD propre : une transcription ne se met pas à jour (le
        # pipeline l'écrit) et ne se supprime pas seule (elle s'en va avec son
        # fichier) ; ce qu'elle produit — un Document — est un recordable
        # ordinaire, déjà exposé par la spine.
        "UploadTranscription" => "transcription serveur d'un fichier audio/vidéo — exposée imbriquée sous son fichier (uploads/{id}/transcript) ; le Document produit est un recordable ordinaire de la spine",

        # -- Chat & Pings (hors-spine, temps réel) -----------------------------
        # -- The Mail space (2026-12-23), outside the spine: see `CreateMailSpace`
        "TerranovaLink"    => "the hub's team in Semisto Terranova: read at /my/hub/settings/terranova, written at /hub_settings/terranova_link, screen only because it holds a key",
        "Mailbox"          => "shared mailbox: read at /my/hub/settings/mailboxes, written at /hub_settings/mailboxes, screen only because connecting one goes through Google's sign-in",
        "MailConversation" => "private correspondence of the Mail lens: read and handled at /mail/conversations",
        "MailComment"      => "what the team says to itself under an email: /mail/conversations/{id}/comments and /mail/comments/{id}, read inside the conversation",
        "MailNovaDraft"    => "the answer Nova prepares: asked by POST /mail/conversations/{id}/nova-draft, screen only, read inside the conversation",
        "MailTask"         => "a task created from an email: written by POST /mail/conversations/{id}/tasks, read inside the conversation",
        "MailTemplate"     => "a text a mailbox reuses: GET and POST /mail/mailboxes/{mailbox_id}/templates, PATCH and DELETE /mail/templates/{id}",
        "MailSignature"    => "what a person signs their emails with: GET and PATCH /mail/signature, theirs only; the team reads it with /mail",
        "MailTransfer"     => "a conversation changing mailbox: written by POST /mail/conversations/{id}/transfer, read inside the conversation",
        "MailNewsletter"   => "a letter filed out of the mailboxes: /mail/newsletters and /mail/conversations/{id}/newsletter",
        "MailRead"         => "who read which conversation: written by PUT /mail/conversations/{id}/read, read as `unread` on each row",
        "MailDelivery"     => "an email on its way out: written by POST /mail/deliveries, screen only, read inside its conversation",
        "MailInvitation"   => "a meeting a mailbox is invited to: read inside its email and in GET /agenda, answered by POST /mail/invitations/{id}/answer, screen only",
        "MailReview"       => "an email a colleague reads before it leaves: /mail/reviews, screen only, read inside its conversation too",
        "MailDraft"        => "an email left to be read again, by Claude or in Gmail: /mail/drafts, read inside its conversation too",
        "MailPresence"     => "who has a conversation open right now: PUT /mail/conversations/{id}/presence, read inside the conversation",
        "MailMessage"      => "an email inside its conversation, written by Gmail only",
        "MailAttachment"   => "a file of an email, described inside it; the bytes stay in Gmail",

        "CampfireLine"    => "ligne de chat (hors-spine, temps réel)",
        "Chatbot"         => "bot de salon (config chat, #49)",
        "PingConversation" => "conversation directe (Pings, hors-spine)",
        "PingMessage"     => "message direct (Pings, hors-spine)",
        "LinkPreview"     => "cache par URL de l'aperçu riche d'un lien (#1445), annexe des lignes de chat et des messages directs, rempli par un job",
        "ThreadRead"      => "état de lecture personnel d'un fil de discussion (#1444), écrit à l'ouverture du fil, comme CampfireRead",
        "ThreadUnfollow"  => "« ne plus suivre ce fil », perso — piloté par POST/DELETE /thread_unfollows, pas de CRUD",

        # -- Academy : paiements & présences (API via Academio/Administratio) --
        "AcademyEmailDelivery" => "journal d'envoi d'emails Academio (idempotence des automatiques + trace des manuels, #1018) — lu par la sous-page « Emails » de l'outil Formation, jamais écrit par une API",

        # -- Nova (infrastructure IA) ------------------------------------------
        "NovaSharingRule" => "opt-in de partage projet→Nova (config)",
        "NovaSkillRepo"   => "dépôt de skills Nova (config) — /hub_settings/nova_skill_repos (admins ; le jeton GitHub s'écrit, ne se relit jamais)",
        # ISC-618 (#775) — le savoir de Nova écrit dans Terranova. Édité par des
        # ÉCRANS (issues suivantes de l'epic #774), jamais par une API : c'est de la
        # configuration d'assistant, pas une ressource métier que l'on pilote de
        # l'extérieur. Le contenu qu'un savoir décrit, lui, est déjà exposé.
        "NovaSkill"       => "savoir de Nova écrit dans Terranova (config d'assistant) — /hub_settings/nova_skills, admins du hub, mêmes gardes que l'écran",
        "NovaUsageEvent"  => "journal d'usage Nova (télémétrie)",

        # -- Organisation / config projet --------------------------------------
        "Folder"       => "dossier d'organisation (Vault/projets)",
        # Bibliothèque du collectif : seau hors projet. Contenu exposé par
        # /my/library (dossiers, fichiers, liens, documents), pas de CRUD
        # sur le seau lui-même. Les grants de groupe s'écrivent imbriqués dans
        # PATCH /my/library/folders/:id (group_ids).
        "Library"         => "seau Bibliothèque du hub : contenu via /my/library, pas de ressource Library propre",
        "VaultGroupGrant" => "restriction de dossier Bibliothèque à un groupe, écrite via group_ids sur /my/library/folders/:id",
        "MessageGroupGrant" => "restriction d'un message des Discussions du collectif à un groupe, écrite via group_ids sur POST/PATCH /my/hub_messages",
        "TodolistGroupGrant" => "restriction d'une liste des Tâches du collectif à un groupe, écrite via group_ids sur POST/PATCH /my/hub_tasks/todolists",
        "Group"        => "groupe de personnes (config du hub) — /hub_settings/groups (admins) ; lié aux projets par /projects/{id}/groups",
        "Pole"         => "pôle du hub (config) — lu par GET /poles, écrit par /hub_settings/poles (admins) ; jamais supprimé, désactivé",
        # ISC-1600 — le portefeuille, le relevé et l'accord à la charte se lisent
        # par GET /my/semos (+ /entries), le sien seulement (D13) ; les totaux par
        # GET /financio/semos. Les écrire, ce sont des gestes du membre dans My
        # Semisto (session Member, confirmation explicite P33) ou des écritures
        # nocturnes du registre — jamais un jeton.
        "SemosAccount"        => "compte Semos (ISC-1600) — le sien se lit par GET /my/semos (D13 : un solde n'est visible que de son titulaire), les comptes des pôles et le pot commun en totaux par GET /financio/semos ; l'activation est un geste du membre dans My Semisto, qui accepte la charte",
        "SemosEntry"          => "écriture du grand livre Semos (ISC-1600) — les siennes se lisent par GET /my/semos/entries, les flux du hub en totaux par GET /financio/semos ; elles naissent des gestes du membre dans My Semisto (envoi, achat, confirmation explicite P33) et des passages de nuit, jamais d'un jeton",
        "SemosTransferRequest" => "journal interne d'idempotence d'un envoi de Semos (clé du formulaire -> écriture), lu et écrit par POST /my/semos/transfers seulement ; l'exposer ne dirait rien de plus que l'écriture déjà lisible par GET /my/semos/entries",
        "SemosFlag"           => "signalement du contrôle nocturne Semos (ISC-1610) — lu par GET /financio/semos/flags, relu par PATCH /financio/semos/flags/{id}/clear|reject (scope financio) ; il naît du passage de nuit, jamais d'un jeton",
        "SemosCharterAcceptance" => "accord à la charte Semos (ISC-1600) — le sien se lit dans GET /my/semos (charter) ; accepter est un geste personnel du membre dans My Semisto, qu'aucune prise d'identité ni aucun jeton ne fait à sa place",
        "SemosOutlet"         => "débouché Semos d'un pôle (config, ISC-1607) — /hub_settings/semos_outlets (admins) ; l'achat est un geste du membre dans My Semisto (session Member, confirmation explicite P33), que l'API — des comptes User — ne sert pas",
        "Notebook"              => "carnet PDF écrit par des membres (2026-10-23) — /hub_settings/notebooks (admins : déposer, décrire, nommer les auteurs, mettre en ligne) ; les membres le lisent dans My Semisto (session Member), que l'API — des comptes User — ne sert pas",
        "NotebookAuthor"        => "auteur d'un carnet (un Member, ordonné) — servi par /hub_settings/notebooks (author_ids)",
        "NotebookTeamMember"    => "rôle éditorial d'un membre pour les carnets du hub (relecteur, graphiste — 2026-10-23) — /hub_settings/notebook_team (admins)",
        "NotebookRequest"       => "sujet de carnet demandé par un membre (phase 2, 2026-10-23) — posé et voté dans My Semisto (session Member) ; les admins le lisent et le résolvent par /hub_settings/notebook_requests",
        "NotebookRequestVote"   => "vote d'un membre pour une demande de carnet (My Semisto) — compté par /hub_settings/notebook_requests (votes) et détaillé par GET /hub_settings/notebook_requests/{id} (voters)",
        "NotebookThank"         => "merci d'un lecteur à un carnet (0,1 Semos vers les auteurs, My Semisto, session Member) — compté par /hub_settings/notebooks (thanks) ; les transferts sont dans /my/semos/entries",
        "MissionPhoto"       => "photo légendée d'une mission (2026-11-03), servie dans le JSON de sa mission (`GET /missions/:id`, `photos`)",
        "MissionOutcome"     => "résultat attendu d'une mission (2026-11-03), servi dans le JSON de sa mission (`GET /missions/:id`, `outcomes`)",
        "MissionIndicator"   => "indicateur d'impact facultatif d'une mission (2026-11-03), servi dans le JSON de sa mission (`indicators`)",
        # ISC-1611 (2026-11-04) — l'API complète des Food Forest Heroes : ce qui
        # vit autour d'une mission se lit dans son JSON et s'écrit par ses gestes.
        "MissionAssignment"  => "l'équipe d'une mission (ISC-1611), servie dans son JSON (`team`, `past_heroes`) ; confier une mission reste un geste d'admin dans My Semisto, car le membre accepte lui-même son engagement (note d'organisation), puis pause, relais et retrait sont des gestes d'écran",
        "MissionUpdate"      => "nouvelle du mois d'une mission (ISC-1611), servie dans son JSON (`updates`) et postée par POST /missions/{id}/updates",
        "MissionVote"        => "soutien d'un membre à une idée de mission (ISC-1611), compté dans son JSON (`votes_count`, `voted`), posé et retiré par POST/DELETE /missions/{id}/vote",
        "MissionThank"       => "merci d'un membre à un Hero (ISC-1611), compté dans le JSON de la mission (`thanks_count`) et dans GET /my/heroes, dit par POST /missions/{id}/thanks",
        "CommunePosition"    => "cache du point de chaque commune, géocodé sur son seul nom par le flux de géocodage des membres (profil, passe de nuit) ; servi arrondi dans la `position` de GET /my/directory, jamais écrit par un jeton",
        "MemberBadge"        => "badge d'un membre (ISC-1611), servi par GET /my/heroes (`badges`) ; il se gagne par les gestes, jamais par un jeton",
        "HeroMonthVote"      => "voix pour le Hero du mois (ISC-1611) : un vote secret entre membres du 1er au 7, geste personnel dans My Semisto, dont seul le résultat se publie (lu dans « Le rendez-vous de la semaine »)",
        "MissionInterest"    => "« Ça m'intéresse » d'un membre pour une mission (2026-11-03), servi dans le JSON de sa mission (`interests`) ; lever la main est un geste du membre dans My Semisto",
        "MarketplaceModerator" => "modérateur de la marketplace d'un hub (2026-10-28) — désigné par les admins dans Réglages › Marketplace ; il valide ou retire les annonces dans My Semisto",
        "MarketplaceReward"   => "récompense de 0,1 Semos d'une annonce validée (2026-10-28), versée par le pot commun ; elle se lit dans le registre Semos (écriture pot_payout)",
        "PlaybookPageAuthor"      => "auteur d'une page du Playbook — lu dans `playbook_page.authors` de GET /recordings/{id} ; posé par la page elle-même (qui écrit devient auteur)",
        "PlaybookChapterCoauthor" => "co-auteur d'un chapitre du Playbook, accordé par un admin du hub à l'écran — lu dans `playbook_chapter.coauthors` de GET /recordings/{id}",
        "PlaybookPageVersion"     => "version d'avant d'une page du Playbook, écrite par `PlaybookPage#revise!` (écran et PATCH /recordings/{id}) — lue dans l'historique de la page",
        "PlaybookRead"            => "« J'ai lu » d'une page clé du Playbook — geste personnel à l'écran, compté pour les admins sur la page",
        "NotebookRead"          => "ouverture d'un carnet dans la liseuse My Semisto (session Member) — lue en agrégat par /hub_settings/notebooks (reads, readers) et en détail par GET /hub_settings/notebooks/{id} (readers)",
        "SemosRedemption"     => "bon Semos (ISC-1607) — lu, remis et annulé par /hub_settings/semos_redemptions (admins) ; il naît de l'achat du membre dans My Semisto, jamais d'un jeton",
        "ContributionRule"    => "règle de contribution d'un pôle au pot commun (config) — lue dans GET /poles (contribution_rules), écrite par /hub_settings/poles/{pole_id}/contribution_rules (admins)",
        "ContributionClosing" => "clôture du bilan d'une activité (instantané du partage entre pots) — posée et retirée par /academio/activities/{activity_id}/closing, lue dans finances.contribution et sommée par GET /financio/pots",
        # Modèles de liste : configuration Adminland, comme les modèles de projet.
        # Ce qu'ils produisent — la liste et ses tâches — est déjà joignable par
        # l'API : ce sont des recordables ordinaires dès qu'ils sont déposés.
        "TodolistTemplate"     => "modèle de liste (config du hub) — /hub_settings/todolist_templates (admins) ; ce qu'il dépose est un recordable ordinaire",
        "TodolistTemplateItem" => "ligne d'un modèle de liste (config Adminland)",
        # Parité interface ↔ API (2026-10-05) — ces quatre référentiels SONT
        # joignables, sous `/academio/*` (scope academio), mais pas comme une
        # ressource CRUD du registre : la lecture vit dans `ReferentialsController`
        # (actions `types`/`locations`, pas `index`) et les congés se posent en
        # PÉRIODES, pas jour par jour.
        "TrainingLocation" => "référentiel hub-scopé Academio — lieux de formation ; servi par /academio/locations (lecture + écriture)",
        "TrainingLocationPhoto" => "photo légendée d'un lieu de formation (2026-12-30), servie et écrite avec son lieu (`photos` de /academio/locations/{id} et /my/academy/directory/venues/{id})",
        "TrainingType"     => "référentiel hub-scopé Academio — types d'activité ; servi par /academio/types (lecture + écriture)",
        "WorkflowStep"     => "référentiel hub-scopé Academio — étapes du workflow d'un type ; servi par /academio/types/{type_id}/workflow (lecture + écriture)",
        "WorkflowAction"   => "tâche, email ou événement d'une étape — servi par /academio/types/{type_id}/workflow (actions de l'étape)",
        "WorkflowRun"      => "échéance du workflow d'une session (journal de l'automate) — servi par /participant_lists/{participant_list_id}/workflow (lecture + gestes)",
        "SessionProgramItem" => "a moment of an Academy session's programme: read at /my/academy/sessions/{id}/program, written at /projects/{project_id}/program_items",
        "TrainingHoliday"  => "référentiel hub-scopé — congés scolaires (Paramètres du hub, calendrier global) ; servi par /academio/holidays, en périodes",
        "IdeaNote"         => "référentiel hub-scopé Academio — carnet d'idées ; servi par /academio/ideas (+ promote)",
        "InterestTest"     => "the public question about an idea (2027-01-02): read at /my/academy/ideas/{id}/interest, written at PUT /academio/ideas/{id}/interest_test",
        "InterestAnswer"   => "one person's answer to an interest test, born of the public page /interest/:token, never of a token; its e-mail never leaves the server, the rest is read at /my/academy/ideas/{id}/interest",
        "PromoCode"        => "référentiel hub-scopé Academio — codes promo des inscriptions ; servi par /academio/promo_codes (lecture + écriture)",
        "PromoCodeActivity" => "jointure code promo ↔ activité — servie par /academio/promo_codes (activity_ids)",
        "GiftVoucherKind" => "référentiel hub-scopé Academio (2026-12-09) : types de bon-cadeau ; lus par /my/academy/gift-vouchers, écrits par /academio/gift_voucher_kinds",
        "GiftVoucher" => "bon-cadeau Academy (2026-12-09) : naît de l'achat public /gift-vouchers/:hub, jamais d'un jeton ; lu par /my/academy/gift-vouchers, gestes /academio/gift_vouchers/{id}/deliver et /cancel",
        "GiftVoucherOrder" => "commande entreprise de bons-cadeaux (2026-12-15) : naît de la commande publique /gift-vouchers/:hub/business ; lue par /my/academy/gift-vouchers (commandes), gestes /academio/gift_voucher_orders/{id}/invoice et /cancel",
        "Poll"             => "référentiel hub-scopé Academio — sondages (dates ou réponses libres) ; servi par /academio/polls (lecture + écriture, close/reopen)",
        "PollItem"         => "créneau ou question d'un sondage — servi par /academio/polls (items)",
        "PollInvitation"   => "membre invité à un sondage (rappel My Semisto) — servi par /academio/polls (member_ids)",
        "PollResponse"     => "réponse à un sondage — lue par GET /academio/polls/{id} ; elle naît de la page publique /poll/:token (lien ouvert, nom seul), jamais d'un jeton",
        "PollAnswer"       => "réponse sur un créneau ou à une question — lue dans GET /academio/polls/{id} (responses.answers)",
        "ExperienceSlot"   => "référentiel hub-scopé Academio — créneaux Semisto Experience ; servi par /academio/experience_slots (lecture + écriture)",
        "ExperienceTrainer" => "référentiel hub-scopé Academio — formateur Semisto Experience invité (un Contact) et son lien ; servi par /academio/experience_trainers",
        "ExperienceAgreement" => "référentiel hub-scopé Academio — convention Semisto Experience versionnée ; servie par /academio/experience_agreements",
        "TrainingMessage"  => "email écrit aux participant·es d'une session Academy (depuis formations@) — servi par /participant_lists/{id}/messages (lecture, envoi, retry) ; il ne se modifie ni ne se supprime une fois envoyé",
        "TrainingMessageRecipient" => "destinataire d'un TrainingMessage (reçu, rattrapage ou décoché) — lu dans GET /participant_lists/{id}/messages/{id} (recipients) ; le rattrapage passe par POST /participants/{id}/catch_up_messages",
        "ExperienceBroadcast" => "email groupé d'un formateur Semisto Experience à ses inscrits — écrit depuis son espace My Semisto (portail membre, session Member), hors API privée",
        "ExperienceRelay" => "adresse relais d'une inscription Semisto Experience (messagerie formateur ↔ inscrit, adresses masquées) — servie par Action Mailbox et l'espace My Semisto du formateur, hors API privée",
        "ExperienceMessage" => "message passé par le relais Semisto Experience — lu et écrit par le formateur dans My Semisto (session Member), reçu par Action Mailbox, hors API privée",
        "ExperienceShareRule" => "référentiel hub-scopé Academio — répartition datée du bénéfice net d'une session Semisto Experience (formateur / pot Academy / pot d'un projet) ; servie par /academio/experience_share_rules",
        "ExperienceProposal" => "proposition hub-scopée d'un formateur sur une date Semisto Experience ; lue et tranchée (select/decline) par /academio/experience_proposals, déposée par le lien public du formateur",
        "CashAccount"      => "référentiel hub-scopé Administratio — comptes de trésorerie / caisse (finances, inc. 1)",
        "Shop::Product"    => "référentiel hub-scopé Administratio — produit du comptoir (prix TTC, TVA, stock) (comptoir, 8.3b)",
        "Shop::Sale"       => "vente hub-scopée Administratio — comptoir → recette(s) + caisse (comptoir, 8.3b)",
        "Shop::SaleItem"   => "ligne de vente comptoir — snapshot produit, annexe de Shop::Sale (comptoir, 8.3b)",

        # -- Nurserio : pépinière (commandes + paniers, P.1) --------------------
        "Nursery::OrderLine" => "ligne de commande hub-scopée Nurserio — snapshot dénormalisé, exposée via sa commande (P.1)",
        "Nursery::PlantList" => "liste de plants publiée par la pépinière : lue par /my/nursery (membres en ordre de cotisation), publiée d'un bloc par PUT /nursery/plant_list",
        "Nursery::Cart"      => "panier serveur member-scopé (My Semisto) — volatil, se transforme en commande au checkout, hors API polymorphe (P.2)",
        "Nursery::CartItem"  => "ligne de panier member-scopée (My Semisto) — volatile, hors API polymorphe, source des lignes de commande (P.2)",
        "TrainingPackItem" => "jointure pack×tarif (composition d'un pack, exposée via son pack recordable, Academio Phase 6b.2)",
        "Tag"          => "tag CRM (config)",
        "Tool"         => "outil au dock d'un projet (config) — lu dans ProjectResource#tools, installé par POST /projects/{id}/tools, réglé/retiré par PATCH/DELETE /projects/{project_id}/tools/{id} et réagencé par PATCH /projects/{project_id}/tools/reorder ; pas de ressource CRUD propre à la racine (un outil n'existe que dans le dock de son projet)",
        "PublicLink"   => "lien public tokenisé (partage sortant)",
        "NeedleUpdate" => "point Needle/Mission Control (annexe projet)",
        "Note"         => "note perso (My Bar)",
        "CheckinOptout" => "opt-out d'une question de check-in (préférence)",
        "QuestionParticipant" => "sélection des interrogés d'une question de check-in (1051 §3.2) — annexe du recording Question, exposée via lui",

        # -- Membres ASBL : adhésion & cotisations (Epic #355) -----------------
        # Référentiels hub-scopés (patron Expense) : pas des recordables, hors API
        # polymorphe. Surface API dédiée à cadrer avec Administratio Membres (P2/P3).
        "MembershipTypeChange" => "journal de type d'un enrollment (adhérent/effectif) — annexe de MemberEnrollment, exposé via lui (Epic #355, P1)",

        # -- Import legacy (technique) -----------------------------------------
        "LegacyRef"           => "mapping technique d'import (ISC-226)",
        "LegacyUnresolvedRef" => "FK d'import non résolue (ISC-227)",

        # -- Planto : annexes de fiche (exposées imbriquées dans genre/espèce/variété)
        "Plant::CommonName"  => "nom vernaculaire — exposé imbriqué dans la fiche botanique (Phase 7)",
        "Plant::Reference"   => "référence bibliographique — exposée imbriquée dans la fiche botanique (Phase 7)",
        "Plant::Photo"       => "photo de fiche (ActiveStorage/URL) — exposée imbriquée dans la fiche (Phase 7)",
        "Plant::Note"        => "note de terrain — exposée imbriquée dans la fiche botanique (Phase 7)",
        "Plant::Contributor" => "contributeur du catalogue — annexe d'attribution des photos/notes (Phase 7)",
        # Une proposition n'est pas une donnée du catalogue : c'est l'état d'une
        # relecture en cours, attachée à sa fiche. Acceptée, elle EST la valeur
        # de la fiche (déjà exposée par /plant/species) ; refusée, elle ne dit
        # plus rien. Rien à lire hors de la fiche, donc rien à exposer à part.
        "Plant::Suggestion"  => "proposition de Nova en attente de relecture (ISC-803) — lue et tranchée par /plant/suggestions (accept, reject, accept_confident ; scope planto pour trancher)",
        # Base de données botanique du portail : surface MEMBRE (session Member,
        # cookie dédié), pas la surface hub à token. Une palette n'a de sens que
        # pour le membre qui la compose ; l'exposer à l'API du hub reviendrait à
        # ouvrir le travail personnel des membres à tout porteur de token.
        "Plant::Palette"      => "palette végétale personnelle (My Semisto) — surface membre, hors API hub",
        "Plant::PaletteEntry" => "ligne de palette (My Semisto) — hérite le member-scope de sa palette",
        "Plant::PaletteShare" => "partage de palette entre membres (My Semisto) — surface membre",
        "Plant::Comment"      => "commentaire de membre sur une fiche — exposé imbriqué dans la fiche (My Semisto)",
        "Plant::Thumb"        => "pouce levé d'un membre sur une fiche — surface portail, agrégé dans la fiche (My Semisto)",
        "Plant::Specimen"     => "plant réellement mis en terre — agrégé dans la fiche (« Observé chez nous »), importé du legacy"
      }.freeze

      # Ensemble des noms de classes classées (recordable ∪ registre ∪ exclu).
      def self.classified = Recording::RECORDABLE_TYPES + RESOURCES.keys + EXCLUDED.keys + PENDING.keys
    end
  end
end
