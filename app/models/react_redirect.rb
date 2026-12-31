# Les pages v1 (Hotwire) dont l'écran React existe déjà redirigent vers lui (Academio, Contacto,
# Administratif, Compte, Réglages du hub, Projets et leurs outils, écrans transverses, calendrier,
# recherche, Réseau, Playbook, portail My Semisto). Cette table est la liste des actions GET qui
# redirigent par `redirects_to_react` : chaque entrée dit, pour une action v1 qui rend une PAGE,
# le chemin React équivalent et les paramètres qu'on emporte (id, filtres, onglet). Elle n'est PAS
# la liste de toutes les redirections : environ 45 actions GET (45 comptées à l'audit du 2026-12-11) redirigent vers `/app` sans y passer, et
# `react_redirects_test.rb` ne les parcourt donc pas (voir « Hors table » plus bas). Les
# contrôleurs v1 appellent `redirects_to_react` APRÈS leur garde
# (grant de la lentille, recherche de l'élément dans le hub courant) : un refus
# reste un refus, et un id inconnu ou d'un autre hub reste un 404, jamais une
# redirection qui révélerait qu'il existe.
#
# Ne figurent PAS ici, et restent servies par la v1 : les écritures (POST, PATCH,
# DELETE), les exports et fichiers, les fragments Turbo et les pages ouvertes depuis
# un e-mail sans connexion. Un contenu riche que l'éditeur de l'app ne sait pas relire (vidéo, cadre
# intégré, filet, pièce qui n'est pas un fichier ; les fichiers joints, eux, traversent l'éditeur)
# garde la page v1 servie, mais ces pages redirigent bel et bien, avec leur condition : dans la table
# `types#edit`, `contacts#edit`, les modifications du Playbook, `notebooks#edit` et `projects#edit`
# (`RichEditor.readable_back_with_attachments?`) ; hors table `cards#edit`, `cloud_links#edit`,
# `documents#edit`, `messages#edit` (`RecordingThread.editable_source_with_attachments?`, la note vocale de
# `documents#edit` et de `messages#edit` garde aussi la v1) et `drafts#edit` (`RichEditor.relisible?`).
# Academy : le carnet d'idées et les codes promo
# (liste, « nouveau », fiche), le workflow d'un type, l'édition d'un contact de l'annuaire, le gabarit
# d'un type (`types#edit`, sauf des notes que l'éditeur ne sait pas garder : vidéo, cadre intégré, la page v1 reste alors servie) et les tâches (`tasks#index`) sont ici, comme les Documents (`academio/documents#show`,
# le coffre du projet « maison » du pôle : racine, dossier, tri, type et extension ; l'écran React fait naître le dossier « Espace formateur » par son
# propre geste, la redirection n'écrit rien) et la fiche d'une inscription à une session (`participants#edit`). Restent servis, côté Academy : `?ancienne=1`
# (la page des Documents, que mesurent les sondes de la lentille, et la fiche d'inscription), un dossier des Documents que l'écran React ne lit pas
# (corbeille, hors coffre visible).
# Portail My Semisto (`my_semisto/*`) : l'écran React s'ouvre par la session du portail
# (`MemberApiToken`). Un envoi direct de fichier se réserve au nom du MEMBRE (`ApiDirectUpload`,
# `MEMBER_PURPOSES`) : le profil (photo), la page d'une mission et son formulaire, les formulaires
# d'annonce, la page d'activité du formateur (documents) et les justificatifs de frais redirigent donc,
# avec `?ancienne=1` pour garder la page v1 servie (les bancs qui la lisent). Il en va de même de la
# fiche d'une activité pour un formateur qui peut déposer (`academy#show`, `DepotDocuments`), de la
# liste des carnets quand la personne a une proposition en brouillon (le manuscrit se dépose dans
# `Carnets.tsx`, usage `notebook_manuscript`), de l'atelier des carnets pour qui peut publier (le PDF
# se dépose par l'usage `notebook_pdf`, réservé à un admin de hub ou à un graphiste) et de la
# marketplace filtrée par moyen de paiement (`pay`) ou « validées seulement » (`validated`), que
# l'écran React et `MemberMarketplace` portent comme la v1. Le téléchargement d'un manuscrit par
# l'atelier (`notebook_workshop#manuscript`) est un fichier : il reste servi. Restent en v1 : la
# pépinière, « Mon jardin », la base botanique et, sur l'adresse dédiée du portail, tout (l'app n'y
# est pas servie). Pendant une prise d'identité, TOUT le portail garde sa page v1
# (`possible_react_redirect?` : `!on_dedicated_host? && !impersonating?`), pour que le bandeau et
# le refus des gestes en son nom restent ceux du membre ; `?ancienne=1` ne vaut que pour les pages
# listées ci-dessus et pour `profile`, `missions#new`, `#show`, `#edit`, `marketplace#new` et `#edit`,
# `trainer#show` et `experience#expenses`.
# Administratif : les listes et les fiches (en page) de Dépenses et de Recettes sont ici, avec leur « nouveau »
# (copie `duplicate`, mouvement `depuis`, retour au Rapprochement) et leur « modifier » (le tiroir en mode `modifier`) ;
# le Rapprochement (filtres, onglets, mouvement choisi) et les Mouvements (liste, fiche, « nouveau », « modifier ») aussi.
# Les panneaux (Turbo Frame `document_modal`, modale `reconcile_modal`) restent servis. « Ajouter un membre » (tiroir de Membres), la liste des Membres (tiroir du membre, bandeau des demandes, envois groupés) et le listing annuel des clients de
# TVA (page React ; son fichier XML reste servi) redirigent. La page TVA d'un trimestre (`tva#show` : grilles, régularisations,
# pièces corrigées en ligne, dépôt) redirige aussi ; le fichier Intervat, le listing XML et les gestes (POST, PATCH, DELETE) restent servis.
# La fiche d'un exercice (`fiscal_years#show`) et son annexe (`#annex`) redirigent vers le tiroir de l'écran
# Exercices (contrôles, clôture, comptes annuels, approbation).
# La Caisse (`caisse#show`, structure et exercice retenus par la garde) et la LISTE des Fournisseurs (filtres, rôles, tri,
# contact ouvert) redirigent aussi. La liste des Exercices, l'Échéancier (obligations écartées « pour toujours » comprises),
# les Subsides, les Factures de vente (liste, fiche, « nouvelle » dupliquée ou préremplie depuis une recette, « modifier » d'un
# brouillon) et les Frais km (liste, fiche, « modifier » et « marquer payée », qui ouvrent le tiroir sur ce geste) redirigent aussi.
# Le PDF d'une facture, son envoi, « Marquer comme envoyée », les gestes (POST, PATCH, DELETE), les panneaux (Turbo Frame) et les
# fichiers restent servis. Le Rapprochement, les Mouvements et les formulaires « nouvelle » et « modifier » des dépenses et des
# recettes redirigent aussi. L'Échéancier garde sa page v1 sur `?ancienne=1` : les sondes de la lentille Administratif (barre,
# cadre, My Bar) la mesurent là. La vente du comptoir (« nouvelle », « modifier » : le tiroir de Ventes), le « modifier »
# d'une AG et d'un produit (et le « nouveau » produit), le « nouveau » du barème et, pour un membre, la promotion de contacts
# (page React), le changement de type, la cotisation payée, le registre (domicile, sortie) et ses adresses (gestes du tiroir
# du membre, `?intent=`) redirigent aussi. Restent servis les panneaux (Turbo Frame) de ces pages et, quand un formulaire v1
# est refusé (échec de `create` ou de `update`), le formulaire qui le réaffiche avec son erreur : les pages d'Administratif
# encore servies en GET sont l'Échéancier en `?ancienne=1` et ces panneaux.
# Réglages du hub : les groupes, les outils, les projets, les congés scolaires, les types de
# réunion (liste et fiche : l'écran React n'a pas de page par type), Nova (savoirs et dépôts), les
# modèles de liste (liste et fiche), les débouchés Semos redirigent aussi, comme la corbeille, les modèles de projet
# (actifs et archivés), la réassignation (`person_id` et `project_id` s'emportent, retrouvés dans le hub), les carnets
# (`new`, `show`, et `edit` quand la description tient dans l'éditeur), `nova_skills#new` et `#edit`, le tableau de bord
# (ses tuiles sont celles de l'écran React) et les sous-pages d'un événement (formulaire d'inscription, pointage, prochaine
# édition, « Créer la page »). `?ancienne=1` garde servis le tableau de bord, les deux pages Nova et `network/nova_skills#edit`
# (les sondes des lentilles et le banc Lexxy `hub_settings_nova_knowledge_test`). « Modifier » un contact, un chapitre ou une page
# du Playbook redirige tant que le texte tient dans l'éditeur de l'app (`RichEditor.readable_back_with_attachments?`).
# Les personnes (liste et étape « dans quels projets ? » après une invitation) redirigent aussi, de même que les
# catégories financières du hub (un écran de hub aux seuls gestes de la v1, sans le grant `administratio`), la fusion de
# personnes du hub (écran distinct de celui du réseau), le sélecteur de hub `/hubs` (sauf pour une personne sans aucun hub, que l'app ne sait pas lire, et `?ancienne=1`), les réglages d'un outil Chat ou Calendrier
# et un outil Participants vide hors formation (il ouvre l'accueil du projet). Un outil Participants qui porte des données et la fiche d'une de ses inscriptions ouvrent `/app/projects/:projet/participants/:liste` (et `.../inscriptions/:id`) ; restent en v1 `?ancienne=1`, le cadre Turbo, un gabarit, le Builder et un outil éteint.
# Projets et leurs outils (lots 1 à 5) : la page d'un lien cloud, d'un message, d'un document, d'un
# fichier, d'une colonne, d'une carte, d'une rétrospective et d'un transfert d'e-mail, les composeurs
# de message, de document, de lien cloud et de rétrospective, la colline (réglages, historique) et le
# choix d'un modèle de liste. Ce sont des pages d'un RECORDING : `redirects_recording_to_react` ne
# redirige que si `LinkV2` dit que l'écran React le lit (outil allumé, premier outil Tâches) et
# que le projet n'est pas une session Academy. Un document ou un dossier de coffre exige de plus
# `redirects_vault_recording_to_react` : l'écran React ne lit que ce qui remonte, hors corbeille, jusqu'à
# la racine d'un coffre visible (la page d'un événement, un document à la corbeille restent en v1). La page
# d'un fichier (`uploads#show`) suit la même règle ; `?ancienne=1` la garde servie (les bancs), mais l'écran
# React n'y mène plus : ses notes passent par l'éditeur et le remplacement d'un fichier par l'envoi direct
# `project_upload`, jusqu'à 5 Go. `documents#edit` et `messages#edit` restent servis pour une note vocale
# ou une pièce non-fichier. « Nouveau projet » (sauf depuis une
# lentille : `return_to`, `training_type_id`) et l'annuaire des projets (la vue « Tous les projets » de l'écran, groupée par
# dossier puis par type) redirigent aussi. La page d'un projet `projects#show` redirige vers son accueil React (barre permanente, étoile, Chat, ajout d'outil, gestes) sauf gabarit, session Academy
# et `?ancienne=1`. L'accueil `projects#index` (la racine `/`) redirige aussi, sauf `?ancienne=1` (la page v1, que mesurent les sondes des lentilles et les bancs de la barre permanente). Restent servis : les composeurs d'événement dans la modale Turbo du calendrier
# v1 (`?ancienne=1`) et les fragments Turbo. La page pleine `schedule_entries#new` et `#edit` redirige
# elle aussi, sauf pour un calendrier qui n'est pas une cible du composeur (projet archivé ou gabarit),
# un événement que l'API ne lit pas, `?ancienne=1` et un cadre Turbo. La racine Messages (tri, filtre,
# catégorie), l'écran « Modifier les catégories… » (racines d'outil, 1/3), la racine Tâches (filtre, racines d'outil, 2/3) et la racine Docs et ses dossiers (tri, type, extension, racines d'outil, 3/3) redirigent aussi ; `?ancienne=1` les garde servies. Les racines du tableau de cartes, de la
# boîte de transferts et des rétrospectives, la page d'une liste et d'une tâche, les composeurs de colonne, de carte et de colline, le
# reporting d'un projet, ses réglages (sauf une description que l'éditeur ne garde pas), et « Modifier mes heures » redirigent aussi (lot 6) ;
# `?ancienne=1` garde ces pages v1 servies (sondes des lentilles et bancs), comme le cadre Turbo d'une modale.
# Écrans transverses du hub : « Tout » (le lanceur et ses quatre écrans, Messages, Fichiers, Tâches et Commentaires, avec le filtre par personne), les Rapports
# (accueil, à venir, en retard, non assignées, débit borné à 7, 30 ou 90 jours, heures), Mon activité, Mes signets et
# Mes heures (préréglage ou plage libre) redirigent via `redirects_hub_screen_to_react`, qui garde la page v1 servie sur
# `?ancienne=1` (les bancs v1 la lisent là).
# Mes tâches (`my_tasks#index`, avec ses « Terminées ») et « Ce que j'ai confié » (`my_tasks#assigned`) redirigent vers
# `/app/my/tasks` : pastilles des assignés, « Voir le message » d'un rappel gardé de côté, réouverture d'un rappel terminé,
# table et colonne d'une carte, groupement projet puis liste avec la pastille du pôle, périmètre, total, comptes et date
# d'achèvement sont à l'écran. Le compte rendu d'un geste v1 (`flash[:task_moved]`, `flash[:notice]`) traverse la redirection
# (`SpaController#with_metas`). La popup de la barre (`my_tasks#popup`) et les gestes restent servis. Restent servis aussi : le CSV de
# Mes heures, les tiroirs et la popup de la barre permanente, et tous les gestes.
# La recherche (`search#index`) redirige vers `/app/search` avec tous ses filtres (outil, tri, période, personne, chats,
# archivés, projets, projet courant), ses sections (projets, contenus, conversations, contacts) et le hub de la session ; son panneau
# de saut (`mode=jump`, le ⌘J) reste servi, comme `?ancienne=1` et un cadre Turbo.
# Le calendrier du hub (`/calendar`, le calendrier d'un projet `/schedules/:id`, `/my/events`, et le composer en page pleine
# `/calendar/new`) redirige vers l'Agenda React, qui porte la couche des tâches datées, le filtre par personne, le filtre texte,
# les projets et les favoris, « À venir », l'abonnement iCal, « + Ajouter » sur chaque jour, la phrase de saison et les
# événements en cours ; `?ancienne=1` garde la page v1 (les bancs qui la lisent), comme la modale Turbo
# du composer, le flux iCal et la création.
#
# Hors table : ces actions GET redirigent vers `/app` sans passer par `ENTREES`, soit par `LinkV2` ou
# `to_react_screen` (`academy_session_v2_path`), soit par un `redirect_to` explicite :
#   · Académie et sessions : `trainings#edit`, `training_documents#index` et les sous-pages de
#     `participant_lists/*` (aperçu, retours, finances, workflow, messages, jour J, présences,
#     réponses, e-mails, tâches : `to_react_screen`, `academy_session_v2_path`) ;
#   · accueils et listes : `activity#index`, `administratio/home`, `overview`, `network/home`,
#     `network/hubs` (3), `network/impersonations`, `network/nova_skills#index` et `#new`,
#     `projects#archived`, `#archives`, `#trash`, `projects/people#show`, `projects/activity#show`,
#     `governance#show`, `board_mandates#new` et `#edit` (`governance_v2_path`) ;
#   · fiches et éléments : `questionnaires#show`, `questions#show`, `schedule_entries#show`,
#     `projections#show`, `transcripts#show` et `#voices`, `notes#show`, `drafts#index` et `#edit`,
#     `cards#edit`, `cloud_links#edit`, `documents#edit`, `messages#edit`, `hill_chart_snapshots#show`
#     (`LinkV2`).
# `test/integration/react_redirects_test.rb` parcourt toutes les clés de cette table, sauf les
# `my_semisto/*` (testées par `portal_redirects_test.rb` et `portal_redirects_uploads_test.rb`)
# et `academio/experience_conversations#show` (testée à part), et aucune des actions « hors table ».
module ReactRedirect
  ACADEMY = "/app/academy".freeze
  CONTACTS = "/app/contacts".freeze
  ACCOUNT = "/app/account".freeze
  SETTINGS = "/app/hub/settings".freeze
  SIMPLE_SETTINGS = "/app/hub/settings".freeze
  SCHOOL_HOLIDAYS = "/app/school-holidays".freeze
  ADMINISTRATION = "/app/administration".freeze
  # Single home for everyone (team and portal). Depth screens stay under `/app/member/…`.
  HOME = "/app".freeze
  MEMBER = "/app/member".freeze
  SEMOS = "/app/semos".freeze
  MARKETPLACE = "/app/marketplace".freeze
  NEWS = "/app/news".freeze
  MEETINGS = "/app/meetings".freeze
  PROJECTS = "/app/projects".freeze
  EVENTS = "/app/events".freeze
  EVERYTHING = "/app/everything".freeze
  TASKS = "/app/my/tasks".freeze
  FIGURES = "/app/finances".freeze
  COLLECTIVE_TASKS = "/app/tasks".freeze
  AGENDA = "/app/agenda".freeze
  SEARCH = "/app/search".freeze
  # Les paramètres d'une liste de pièces (Dépenses, Recettes), les mêmes des deux côtés ;
  # `filters=none` dit « liste volontairement sans filtre » (la mémoire ne la remplace pas).
  RECORDS_LIST = %w[structure_id fiscal_year status q quarter pole_id project_id receipt amount_min amount_max record filters].freeze

  # « controller#action » => ->(params, id) { chemin React }
  ENTRIES = {
    # --- Academio (lentille Academy) -------------------------------------------
    "academio/home#index" => ->(_p, _id) { ACADEMY },
    "academio/activities#index" => ->(p, _id) { with_params(ACADEMY, p, "start") },
    "academio/activities#show" => ->(_p, id) { "#{ACADEMY}/types/#{id}/sessions" },
    "academio/activities#new" => ->(p, _id) { with_params("#{ACADEMY}/sessions/new", p, "type" => "training_type_id") },
    "academio/reporting#show" => ->(_p, _id) { "#{ACADEMY}/reporting/occupancy" },
    "academio/finances#show" => ->(_p, _id) { "#{ACADEMY}/reporting/finances" },
    "academio/locations#index" => ->(p, _id) { "#{ACADEMY}/directory/venues#{"/new" if p["new"].present?}" },
    "academio/locations#edit" => ->(_p, id) { "#{ACADEMY}/directory/venues/#{id}/edit" },
    "academio/types#index" => ->(_p, _id) { "#{ACADEMY}/types" },
    "academio/types#new" => ->(_p, _id) { "#{ACADEMY}/types/new" },
    # Le gabarit d'un type : la fiche React (formulaire, modèle de coûts, suppression). `?return_to=activity` (ouvert depuis
    # la page de l'activité) s'emporte : le fil, « Annuler » et l'enregistrement y ramènent. Le type est celui du hub (404 sinon).
    "academio/types#edit" => ->(p, id) { p["return_to"] == "activity" ? "#{ACADEMY}/types/#{id}?return_to=activity" : "#{ACADEMY}/types/#{id}" },
    # Les tâches d'Academy : `session_id` (la session que la garde a retrouvée parmi les projets ouverts) et `filtre=miennes`.
    "academio/tasks#index" => ->(p, _id) { with_params("#{ACADEMY}/tasks", p, "session_id", "filter") },
    # La fiche d'une inscription à une session Academy : `id` est le participant que la garde a retrouvé, `liste` la racine
    # de sa liste de participants (la clé de la session React). Hors session, `projet` désigne le projet de l'outil Participants et la fiche s'ouvre dans ce projet.
    "participants#edit" => ->(p, id) do
      if p["project"].present?
        "#{PROJECTS}/#{p["project"].to_i}/participants/#{p["liste"].to_i}/registrations/#{id}"
      else
        "#{ACADEMY}/sessions/#{p["liste"].to_i}/registrations/#{id}"
      end
    end,
    "academio/promo_codes#index" => ->(p, _id) { p["new"].present? ? "#{ACADEMY}/settings/promo-codes/new" : "#{ACADEMY}/settings/promo-codes" },
    "academio/promo_codes#edit" => ->(_p, id) { "#{ACADEMY}/settings/promo-codes/#{id}" },
    "academio/ideas#index" => ->(p, _id) { p["new"].present? ? "#{ACADEMY}/ideas/new" : with_params("#{ACADEMY}/ideas", p, "q", "category", "tag") },
    "academio/ideas#edit" => ->(_p, id) { "#{ACADEMY}/ideas/#{id}" },
    "academio/experience_slots#index" => ->(p, _id) { with_params("#{ACADEMY}/experience", p, "year") },
    "academio/experience_slots#edit" => ->(_p, id) { "#{ACADEMY}/experience/#{id}" },
    "academio/experience_trainers#index" => ->(_p, _id) { "#{ACADEMY}/experience/trainers" },
    "academio/experience_agreements#show" => ->(_p, _id) { "#{ACADEMY}/experience/convention" },
    "academio/experience_share_rules#index" => ->(_p, _id) { "#{ACADEMY}/experience/share-rules" },
    "academio/experience_conversations#index" => ->(_p, _id) { "#{ACADEMY}/experience/messages" },
    "academio/experience_conversations#show" => ->(_p, id) { "#{ACADEMY}/experience/messages/#{id}" },
    "academio/contacts#index" => ->(p, _id) { with_params("#{ACADEMY}/directory/network", p, "q", "tag_id", "page") },
    "academio/contacts#show" => ->(_p, id) { "#{ACADEMY}/contacts/#{id}" },
    "academio/contacts#new" => ->(p, _id) { with_params("#{ACADEMY}/contacts/new", p, "role") },
    "academio/contacts#edit" => ->(_p, id) { "#{ACADEMY}/contacts/#{id}/edit" },
    # Le workflow d'un type : l'écran React est l'éditeur (étapes, actions, emails déjà en place, rôles) ;
    # `?step=` et `?new=` (étape ouverte dans le panneau v1) ne s'emportent pas, il ouvre ses formulaires à sa place.
    "academio/workflows#show" => ->(_p, id) { "#{ACADEMY}/types/#{id}/workflow" },
    "academio/participants#index" => ->(p, _id) { with_params("#{ACADEMY}/directory", p, "type_id", "session_id", "q", "page") },
    "academio/facilitators#index" => ->(p, _id) { with_params("#{ACADEMY}/directory/trainers", p, "q", "page") },
    "academio/venues#index" => ->(p, _id) { with_params("#{ACADEMY}/directory/venues", p, "q", "page") },

    # --- Contacto (lentille Contacts) ------------------------------------------
    "contacto/home#index" => ->(_p, _id) { CONTACTS },
    # La v1 dit `portal`, `sort` et `dir` ; l'écran React `acces`, `tri` et `direction`.
    "contacto/contacts#index" => ->(p, _id) { with_params(CONTACTS, p, "q", "type", "tag_id", "page", "access" => "portal", "sort" => "sort", "direction" => "dir") },
    "contacto/contacts#show" => ->(_p, id) { "#{CONTACTS}/#{id}" },
    "contacto/contacts#new" => ->(p, _id) { with_params("#{CONTACTS}/new", p, "kind") },
    "contacto/merges#new" => ->(p, _id) { with_params("#{CONTACTS}/merge", p, "contact_id", "q") },
    "contacto/duplicates#index" => ->(_p, _id) { "#{CONTACTS}/duplicates" },

    # --- Administratio (lentille Administratif) --------------------------------
    # Les paramètres de cadre (structure, exercice) sont ceux que la garde du
    # contrôleur a RETENUS (structure du hub, année), passés à `redirects_to_react`.
    "administratio/expenses#index" => ->(p, _id) { with_params("#{ADMINISTRATION}/expenses", p, *RECORDS_LIST) },
    "administratio/expenses#show" => ->(_p, id) { "#{ADMINISTRATION}/expenses?#{{ record: id }.to_query}" },
    "administratio/revenues#index" => ->(p, _id) { with_params("#{ADMINISTRATION}/revenues", p, *RECORDS_LIST) },
    "administratio/revenues#show" => ->(_p, id) { "#{ADMINISTRATION}/revenues?#{{ record: id }.to_query}" },
    # La caisse : la structure et l'exercice sont ceux que la garde a retenus (l'écran React regarde UNE caisse à la fois).
    "administratio/cash#show" => ->(p, _id) { with_params("#{ADMINISTRATION}/cash", p, "structure_id", "fiscal_year") },
    "administratio/budgets#show" => ->(p, _id) { with_params("#{ADMINISTRATION}/budget", p, "structure_id", "year") },
    "administratio/coda_imports#index" => ->(_p, _id) { "#{ADMINISTRATION}/coda" },
    "administratio/coda_imports#show" => ->(_p, id) { "#{ADMINISTRATION}/coda?#{{ import: id }.to_query}" },
    "administratio/volunteers#index" => ->(p, _id) { with_params("#{ADMINISTRATION}/volunteers", p, "structure_id", "fiscal_year", "person" => "record") },
    "administratio/structures#index" => ->(_p, _id) { "#{ADMINISTRATION}/structures" },
    "administratio/finance_categories#index" => ->(_p, _id) { "#{ADMINISTRATION}/categories" },
    # Administratio, partie 2. Un id (`piece`, ou `pole`) n'est emporté que s'il est celui
    # d'un élément que la garde a retrouvé dans le hub.
    "administratio/membership_fee_rates#index" => ->(_p, _id) { "#{ADMINISTRATION}/members/fee-scale" },
    "administratio/general_assemblies#index" => ->(p, _id) { with_params("#{ADMINISTRATION}/assemblies", p, "structure_id", "fiscal_year") },
    # « Nouvelle assemblée » est le tiroir `?record=new` de la liste ; `structure_id` est celui que la garde a retenu.
    "administratio/general_assemblies#new" => ->(p, _id) { with_params("#{ADMINISTRATION}/assemblies", p.merge("record" => "new"), "structure_id", "record") },
    "administratio/invoice_email_templates#index" => ->(_p, _id) { "#{ADMINISTRATION}/invoice-templates" },
    "administratio/invoice_email_templates#edit" => ->(p, _id) { with_params("#{ADMINISTRATION}/invoice-templates", p, "structure" => "structure_id", "pole" => "pole_id") },
    "administratio/peppol_invoices#index" => ->(p, _id) { with_params("#{ADMINISTRATION}/peppol", p, "view", "invoice") },
    "administratio/products#index" => ->(p, _id) { with_params("#{ADMINISTRATION}/products", p, "record") },
    "administratio/sales#index" => ->(p, _id) { with_params("#{ADMINISTRATION}/sales", p, "fiscal_year", "record") },
    "administratio/sales#show" => ->(_p, id) { "#{ADMINISTRATION}/sales?#{{ record: id }.to_query}" },

    # Administratio, partie 5 : le Rapprochement, les Mouvements et les formulaires des pièces. Les filtres du
    # Rapprochement (`account`, `direction`, `month`, `vue`, `tx`) sont ceux que la garde a BORNÉS au hub (voir
    # `Administratio::ToReact`), jamais ceux de la requête. « Nouvelle » dépense ou recette est le tiroir
    # `?record=new` : `duplicate` est une pièce du hub, `from` un mouvement du hub, `return_to` le Rapprochement
    # d'où l'on vient (le `return_to` v1, mappé et borné). « Modifier » est le tiroir en mode `modifier`.
    "administratio/reconciliation#show" => ->(p, _id) { rapprochement(p) },
    "administratio/transactions#index" => ->(p, _id) { with_params("#{ADMINISTRATION}/transactions", p, "fiscal_year", "q", "status", "cash_account_id", "record") },
    "administratio/transactions#show" => ->(_p, id) { "#{ADMINISTRATION}/transactions?#{{ record: id }.to_query}" },
    "administratio/transactions#new" => ->(_p, _id) { "#{ADMINISTRATION}/transactions?record=new" },
    "administratio/transactions#edit" => ->(_p, id) { "#{ADMINISTRATION}/transactions?#{{ record: id }.to_query}" },
    "administratio/expenses#new" => ->(p, _id) { with_params("#{ADMINISTRATION}/expenses", p.merge("record" => "new"), "record", "duplicate", "from", "return_to") },
    "administratio/expenses#edit" => ->(_p, id) { "#{ADMINISTRATION}/expenses?#{{ record: id, mode: "edit" }.to_query}" },
    "administratio/revenues#new" => ->(p, _id) { with_params("#{ADMINISTRATION}/revenues", p.merge("record" => "new"), "record", "duplicate", "from", "return_to") },
    "administratio/revenues#edit" => ->(_p, id) { "#{ADMINISTRATION}/revenues?#{{ record: id, mode: "edit" }.to_query}" },
    # Administratio, partie 5 : la liste des exercices ; l'échéancier ; les subsides, les factures de vente et les
    # frais kilométriques. Un id (`piece`, `fiche`) n'est emporté que s'il est celui d'un élément que la garde a
    # retrouvé dans le hub (un id d'ailleurs reste un 404, jamais une redirection).
    "administratio/fiscal_years#index" => ->(p, _id) { with_params("#{ADMINISTRATION}/fiscal-years", p, "structure_id") },
    # L'échéancier : la structure et l'exercice (l'année demandée, sinon celle de la barre) sont ceux que la garde a
    # retenus. `?ancienne=1` garde la page v1 (sondes de la lentille).
    "administratio/deadlines#index" => ->(p, _id) { with_params("#{ADMINISTRATION}/deadlines", p, "structure_id", "fiscal_year") },
    "administratio/subsidies#index" => ->(p, _id) { with_params("#{ADMINISTRATION}/subsidies", p, "structure_id", "record") },
    "administratio/subsidies#show" => ->(p, id) { with_params("#{ADMINISTRATION}/subsidies", p.merge("record" => id.to_s), "structure_id", "record") },
    "administratio/subsidies#new" => ->(p, _id) { with_params("#{ADMINISTRATION}/subsidies", p.merge("record" => "new"), "structure_id", "record") },
    "administratio/subsidies#edit" => ->(p, id) { with_params("#{ADMINISTRATION}/subsidies", p.merge("record" => id.to_s, "mode" => "edit"), "structure_id", "record", "mode") },
    # Les factures de vente : « nouvelle » est le tiroir `?record=new`, dupliqué (`duplicate`) ou prérempli depuis une
    # recette (`recette`) ; « modifier » ne s'ouvre que sur un brouillon (la garde de la v1 renvoie une émise à sa fiche).
    # Le PDF, l'envoi (Peppol, courriel), « Marquer comme envoyée » et les gestes (POST) ne redirigent jamais.
    "administratio/sales_invoices#index" => ->(p, _id) { with_params("#{ADMINISTRATION}/invoices", p, "status", "q", "record") },
    "administratio/sales_invoices#show" => ->(_p, id) { "#{ADMINISTRATION}/invoices?#{{ record: id }.to_query}" },
    "administratio/sales_invoices#new" => ->(p, _id) { with_params("#{ADMINISTRATION}/invoices", p.merge("record" => "new"), "record", "duplicate", "revenue") },
    "administratio/sales_invoices#edit" => ->(_p, id) { "#{ADMINISTRATION}/invoices?#{{ record: id, mode: "edit" }.to_query}" },
    # Les frais km : le statut, l'exercice (celui de la barre, ou `tous`) et la note ouverte sont ceux que la garde a retenus.
    # « Modifier » et « Marquer payée » sont des gestes du tiroir : `geste` l'ouvre sur eux quand la personne peut les faire.
    "administratio/mileage_claims#index" => ->(p, _id) { with_params("#{ADMINISTRATION}/mileage", p, "status", "fiscal_year", "record") },
    "administratio/mileage_claims#show" => ->(_p, id) { "#{ADMINISTRATION}/mileage?#{{ record: id }.to_query}" },
    "administratio/mileage_claims#edit" => ->(_p, id) { "#{ADMINISTRATION}/mileage?#{{ record: id, intent: "correct" }.to_query}" },
    "administratio/mileage_claims#pay" => ->(_p, id) { "#{ADMINISTRATION}/mileage?#{{ record: id, intent: "pay" }.to_query}" },

    # Administratio, partie 4 : la fiche d'un exercice est un tiroir de l'écran Exercices (`?record=`), l'annexe son
    # mode `annexe`. L'exercice est celui que la garde a retrouvé dans le hub, `structure_id` celle de l'exercice.
    "administratio/fiscal_years#show" => ->(p, id) { with_params("#{ADMINISTRATION}/fiscal-years", p.merge("record" => id.to_s), "structure_id", "record") },
    "administratio/fiscal_years#annex" => ->(p, id) { with_params("#{ADMINISTRATION}/fiscal-years", p.merge("record" => id.to_s, "mode" => "annex"), "structure_id", "record", "mode") },

    # Administratio, partie 3 : « Ajouter un membre » est un tiroir de l'écran Membres ; le listing annuel
    # des clients assujettis a sa page React (`annee` est celle que la garde a retenue ; le fichier XML,
    # lui, reste servi par la v1 et par l'API).
    # La page d'un fournisseur (contact du hub, ou nom tapé) est le tiroir de l'écran Fournisseurs
    # (`?contact=` ou `?name=`) ; `exercice` et `structure_id` sont ceux que la garde a retenus. Le
    # panneau (Turbo Frame) des listes v1 reste servi.
    # La liste : `annee` devient `exercice` (vide, `tous`), les rôles se croisent avec ceux du répertoire, le contact
    # ouvert (`piece` en v1) est celui que la garde a retrouvé dans le hub.
    "administratio/suppliers#index" => ->(p, _id) {
      base = with_params("#{ADMINISTRATION}/suppliers", p, "structure_id", "fiscal_year", "q", "sort", "direction", "contact" => "record")
      roles = Array(p["roles"]).grep(String) & AdministratioSupplier::ROLES
      roles.empty? ? base : "#{base}#{base.include?("?") ? "&" : "?"}#{{ "roles" => roles }.to_query}"
    },
    "administratio/suppliers#show" => ->(p, id) { with_params("#{ADMINISTRATION}/suppliers", p.merge("contact" => id.to_s), "structure_id", "fiscal_year", "contact") },
    "administratio/suppliers#by_name" => ->(p, _id) { with_params("#{ADMINISTRATION}/suppliers", p, "structure_id", "fiscal_year", "name") },
    # La liste des Membres : les filtres de la v1 (`membership_type`, `fee_status`, `structure_id`) et le membre ouvert
    # (`piece`) sont ceux de l'écran React. Les panneaux (Turbo Frame), les gestes et les pages de promotion restent servis.
    "administratio/members#index" => ->(p, _id) { with_params("#{ADMINISTRATION}/members", p, "structure_id", "membership_type", "fee_status", "record") },
    "administratio/members#new" => ->(_p, _id) { "#{ADMINISTRATION}/members?record=new" },
    # Les pages de geste d'un membre sont des gestes de son tiroir (`?intent=`), ouverts sur un membre du hub (la garde
    # l'a retrouvé) : le type, la cotisation payée (offerte seulement s'il y en a une à régler), le registre (domicile,
    # sortie) et la section des adresses. La promotion de contacts est la page React du même nom.
    "administratio/members#edit_type" => ->(_p, id) { "#{ADMINISTRATION}/members?#{{ record: id, intent: "type" }.to_query}" },
    "administratio/members#edit_fee" => ->(_p, id) { "#{ADMINISTRATION}/members?#{{ record: id, intent: "pay" }.to_query}" },
    "administratio/members#edit_registry" => ->(_p, id) { "#{ADMINISTRATION}/members?#{{ record: id, intent: "registry" }.to_query}" },
    "administratio/members#edit_emails" => ->(_p, id) { "#{ADMINISTRATION}/members?#{{ record: id, intent: "addresses" }.to_query}" },
    "administratio/members#from_contacts" => ->(_p, _id) { "#{ADMINISTRATION}/members/promote" },
    # « Nouvelle période » ouvre le formulaire du barème.
    "administratio/membership_fee_rates#new" => ->(_p, _id) { "#{ADMINISTRATION}/members/fee-scale?new=1" },
    # Le comptoir : « nouvelle vente » est le tiroir `?record=new`, « corriger » le mode `modifier` ; « nouveau » et
    # « modifier » d'un produit et « modifier » d'une AG sont le tiroir de leur liste (la structure de l'AG est celle que
    # la garde a retrouvée, jamais celle de la requête).
    "administratio/sales#new" => ->(_p, _id) { "#{ADMINISTRATION}/sales?record=new" },
    "administratio/sales#edit" => ->(_p, id) { "#{ADMINISTRATION}/sales?#{{ record: id, mode: "edit" }.to_query}" },
    "administratio/products#new" => ->(_p, _id) { "#{ADMINISTRATION}/products?record=new" },
    "administratio/products#edit" => ->(_p, id) { "#{ADMINISTRATION}/products?#{{ record: id }.to_query}" },
    "administratio/general_assemblies#edit" => ->(p, id) { with_params("#{ADMINISTRATION}/assemblies", p.merge("record" => id.to_s), "structure_id", "record") },
    # La page TVA d'un trimestre : structure, exercice (ou `tous`) et trimestre sont ceux que la garde a retenus
    # (jamais ceux de la requête), l'onglet des pièces et le filtre « À corriger » sont ceux de la v1. Le fichier
    # Intervat, les gestes de dépôt et de régularisation restent servis par la v1 et par l'API.
    "administratio/vat#show" => ->(p, _id) { with_params("#{ADMINISTRATION}/vat", p, "structure_id", "fiscal_year", "quarter", "tab", "to_fix") },
    "administratio/vat#listing" => ->(p, _id) { with_params("#{ADMINISTRATION}/vat/listing", p, "structure_id", "year") },

    # --- Le composer d'un événement ou d'une séance -----------------------------------
    # « Ajouter » depuis le calendrier d'un projet : le composer React, avec ce projet pour calendrier cible
    # (`target_project_id` est celui que la garde a retrouvé dans les cibles de la personne, jamais celui de la
    # requête) et le hub courant. `retour` est le calendrier de CE projet, posé par la garde (jamais celui de la
    # requête) : « Annuler » y revient, comme sur la page v1. « Modifier » : le composer de l'événement. La modale Turbo du calendrier v1
    # (`/calendar` reste servi) et `?ancienne=1` (où l'écran React renvoie pour un texte
    # d'hébergement ou de repas qui porte une pièce jointe) gardent la page v1.
    "schedule_entries#new" => ->(p, _id) { with_params("#{EVENTS}/new", p, "hub", "date", "target_project_id", "return_to") },
    "schedule_entries#edit" => ->(_p, id) { "#{EVENTS}/#{id}/edit" },

    # --- Le calendrier du hub : l'Agenda React ------------------------------------------
    # `/calendar` : la vue, le mois, « ce qui me concerne », la personne du hub, les projets que la personne lit, les pôles
    # (en clés de pastille), la recherche et « Événements / Tâches » sont ceux que la garde du contrôleur a RETENUS (jamais la
    # valeur brute de la requête). `/schedules/:id` (le calendrier d'un projet) : l'Agenda filtré sur CE projet, au mois visé.
    # `/calendar/new` en page pleine : le composer prérempli à ce jour, pour le hub courant. La modale Turbo, le flux iCal
    # (`/calendar/feed`, `/schedules/:id/ical`) et la création (POST) restent servis ; `/my/events` mène à `/calendar`.
    "calendar#index" => ->(p, _id) { with_params(AGENDA, p, "view", "date", "scope", "person", "q", "projects", "favorites", "poles", "show") },
    "calendar#new_event" => ->(p, _id) { with_params("#{EVENTS}/new", p, "hub", "date") },
    "schedules#show" => ->(p, _id) { with_params(AGENDA, p, "view", "date", "projects") },

    # --- La page d'un projet -----------------------------------------------------------
    # L'accueil React du projet (jamais un gabarit ni une session Academy :
    # voir `ProjectsController#project_has_react_home?`).
    "projects#show" => ->(_p, id) { "#{PROJECTS}/#{id}" },
    # L'accueil des projets (`/projects`) : l'écran React porte les mêmes blocs (QG, « À lire », projets mis en avant,
    # dossiers, favoris, récemment visités, personnes actives, modèles, archivés). Aucun paramètre ne voyage.
    # La racine `/` (même action, `racine` posé par `ProjectsController#index`, jamais lu de la requête) ouvre l'accueil
    # de l'app : c'est là qu'arrive qui tape my.semisto.org.
    "projects#index" => ->(p, _id) { p["racine"] == "1" ? HOME : PROJECTS },

    # --- Projets et leurs outils (lot 1) ------------------------------------------
    # `projet` est celui du RECORDING que la garde a retrouvé dans le hub (jamais celui
    # de la requête) : voir `redirects_recording_to_react`. Les réglages des listes suivies
    # sont une section de la page React de la colline (son historique reste en v1 : le ••• de
    # chaque entrée y offre « Copier le lien », que l'écran React n'a pas).
    "cloud_links#show" => ->(p, id) { "#{PROJECTS}/#{p["project"].to_i}/documents/link/#{id}" },
    "hill_charts#settings" => ->(p, _id) { "#{PROJECTS}/#{p["project"].to_i}/tasks/hill-chart#colline-reglages" },
    "todolist_template_copies#new" => ->(p, _id) { "#{PROJECTS}/#{p["project"].to_i}/tasks/templates" },

    # --- Projets et leurs outils (lot 2) --------------------------------------------
    # Même règle : `projet` est celui du recording retrouvé dans le hub. Pour un « nouveau », `id`
    # est celui du tableau, du dossier ou de l'outil où l'on écrit (l'écran React le lit en
    # `?board=`, `?folder=` ou `?board=`). Une rétro et ses post-its portent leur tableau
    # (`board`) et l'étape (`step`) que la garde a retrouvés.
    "cloud_links#new" => ->(p, id) { "#{PROJECTS}/#{p["project"].to_i}/documents/links/new?#{{ folder: id }.to_query}" },
    "card_columns#show" => ->(p, id) { "#{PROJECTS}/#{p["project"].to_i}/columns/#{id}" },
    "cards#show" => ->(p, id) { "#{PROJECTS}/#{p["project"].to_i}/cards/#{id}" },
    "retrospectives#new" => ->(p, id) { "#{PROJECTS}/#{p["project"].to_i}/retrospectives/new?#{{ board: id }.to_query}" },
    "retrospectives#show" => ->(p, id) { with_params("#{PROJECTS}/#{p["project"].to_i}/retrospectives/#{id}", p, "board", "step") },
    # L'ancre du post-it (`#retro_note_<id>`, celle de la v1) est gardée : l'écran React y fait défiler.
    "retro_notes#show" => ->(p, id) { "#{with_params("#{PROJECTS}/#{p["project"].to_i}/retrospectives/#{p["retro"].to_i}", p, "board", "step")}#retro_note_#{id.to_i}" },
    "inbox_forwards#show" => ->(p, id) { "#{PROJECTS}/#{p["project"].to_i}/forwards/#{id}" },
    # L'historique de la colline est une section de sa page React (« Historique de la progression »).
    "hill_charts#history" => ->(p, _id) { "#{PROJECTS}/#{p["project"].to_i}/tasks/hill-chart#colline-historique" },

    # --- Projets et leurs outils (lot 3 : messages) -----------------------------------
    # La page d'un message, et le composeur d'un tableau (`id` est celui du tableau : l'écran React
    # le lit en `?board=`). `projet` est celui du recording retrouvé dans le hub.
    "messages#show" => ->(p, id) { "#{PROJECTS}/#{p["project"].to_i}/messages/#{id}" },
    "messages#new" => ->(p, id) { "#{PROJECTS}/#{p["project"].to_i}/messages/new?#{{ board: id }.to_query}" },

    # --- Projets et leurs outils (lot 4 : documents) ------------------------------------
    # La page d'un document, et son composeur dans un dossier (`id` est celui du dossier : l'écran React
    # le lit en `?folder=`). `projet` est celui du recording retrouvé dans le hub.
    "documents#show" => ->(p, id) { "#{PROJECTS}/#{p["project"].to_i}/documents/document/#{id}" },
    "documents#new" => ->(p, id) { "#{PROJECTS}/#{p["project"].to_i}/documents/new?#{{ folder: id }.to_query}" },

    # --- Projets et leurs outils (lot 5 : fichiers) -------------------------------------
    # La page d'un fichier du coffre. `?ancienne=1` la garde en v1 (voir `UploadsController#show`).
    "uploads#show" => ->(p, id) { "#{PROJECTS}/#{p["project"].to_i}/documents/file/#{id}" },

    # --- Projets et leurs outils (lot 6 : pages d'outil) ---------------------------------
    # Même règle que les lots précédents (`projet` est celui du recording retrouvé dans le hub), plus les exceptions
    # de la page d'un projet : `?ancienne=1` et cadre Turbo (voir `redirects_tool_to_react`).
    # La page d'une liste et celle d'une tâche ; le tableau de cartes (`filter`, le filtre de la v1, s'emporte) ; la
    # boîte de transferts et la liste des rétros (`board` : le tableau de rétros que la garde a retrouvé). Les
    # composeurs de la modale v1 : « Ajouter une colonne » est le bouton du tableau (`id` est celui du tableau),
    # « Ajouter une carte » le composeur React réglé sur la colonne (`tableau` est celui de la colonne, jamais de la
    # requête) ; le composeur de la colline mène à la page de la colline, où « Mettre à jour » ouvre le même geste.
    "todolists#show" => ->(p, id) { "#{PROJECTS}/#{p["project"].to_i}/todolists/#{id}" },
    "todos#show" => ->(p, id) { "#{PROJECTS}/#{p["project"].to_i}/todos/#{id}" },
    "card_tables#show" => ->(p, id) { with_params("#{PROJECTS}/#{p["project"].to_i}/card-tables/#{id}", p, "filter") },
    "card_columns#new" => ->(p, id) { "#{PROJECTS}/#{p["project"].to_i}/card-tables/#{id}" },
    "cards#new" => ->(p, id) { "#{PROJECTS}/#{p["project"].to_i}/card-tables/#{p["board"].to_i}/cards/new?#{{ column: id }.to_query}" },
    "inboxes#show" => ->(p, id) { "#{PROJECTS}/#{p["project"].to_i}/inboxes/#{id}" },
    "retrospective_boards#show" => ->(p, id) { "#{PROJECTS}/#{p["project"].to_i}/retrospectives?#{{ board: id }.to_query}" },
    "hill_charts#composer" => ->(p, _id) { "#{PROJECTS}/#{p["project"].to_i}/tasks/hill-chart" },

    # --- Racines d'outil : Messages (PR « racines d'outil, 1/3 ») ------------------------------------------------------
    # Le tableau de messages : `id` est le tableau (l'écran React le lit en `?board=`), `sort` (le tri de la v1) devient
    # `tri`, `category` (l'id de la catégorie) devient `categorie`, `q` voyage ; tous trois sont ceux que la garde a bornés.
    # « Modifier les catégories… » est l'écran des catégories du même tableau.
    "message_boards#show" => ->(p, id) { with_params("#{PROJECTS}/#{p["project"].to_i}/messages", p.merge("board" => id.to_s), "board", "q", "sort" => "sort", "category" => "category") },
    "message_categories#index" => ->(p, id) { "#{PROJECTS}/#{p["project"].to_i}/messages/categories?#{{ board: id }.to_query}" },

    # --- Racines d'outil : Tâches (PR « racines d'outil, 2/3 ») -------------------------------------------------------
    # Le todoset d'un projet (`id` est le todoset que la garde a retrouvé ; l'écran React sert le premier outil Tâches du
    # projet, `LinkV2.readable_todoset?`) : `q` est le « Filtrer… » que la garde a nettoyé. Les listes terminées dépliées
    # (`completed`) ne voyagent pas : l'écran React les retient par personne.
    "todosets#show" => ->(p, _id) { with_params("#{PROJECTS}/#{p["project"].to_i}/tasks", p, "q") },

    # --- Racines d'outil : Docs (PR « racines d'outil, 3/3 ») ----------------------------------------------------------
    # Un coffre « Docs & fichiers », sa racine ou un de ses dossiers (`id` est le dossier que la garde a retrouvé, rattaché à
    # un coffre visible du projet) : `sort` (le tri de la v1, jamais le défaut) devient `tri`, `type` (dossiers, documents,
    # fichiers, liens cloud) devient `type` en français, `file_type` (l'extension) devient `fichier`. Le filtre texte de la
    # v1 (`q`, une recherche plein texte) ne voyage pas : l'écran React filtre les noms de la liste affichée.
    "vaults#show" => ->(p, id) { vault("#{PROJECTS}/#{p["project"].to_i}/documents/#{id}", p) },

    # Les Documents d'Academy (`academio/documents#show`) : le coffre du projet « maison » du pôle, dans la lentille. `id` est
    # le dossier que la garde a retrouvé sous la racine (nil pour la racine), les filtres sont ceux d'un coffre de projet.
    "academio/documents#show" => ->(p, id) { vault("#{ACADEMY}/documents#{"/#{id}" if id}", p) },

    # Les pages d'un PROJET (`id` est celui du projet que la garde a retrouvé dans le hub) : son reporting (heures,
    # finances, rapport de design) et ses réglages (nom, description, onglets, image ; la v1 reste servie pour une
    # description que l'éditeur ne sait pas garder). « Modifier mes heures » : `id` est la ligne de MES heures, `retour`
    # l'événement que la garde a résolu dans le hub.
    "reporting#show" => ->(_p, id) { "#{PROJECTS}/#{id}/reporting" },
    "projects#edit" => ->(_p, id) { "#{PROJECTS}/#{id}/settings" },
    "timesheets#edit" => ->(p, id) { with_params("/app/timesheets/#{id}/edit", p, "return_to") },

    # --- Sous-pages d'un événement, réglages du hub, Réseau, Contacts, Playbook (« réglages fin ») ---------------
    # Les sous-pages d'un événement (`id` est le recording de l'événement que la garde a retrouvé dans le hub, ouvert et
    # écrit par la personne ; `hub` est celui de la garde) : l'éditeur du formulaire d'inscription, le pointage (le CSV
    # reste servi), le composer de la prochaine édition (`next_from` est l'édition terminée ; `target_project_id` son
    # projet, retenu par la garde quand c'est un calendrier cible de la personne) et « Créer la page » (la réunion ou
    # l'événement, selon `reunion`, comme `schedule_entries#show`).
    "schedule_entries/registration_forms#edit" => ->(p, id) { with_params("#{EVENTS}/#{id}/registration-form", p, "hub") },
    "schedule_entries/registrations#index" => ->(p, id) { with_params("#{EVENTS}/#{id}/registrations", p, "hub") },
    "schedule_entries/next_editions#new" => ->(p, id) { with_params("#{EVENTS}/new", p.merge("next_from" => id.to_s), "hub", "target_project_id", "next_from") },
    "schedule_entries/pages#new" => ->(p, id) { p["reunion"] == "true" ? "#{MEETINGS}/#{id}" : "#{EVENTS}/#{id}" },
    # Les réglages du hub : le tableau de bord (`?ancienne=1` le garde servi, sonde des lentilles), la corbeille, les
    # modèles de projet (actifs et archivés : une seule page React), la réassignation (la personne et le projet sont
    # ceux que la garde a retrouvés dans le hub), les carnets (la page React ouvre le formulaire et les lecteurs sur
    # place : « modifier » ne redirige que si le descriptif tient dans l'éditeur) et les savoirs de Nova (`new`, `edit` :
    # le formulaire s'ouvre dans la page React ; `?ancienne=1` garde la page v1, que prouve le banc Lexxy).
    # « Réglages de l'outil » d'un projet (nom, cases propres au type, retrait) : `projet` est celui que la garde a
    # retrouvé dans le hub, `id` l'outil. Les onglets, le Chat et le Calendrier ; `?ancienne=1` garde la page v1.
    "tools#edit" => ->(p, id) { "#{PROJECTS}/#{p["project"].to_i}/settings/tools/#{id}" },
    # Le sélecteur de hub : l'écran « Mes hubs » de l'app. Une personne sans hub et `?ancienne=1`
    # gardent la page v1 (`HubsController#index`).
    "hubs#index" => ->(_p, _id) { "/app/hubs" },
    # Les catégories financières du hub (admin du hub, sans la lentille `administratio`) et la fusion de personnes du hub
    # (`survivor_id` et `absorbed_id` sont ceux que la garde a retrouvés dans le hub, jamais ceux de la requête).
    "hub_settings/finance_categories#index" => ->(_p, _id) { "#{SETTINGS}/finance-categories" },
    "adminland/people_merges#new" => ->(p, _id) { with_params("#{SIMPLE_SETTINGS}/people-merges", p, "survivor_id", "absorbed_id") },
    # Un outil Participants posé sur un projet qui n'est pas une formation : vide, l'accueil React du projet ; avec des
    # inscriptions, des tarifs ou des packs (`data`), son écran `/app/projects/:projet/participants/:liste`, où `?collect=`
    # ouvre « Encaisser » sur une ligne (la page d'une formation, elle, mène à `/app/academy/sessions/:id` hors de cette table).
    "participant_lists#show" => ->(p, id) do
      project = "#{PROJECTS}/#{p["project"].to_i}"
      p["data"].present? ? with_params("#{project}/participants/#{id}", p, "collect") : project
    end,
    "hub_settings/dashboard#index" => ->(_p, _id) { SIMPLE_SETTINGS },
    "hub_settings/trash#index" => ->(_p, _id) { "#{SETTINGS}/trash" },
    "hub_settings/templates#index" => ->(_p, _id) { "#{SETTINGS}/templates" },
    "hub_settings/templates#archived" => ->(_p, _id) { "#{SETTINGS}/templates" },
    "hub_settings/reassignments#new" => ->(p, _id) { with_params("#{SIMPLE_SETTINGS}/reassign", p, "person_id", "project_id") },
    "hub_settings/notebooks#new" => ->(_p, _id) { "#{SETTINGS}/notebooks" },
    "hub_settings/notebooks#show" => ->(_p, _id) { "#{SETTINGS}/notebooks" },
    "hub_settings/notebooks#edit" => ->(_p, _id) { "#{SETTINGS}/notebooks" },
    "hub_settings/nova_skills#new" => ->(_p, _id) { "#{SIMPLE_SETTINGS}/nova" },
    "hub_settings/nova_skills#edit" => ->(_p, _id) { "#{SIMPLE_SETTINGS}/nova" },
    # Réseau : l'édition d'un savoir global se fait dans la page React ; `?ancienne=1` garde la page v1 (sonde de la lentille).
    "network/nova_skills#edit" => ->(_p, _id) { "/app/network/nova" },
    # Contacts : « Modifier » mène au formulaire React quand les notes tiennent dans l'éditeur ; sinon, et en `?ancienne=1`
    # (sonde de la lentille), la page v1 reste servie.
    "contacto/contacts#edit" => ->(_p, id) { "#{CONTACTS}/#{id}/edit" },
    # Playbook : « Modifier » un chapitre ou une page mène au formulaire React quand le texte tient dans l'éditeur.
    "playbook_chapters#edit" => ->(_p, id) { "/app/playbook/chapters/#{id}/edit" },
    "playbook_pages#edit" => ->(_p, id) { "/app/playbook/pages/#{id}/edit" },

    # --- Les écrans transverses du hub -------------------------------------------------
    # Tout (le lanceur, Messages, Fichiers, Tâches et Commentaires), les Rapports, Mon activité, les Signets et Mes heures. La
    # garde (hub courant) passe avant ; aucun id ne voyage, et ce que la requête porte est BORNÉ par le contrôleur : la personne
    # d'un filtre est un membre du hub (`person_id`), les dates sont des dates, le preset, la période et le type sont ceux que
    # l'écran offre. `?ancienne=1` garde la page v1 (voir `redirects_hub_screen_to_react`) ; les
    # exports (CSV), les panneaux de la barre (`tray`, `popup`), les gestes (POST, PATCH, DELETE) et le calendrier ne sont jamais
    # redirigés par ces entrées.
    "everything#index" => ->(_p, _id) { EVERYTHING },
    "everything#messages" => ->(p, _id) { with_params("#{EVERYTHING}/messages", p, "person" => "person_id") },
    "everything#tasks" => ->(p, _id) { with_params("#{EVERYTHING}/tasks", p, "person" => "person_id") },
    "everything#files" => ->(p, _id) { with_params("#{EVERYTHING}/files", p, "person" => "person_id") },
    "everything#comments" => ->(p, _id) { with_params("#{EVERYTHING}/comments", p, "person" => "person_id") },
    "reports#index" => ->(_p, _id) { "#{FIGURES}/timesheets" },
    "reports#upcoming" => ->(_p, _id) { "#{COLLECTIVE_TASKS}/upcoming" },
    "reports#overdue" => ->(_p, _id) { "#{COLLECTIVE_TASKS}/overdue" },
    "reports#unassigned" => ->(_p, _id) { "#{COLLECTIVE_TASKS}/unassigned" },
    # The throughput chart is gone: its address leads to the tasks.
    "reports#throughput" => ->(_p, _id) { COLLECTIVE_TASKS },
    # Les feuilles de temps : dates, personne et projet sont ceux que la garde a retenus (personne du hub, projet actif du hub).
    "reports#timesheets" => ->(p, _id) { with_params("#{FIGURES}/timesheets", p, "from", "to", "person_id", "project_id") },
    # Mes tâches : `completed=1` ouvre la vue « Terminées » ; « Ce que j'ai confié » est la vue « Assignées par moi »
    # (`completed=1` y déplie « Voir ce qui est fait »). Le filtre `q` est celui que le contrôleur a borné.
    # La v1 montrait toutes les tâches groupées par projet : la vue « Toutes » par projet, ou « Terminées » si `completed=1`.
    "my_tasks#index" => ->(p, _id) { with_params(TASKS, p.slice("q").merge(p["completed"] == "1" ? { "view" => "completed" } : { "view" => "all", "group" => "project" }), "view", "group", "q") },
    "my_tasks#assigned" => ->(p, _id) { with_params(TASKS, p.slice("q").merge("view" => "delegated", "done" => ("1" if p["completed"] == "1")).compact, "view", "q", "done") },
    # La recherche : les paramètres de la v1 (`tool`, `sort`, `range`, `person_id`, `hide_chats`, `archived`,
    # `project_ids`) sont ceux que `SearchController` a BORNÉS ; l'écran React les nomme `outil`, `tri`, `periode`,
    # `personne`, `without_chats`, `archives` et `projets`. Le panneau de saut (`mode=jump`) reste servi.
    "search#index" => ->(p, _id) {
      with_params(SEARCH, p, "q", "hub", "tool" => "tool", "sort" => "sort", "period" => "range", "person" => "person_id",
                         "without_chats" => "hide_chats", "archived" => "archived", "projects" => "project_ids")
    },
    "my_activity#index" => ->(p, _id) { with_params("/app/my/activity", p, "q") },
    # Boosts removed from the React surface: old bookmarks land on home.
    "boosts#index" => ->(_p, _id) { "/app/" },
    "my_bookmarks#index" => ->(_p, _id) { "/app/bookmarks" },
    # Mes heures : un preset connu, ou deux dates (lues par `MyTimesheetsReport.date`) qui priment. Le CSV reste servi.
    "my_timesheets#index" => ->(p, _id) { with_params("/app/my/timesheets", p, "preset", "from", "to") },

    # --- Compte ----------------------------------------------------------------
    "account#show" => ->(_p, _id) { ACCOUNT },
    "account#password" => ->(_p, _id) { "#{ACCOUNT}/password" },
    "account#language" => ->(_p, _id) { "#{ACCOUNT}/language" },
    "account#preferences" => ->(_p, _id) { "#{ACCOUNT}/preferences" },
    "account#notifications" => ->(_p, _id) { "#{ACCOUNT}/notifications" },
    "account#api_tokens" => ->(_p, _id) { "#{ACCOUNT}/api_tokens" },

    # --- Réglages du hub (admins du hub) ---------------------------------------
    # Deux familles d'adresses React : `/app/hub/settings/…` (organisation, données,
    # Semos, carnets) et `/app/hub/settings/…` (réglages simples).
    "hub_settings/poles#index" => ->(_p, _id) { "#{SETTINGS}/poles" },
    "hub_settings/message_categories#index" => ->(_p, _id) { "#{SETTINGS}/message-categories" },
    "hub_settings/exports#index" => ->(_p, _id) { "#{SETTINGS}/exports" },
    "hub_settings/email_deliveries#index" => ->(p, _id) { with_params("#{SETTINGS}/emails", p, "q", "kind", "status", "page") },
    "hub_settings/marketplace#show" => ->(_p, _id) { "#{SETTINGS}/marketplace" },
    "hub_settings/notebooks#index" => ->(_p, _id) { "#{SETTINGS}/notebooks" },
    "hub_settings/notebook_team#show" => ->(_p, _id) { "#{SETTINGS}/notebook-team" },
    "hub_settings/notebook_requests#index" => ->(_p, _id) { "#{SETTINGS}/notebook-requests" },
    "hub_settings/fiscality#show" => ->(_p, _id) { "#{SIMPLE_SETTINGS}/taxes" },
    "hub_settings/finances#show" => ->(_p, _id) { "#{SIMPLE_SETTINGS}/finances" },
    "hub_settings/welcome_screen#show" => ->(_p, _id) { "#{SIMPLE_SETTINGS}/welcome-screen" },
    "hub_settings/google_calendar#index" => ->(_p, _id) { "#{SIMPLE_SETTINGS}/google-calendar" },
    "hub_settings/api_tokens#index" => ->(_p, _id) { "#{SIMPLE_SETTINGS}/api-tokens" },
    # Réglages du hub, lot 3.
    "hub_settings/groups#index" => ->(_p, _id) { "#{SETTINGS}/groups" },
    "hub_settings/tools#index" => ->(_p, _id) { "#{SETTINGS}/tools" },
    "hub_settings/projects#index" => ->(_p, _id) { "#{SETTINGS}/projects" },
    "hub_settings/school_holidays#index" => ->(_p, _id) { SCHOOL_HOLIDAYS },
    "hub_settings/meeting_types#index" => ->(_p, _id) { "#{SETTINGS}/meeting-types" },
    "hub_settings/meeting_types#show" => ->(_p, _id) { "#{SETTINGS}/meeting-types" },
    "hub_settings/nova_skills#index" => ->(_p, _id) { "#{SIMPLE_SETTINGS}/nova" },
    "hub_settings/nova_skill_repos#index" => ->(_p, _id) { "#{SIMPLE_SETTINGS}/nova" },
    "hub_settings/semos_outlets#index" => ->(_p, _id) { "#{SETTINGS}/semos-outlets" },
    # Personnes et rôles : l'écran React porte la liste (nom, connexion, dernière visite, rôle, niveau Projets, accès aux
    # lentilles, menu), l'invitation en lot et l'étape « dans quels projets ? ». Cette étape (`invitation_assignments#new`)
    # est `?assign=` de la même page : `user_ids` est celui que la garde a borné au hub (jamais celui de la requête).
    "hub_settings/people#index" => ->(_p, _id) { "#{SETTINGS}/people" },
    "hub_settings/invitation_assignments#new" => ->(p, _id) { with_params("#{SETTINGS}/people", p, "assign" => "user_ids") },
    # Gestes isolés : la bibliothèque des modèles de liste (liste, ajout, modification, suppression) et la
    # page d'un type de réunion. Le modèle ou le type est celui que la garde a retrouvé dans le hub (un id
    # étranger reste un 404).
    "hub_settings/todolist_templates#index" => ->(_p, _id) { "#{SETTINGS}/list-templates" },
    "hub_settings/todolist_templates#show" => ->(_p, _id) { "#{SETTINGS}/list-templates" },
    "meeting_types#show" => ->(_p, id) { "#{MEETINGS}/types/#{id}" },
    # La page d'un dossier de projets : le hub est retenu par la garde (le dossier est cherché dans le hub courant).
    "folders#show" => ->(p, id) { with_params("#{PROJECTS}/folders/#{id}", p, "hub") },

    # « Nouveau projet » : le type (`kind`) devient `type`, le hub est celui de la garde (jamais celui de la
    # requête). Le contrôleur ne redirige pas une création lancée depuis une lentille (`return_to`,
    # `training_type_id`) : l'écran React ne sait pas y ramener.
    "projects#new" => ->(p, _id) { with_params("#{PROJECTS}/new", p, "hub", "type" => "kind") },
    # L'annuaire des projets : la vue « Tous les projets » de l'écran React ; `scope=mine` en est la vue par défaut.
    "projects#directory" => ->(p, _id) { p["scope"] == "mine" ? PROJECTS : "#{PROJECTS}?view=all" },

    # --- Portail My Semisto (session du portail : membres, Semos, marketplace) --
    "my_semisto/dashboard#show" => ->(_p, _id) { HOME },
    "my_semisto/profile#show" => ->(_p, _id) { "#{MEMBER}/profile" },
    "my_semisto/directory#show" => ->(_p, _id) { "#{MEMBER}/directory" },
    "my_semisto/directory#member" => ->(_p, id) { "#{MEMBER}/directory/#{id}" },
    "my_semisto/academy#index" => ->(_p, _id) { "#{MEMBER}/activities" },
    "my_semisto/academy#show" => ->(_p, id) { "#{MEMBER}/activities/#{id}" },
    "my_semisto/news#show" => ->(_p, id) { "#{NEWS}/#{id}" },
    "my_semisto/membership#show" => ->(_p, _id) { "#{MEMBER}/membership" },
    "my_semisto/member_card#show" => ->(_p, _id) { "#{MEMBER}/card" },
    "my_semisto/herbarium#show" => ->(_p, _id) { "#{MEMBER}/herbarium" },
    "my_semisto/assemblies#show" => ->(_p, id) { "#{MEMBER}/assemblies/#{id}" },
    "my_semisto/notebooks#index" => ->(_p, _id) { "#{MEMBER}/notebooks" },
    "my_semisto/notebooks#show" => ->(_p, id) { "#{MEMBER}/notebooks/#{id}" },
    "my_semisto/notebook_proposals#new" => ->(_p, _id) { "#{MEMBER}/notebooks/propose" },
    "my_semisto/notebook_requests#index" => ->(_p, _id) { "#{MEMBER}/notebooks/requests" },
    "my_semisto/notebook_workshop#index" => ->(_p, _id) { "#{MEMBER}/notebooks/workshop" },
    "my_semisto/missions#show" => ->(_p, id) { "#{MEMBER}/missions/#{id}" },
    "my_semisto/missions#new" => ->(_p, _id) { "#{MEMBER}/missions/new" },
    "my_semisto/missions#edit" => ->(_p, id) { "#{MEMBER}/missions/#{id}/edit" },
    "my_semisto/missions#index" => ->(p, _id) { with_params("#{MEMBER}/missions", p, "q", "category") },
    "my_semisto/mission_proposals#new" => ->(_p, _id) { "#{MEMBER}/missions/propose" },
    "my_semisto/hero_profile#show" => ->(_p, _id) { "#{MEMBER}/missions/positioning" },
    "my_semisto/hero_journey#show" => ->(_p, _id) { "#{MEMBER}/missions/journey" },
    # La v1 dit `hero-du-mois`, l'écran React `hero-month`. Le hub est celui que la garde a retenu.
    "my_semisto/heroes_together#hero_month" => ->(p, _id) { with_params("#{MEMBER}/missions/hero-month", p, "hub_id") },
    "my_semisto/welcome_quest#index" => ->(p, _id) { with_params("#{MEMBER}/missions/welcome", p, "q") },
    "my_semisto/mission_team#commitment" => ->(_p, id) { "#{MEMBER}/missions/#{id}/engagement" },
    "my_semisto/trainer#show" => ->(_p, id) { "#{MEMBER}/trainer/#{id}" },
    "my_semisto/trainer#index" => ->(_p, _id) { "#{MEMBER}/trainer" },
    "my_semisto/experience#index" => ->(_p, _id) { "#{MEMBER}/experience" },
    "my_semisto/experience#show" => ->(_p, id) { "#{MEMBER}/experience/#{id}" },
    "my_semisto/experience#conversation" => ->(p, id) { "#{MEMBER}/experience/#{id}/messages/#{p["relay_id"].to_i}" },
    "my_semisto/experience#expenses" => ->(_p, id) { "#{MEMBER}/experience/#{id}/expenses" },
    "my_semisto/experience#attendance" => ->(_p, id) { "#{MEMBER}/experience/#{id}/attendance" },
    "my_semisto/semos#show" => ->(_p, _id) { SEMOS },
    "my_semisto/semos#charter" => ->(_p, _id) { "#{SEMOS}/charter" },
    # La v1 dit `a` (le destinataire), l'écran React `to`.
    "my_semisto/semos_transfers#new" => ->(p, _id) { with_params("#{SEMOS}/send", p, "to" => "a") },
    "my_semisto/semos_guide#index" => ->(p, _id) { with_params("#{SEMOS}/guide", p, "q") },
    # Le chapitre est celui que la garde a reconnu (`SemosGuide.chapter?`), jamais le brut de l'adresse.
    "my_semisto/semos_guide#show" => ->(p, _id) { "#{SEMOS}/guide/#{ERB::Util.url_encode(p["chapitre"])}" },
    "my_semisto/semos_outlets#show" => ->(_p, id) { "#{MARKETPLACE}/semisto/#{id}" },
    "my_semisto/marketplace#index" => ->(p, _id) { with_params(MARKETPLACE, p, "filter", "kind", "q", "pay", "validated") },
    "my_semisto/marketplace#review" => ->(_p, _id) { "#{MARKETPLACE}/review" },
    "my_semisto/marketplace#new" => ->(p, _id) { with_params("#{MARKETPLACE}/new", p, "kind") },
    "my_semisto/marketplace#edit" => ->(_p, id) { "#{MARKETPLACE}/#{id}/edit" },
    "my_semisto/marketplace#show" => ->(_p, id) { "#{MARKETPLACE}/#{id}" },
    "my_semisto/marketplace_orders#index" => ->(_p, _id) { "#{MARKETPLACE}/orders" },
    "my_semisto/marketplace_orders#show" => ->(p, id) { with_params("#{MARKETPLACE}/orders/#{id}", p, "paid") }
  }.freeze

  class << self
    # Le chemin React de « controller#action », avec les paramètres utiles de la
    # requête v1. `id` est celui d'un élément DÉJÀ retrouvé par la garde du contrôleur.
    # `retenus` : ce que la garde a décidé à la place de la requête (la structure par
    # défaut quand aucune n'est demandée, l'année d'un exercice) : il PRIME sur les
    # paramètres de la requête ; nil dit « la garde n'a rien retenu » : le paramètre de
    # la requête (une structure d'un autre hub, une personne hors liste) tombe.
    def path(key, params = {}, id: nil, **retained)
      params = (params.respond_to?(:to_unsafe_h) ? params.to_unsafe_h : params.to_h).stringify_keys
      params = LegacyPathRedirect.current_params(params)
      LegacyPathRedirect.current_params(retained.stringify_keys)
                        .each { |name, value| value.nil? ? params.delete(name) : params[name] = value.to_s }
      ENTRIES.fetch(key).call(params, id&.to_i)
    end

    # Le Rapprochement React d'après les paramètres de la page v1 (`vue`, `account`, `direction`, `month`, `q`, `page`,
    # `tx`). `base` : `/app/administration/reconciliation` pour une redirection, l'adresse du routeur de l'app
    # (`/administration/reconciliation`) pour le `retour` d'une pièce créée depuis un mouvement.
    def rapprochement(params, base: "#{ADMINISTRATION}/reconciliation")
      with_params(base, LegacyPathRedirect.current_params(params.to_h.stringify_keys), "q", "page", "fiscal_year", "status" => "view", "account" => "account", "direction" => "direction", "month" => "month", "record" => "tx")
    end

    private

    # Un coffre « Docs & fichiers » : `sort` (le tri de la v1, jamais le défaut) devient `tri`, `type` (dossiers, documents,
    # fichiers, liens cloud) devient `type` en français, `file_type` (l'extension) devient `fichier`.
    def vault(base, params)
      sort = params["sort"].presence_in(%w[name recent manual])
      type = { "folders" => "folders", "documents" => "documents", "uploads" => "files", "cloud_links" => "links" }[params["type"]]
      with_params(base, params.merge("sort" => sort, "type" => type), "sort", "type", "extension" => "file_type")
    end

    # Ajoute au chemin les paramètres demandés quand la requête les porte : un nom
    # (même nom des deux côtés) ou « nom React » => « nom v1 ». Seules les valeurs
    # simples passent (jamais un tableau ni un hash forgé), jamais une valeur vide.
    def with_params(base, params, *same, **renamed)
      keys = same.to_h { |k| [ k, k ] }.merge(renamed.transform_keys(&:to_s))
      query = keys.filter_map do |react, v1|
        value = params[v1]
        [ react, value.to_s ] if value.is_a?(String) && value.present?
      end
      query.empty? ? base : "#{base}?#{query.to_h.to_query}"
    end
  end
end
