# Les pages v1 (Hotwire) dont l'écran React existe déjà redirigent vers lui (Academio, Contacto,
# Administratif, Compte, Réglages du hub, Projets et leurs outils, écrans transverses, calendrier,
# recherche, Réseau, Playbook, portail My Semisto). Cette table est la liste des actions GET qui
# redirigent par `redirige_vers_react` : chaque entrée dit, pour une action v1 qui rend une PAGE,
# le chemin React équivalent et les paramètres qu'on emporte (id, filtres, onglet). Elle n'est PAS
# la liste de toutes les redirections : environ 45 actions GET (45 comptées à l'audit du 2026-12-11) redirigent vers `/app` sans y passer, et
# `redirections_react_test.rb` ne les parcourt donc pas (voir « Hors table » plus bas). Les
# contrôleurs v1 appellent `redirige_vers_react` APRÈS leur garde
# (grant de la lentille, recherche de l'élément dans le hub courant) : un refus
# reste un refus, et un id inconnu ou d'un autre hub reste un 404, jamais une
# redirection qui révélerait qu'il existe.
#
# Ne figurent PAS ici, et restent servies par la v1 : les écritures (POST, PATCH,
# DELETE), les exports et fichiers, les fragments Turbo et les pages ouvertes depuis
# un e-mail sans connexion. Un contenu riche que l'éditeur de l'app ne sait pas relire (vidéo, cadre
# intégré, filet, pièce qui n'est pas un fichier ; les fichiers joints, eux, traversent l'éditeur)
# garde la page v1 servie, mais ces pages redirigent bel et bien, avec leur condition : dans la table
# `types#edit`, `contacts#edit`, les modifications du Playbook, `carnets#edit` et `projects#edit`
# (`EditeurRiche.relisible_avec_pieces?`) ; hors table `cards#edit`, `cloud_links#edit`,
# `documents#edit`, `messages#edit` (`FilDuRecording.source_editable_avec_pieces?`, la note vocale de
# `documents#edit` et de `messages#edit` garde aussi la v1) et `drafts#edit` (`EditeurRiche.relisible?`).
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
# l'écran React et `MarketplaceDuMembre` portent comme la v1. Le téléchargement d'un manuscrit par
# l'atelier (`carnet_workshop#manuscript`) est un fichier : il reste servi. Restent en v1 : la
# pépinière, « Mon jardin », la base botanique et, sur l'adresse dédiée du portail, tout (l'app n'y
# est pas servie). Pendant une prise d'identité, TOUT le portail garde sa page v1
# (`redirection_react_possible?` : `!on_dedicated_host? && !impersonating?`), pour que le bandeau et
# le refus des gestes en son nom restent ceux du membre ; `?ancienne=1` ne vaut que pour les pages
# listées ci-dessus et pour `profile`, `missions#new`, `#show`, `#edit`, `marketplace#new` et `#edit`,
# `trainer#show` et `experience#expenses`.
# Administratif : les listes et les fiches (en page) de Dépenses et de Recettes sont ici, avec leur « nouveau »
# (copie `dupliquer`, mouvement `depuis`, retour au Rapprochement) et leur « modifier » (le tiroir en mode `modifier`) ;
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
# du membre, `?geste=`) redirigent aussi. Restent servis les panneaux (Turbo Frame) de ces pages et, quand un formulaire v1
# est refusé (échec de `create` ou de `update`), le formulaire qui le réaffiche avec son erreur : les pages d'Administratif
# encore servies en GET sont l'Échéancier en `?ancienne=1` et ces panneaux.
# Réglages du hub : les groupes, les outils, les projets, les congés scolaires, les types de
# réunion (liste et fiche : l'écran React n'a pas de page par type), Nova (savoirs et dépôts), les
# modèles de liste (liste et fiche), les débouchés Semos redirigent aussi, comme la corbeille, les modèles de projet
# (actifs et archivés), la réassignation (`person_id` et `project_id` s'emportent, retrouvés dans le hub), les carnets
# (`new`, `show`, et `edit` quand la description tient dans l'éditeur), `nova_skills#new` et `#edit`, le tableau de bord
# (ses tuiles sont celles de l'écran React) et les sous-pages d'un événement (formulaire d'inscription, pointage, prochaine
# édition, « Créer la page »). `?ancienne=1` garde servis le tableau de bord, les deux pages Nova et `network/nova_skills#edit`
# (les sondes des lentilles et le banc Lexxy `hub_settings_nova_savoirs_test`). « Modifier » un contact, un chapitre ou une page
# du Playbook redirige tant que le texte tient dans l'éditeur de l'app (`EditeurRiche.relisible_avec_pieces?`).
# Les personnes (liste et étape « dans quels projets ? » après une invitation) redirigent aussi, de même que les
# catégories financières du hub (un écran de hub aux seuls gestes de la v1, sans le grant `administratio`), la fusion de
# personnes du hub (écran distinct de celui du réseau), le sélecteur de hub `/hubs` (sauf pour une personne sans aucun hub, que l'app ne sait pas lire, `?ancienne=1` et la prise d'identité), les réglages d'un outil Chat ou Calendrier
# et un outil Participants vide hors formation (il ouvre l'accueil du projet). Un outil Participants qui porte des données et la fiche d'une de ses inscriptions ouvrent `/app/projets/:projet/participants/:liste` (et `.../inscriptions/:id`) ; restent en v1 `?ancienne=1`, la prise d'identité, le cadre Turbo, un gabarit, le Builder et un outil éteint.
# Projets et leurs outils (lots 1 à 5) : la page d'un lien cloud, d'un message, d'un document, d'un
# fichier, d'une colonne, d'une carte, d'une rétrospective et d'un transfert d'e-mail, les composeurs
# de message, de document, de lien cloud et de rétrospective, la colline (réglages, historique) et le
# choix d'un modèle de liste. Ce sont des pages d'un RECORDING : `redirige_recording_vers_react` ne
# redirige que si `LienV2` dit que l'écran React le lit (outil allumé, premier outil Tâches) et
# que le projet n'est pas une session Academy. Un document ou un dossier de coffre exige de plus
# `redirige_recording_du_coffre_vers_react` : l'écran React ne lit que ce qui remonte, hors corbeille, jusqu'à
# la racine d'un coffre visible (la page d'un événement, un document à la corbeille restent en v1). La page
# d'un fichier (`uploads#show`) suit la même règle ; `?ancienne=1` la garde servie (les bancs), mais l'écran
# React n'y mène plus : ses notes passent par l'éditeur et le remplacement d'un fichier par l'envoi direct
# `project_upload`, jusqu'à 5 Go. `documents#edit` et `messages#edit` restent servis pour une note vocale
# ou une pièce non-fichier. « Nouveau projet » (sauf depuis une
# lentille : `return_to`, `training_type_id`) et l'annuaire des projets (la vue « Tous les projets » de l'écran, groupée par
# dossier puis par type) redirigent aussi. La page d'un projet `projects#show` redirige vers son accueil React (barre permanente, étoile, Chat, ajout d'outil, gestes) sauf gabarit, session Academy,
# prise d'identité et `?ancienne=1`. L'accueil `projects#index` (la racine `/`) redirige aussi, sauf prise d'identité et `?ancienne=1` (la page v1, que mesurent les sondes des lentilles et les bancs de la barre permanente). Restent servis : les composeurs d'événement dans la modale Turbo du calendrier
# v1 (`?ancienne=1`) et les fragments Turbo. La page pleine `schedule_entries#new` et `#edit` redirige
# elle aussi, sauf pour un calendrier qui n'est pas une cible du composeur (projet archivé ou gabarit),
# un événement que l'API ne lit pas, la prise d'identité, `?ancienne=1` et un cadre Turbo. La racine Messages (tri, filtre,
# catégorie), l'écran « Modifier les catégories… » (racines d'outil, 1/3), la racine Tâches (filtre, racines d'outil, 2/3) et la racine Docs et ses dossiers (tri, type, extension, racines d'outil, 3/3) redirigent aussi ; `?ancienne=1` les garde servies. Les racines du tableau de cartes, de la
# boîte de transferts et des rétrospectives, la page d'une liste et d'une tâche, les composeurs de colonne, de carte et de colline, le
# reporting d'un projet, ses réglages (sauf une description que l'éditeur ne garde pas), et « Modifier mes heures » redirigent aussi (lot 6) ;
# `?ancienne=1` garde ces pages v1 servies (sondes des lentilles et bancs), comme la prise d'identité et le cadre Turbo d'une modale.
# Écrans transverses du hub : « Tout » (le lanceur et ses quatre écrans, Messages, Fichiers, Tâches et Commentaires, avec le filtre par personne), les Rapports
# (accueil, à venir, en retard, non assignées, débit borné à 7, 30 ou 90 jours, heures), Mon activité, Mes signets et
# Mes heures (préréglage ou plage libre) redirigent via `redirige_ecran_du_hub_vers_react`, qui garde la page v1 servie sur
# `?ancienne=1` et en prise d'identité (les bancs v1 la lisent là).
# Mes tâches (`my_tasks#index`, avec ses « Terminées ») et « Ce que j'ai confié » (`my_tasks#assigned`) redirigent vers
# `/app/taches` : pastilles des assignés, « Voir le message » d'un rappel gardé de côté, réouverture d'un rappel terminé,
# table et colonne d'une carte, groupement projet puis liste avec la pastille du pôle, périmètre, total, comptes et date
# d'achèvement sont à l'écran. Le compte rendu d'un geste v1 (`flash[:task_moved]`, `flash[:notice]`) traverse la redirection
# (`SpaController#avec_metas`). La popup de la barre (`my_tasks#popup`) et les gestes restent servis. Restent servis aussi : le CSV de
# Mes heures, les tiroirs et la popup de la barre permanente, et tous les gestes.
# La recherche (`search#index`) redirige vers `/app/recherche` avec tous ses filtres (outil, tri, période, personne, chats,
# archivés, projets, projet courant), ses sections (projets, contenus, conversations, contacts) et le hub de la session ; son panneau
# de saut (`mode=jump`, le ⌘J) reste servi, comme `?ancienne=1`, la prise d'identité et un cadre Turbo.
# Le calendrier du hub (`/calendar`, le calendrier d'un projet `/schedules/:id`, `/my/events`, et le composer en page pleine
# `/calendar/new`) redirige vers l'Agenda React, qui porte la couche des tâches datées, le filtre par personne, le filtre texte,
# les projets et les favoris, « À venir », l'abonnement iCal, « + Ajouter » sur chaque jour, la phrase de saison et les
# événements en cours ; `?ancienne=1` et la prise d'identité gardent la page v1 (les bancs qui la lisent), comme la modale Turbo
# du composer, le flux iCal et la création.
#
# Hors table : ces actions GET redirigent vers `/app` sans passer par `ENTREES`, soit par `LienV2` ou
# `vers_ecran_react` (`academy_session_v2_path`), soit par un `redirect_to` explicite :
#   · Académie et sessions : `trainings#edit`, `training_documents#index` et les sous-pages de
#     `participant_lists/*` (aperçu, retours, finances, workflow, messages, jour J, présences,
#     réponses, e-mails, tâches : `vers_ecran_react`, `academy_session_v2_path`) ;
#   · accueils et listes : `activity#index`, `administratio/home`, `overview`, `network/home`,
#     `network/hubs` (3), `network/impersonations`, `network/nova_skills#index` et `#new`,
#     `projects#archived`, `#archives`, `#trash`, `projects/people#show`, `projects/activity#show`,
#     `governance#show`, `board_mandates#new` et `#edit` (`gouvernance_v2_path`) ;
#   · fiches et éléments : `questionnaires#show`, `questions#show`, `schedule_entries#show`,
#     `projections#show`, `transcripts#show` et `#voices`, `notes#show`, `drafts#index` et `#edit`,
#     `cards#edit`, `cloud_links#edit`, `documents#edit`, `messages#edit`, `hill_chart_snapshots#show`
#     (`LienV2`).
# `test/integration/redirections_react_test.rb` parcourt toutes les clés de cette table, sauf les
# `my_semisto/*` (testées par `redirections_portail_test.rb` et `redirections_portail_depots_test.rb`)
# et `academio/experience_conversations#show` (testée à part), et aucune des actions « hors table ».
module RedirectionReact
  ACADEMY = "/app/academy".freeze
  CONTACTS = "/app/contacts".freeze
  COMPTE = "/app/account".freeze
  REGLAGES = "/app/hub/reglages".freeze
  REGLAGES_SIMPLES = "/app/hub/settings".freeze
  CONGES_SCOLAIRES = "/app/conges-scolaires".freeze
  ADMINISTRATIF = "/app/administratif".freeze
  # Single home for everyone (team and portal). Depth screens stay under `/app/member/…`.
  ACCUEIL = "/app".freeze
  MEMBRE = "/app/member".freeze
  SEMOS = "/app/semos".freeze
  MARKETPLACE = "/app/marketplace".freeze
  NOUVELLES = "/app/news".freeze
  REUNIONS = "/app/meetings".freeze
  PROJETS = "/app/projets".freeze
  EVENEMENTS = "/app/events".freeze
  TOUT = "/app/everything".freeze
  TACHES = "/app/taches".freeze
  RAPPORTS = "/app/rapports".freeze
  AGENDA = "/app/agenda".freeze
  RECHERCHE = "/app/recherche".freeze
  # Les paramètres d'une liste de pièces (Dépenses, Recettes), les mêmes des deux côtés ;
  # `filtres=aucun` dit « liste volontairement sans filtre » (la mémoire ne la remplace pas).
  LISTE_PIECES = %w[structure_id exercice status q quarter pole_id project_id justificatif montant_min montant_max piece filtres].freeze

  # « controller#action » => ->(params, id) { chemin React }
  ENTREES = {
    # --- Academio (lentille Academy) -------------------------------------------
    "academio/home#index" => ->(_p, _id) { ACADEMY },
    "academio/activities#index" => ->(p, _id) { avec(ACADEMY, p, "debut") },
    "academio/activities#show" => ->(_p, id) { "#{ACADEMY}/types/#{id}/sessions" },
    "academio/activities#new" => ->(p, _id) { avec("#{ACADEMY}/nouvelle", p, "type" => "training_type_id") },
    "academio/reporting#show" => ->(_p, _id) { "#{ACADEMY}/reporting/remplissage" },
    "academio/finances#show" => ->(_p, _id) { "#{ACADEMY}/reporting/finances" },
    "academio/locations#index" => ->(p, _id) { avec("#{ACADEMY}/reglages/lieux", p, "new") },
    "academio/locations#edit" => ->(_p, id) { "#{ACADEMY}/reglages/lieux/#{id}" },
    "academio/types#index" => ->(_p, _id) { "#{ACADEMY}/types" },
    "academio/types#new" => ->(_p, _id) { "#{ACADEMY}/types/new" },
    # Le gabarit d'un type : la fiche React (formulaire, modèle de coûts, suppression). `?retour=activite` (ouvert depuis
    # la page de l'activité) s'emporte : le fil, « Annuler » et l'enregistrement y ramènent. Le type est celui du hub (404 sinon).
    "academio/types#edit" => ->(p, id) { p["retour"] == "activite" ? "#{ACADEMY}/types/#{id}?retour=activite" : "#{ACADEMY}/types/#{id}" },
    # Les tâches d'Academy : `session_id` (la session que la garde a retrouvée parmi les projets ouverts) et `filtre=miennes`.
    "academio/tasks#index" => ->(p, _id) { avec("#{ACADEMY}/taches", p, "session_id", "filtre") },
    # La fiche d'une inscription à une session Academy : `id` est le participant que la garde a retrouvé, `liste` la racine
    # de sa liste de participants (la clé de la session React). Hors session, `projet` désigne le projet de l'outil Participants et la fiche s'ouvre dans ce projet.
    "participants#edit" => ->(p, id) do
      if p["projet"].present?
        "#{PROJETS}/#{p["projet"].to_i}/participants/#{p["liste"].to_i}/inscriptions/#{id}"
      else
        "#{ACADEMY}/sessions/#{p["liste"].to_i}/registrations/#{id}"
      end
    end,
    "academio/promo_codes#index" => ->(p, _id) { p["nouveau"].present? ? "#{ACADEMY}/reglages/codes-promo/nouveau" : "#{ACADEMY}/reglages/codes-promo" },
    "academio/promo_codes#edit" => ->(_p, id) { "#{ACADEMY}/reglages/codes-promo/#{id}" },
    "academio/ideas#index" => ->(p, _id) { p["nouveau"].present? ? "#{ACADEMY}/idees/nouvelle" : avec("#{ACADEMY}/idees", p, "q", "category", "tag") },
    "academio/ideas#edit" => ->(_p, id) { "#{ACADEMY}/idees/#{id}" },
    "academio/experience_slots#index" => ->(p, _id) { avec("#{ACADEMY}/experience", p, "year") },
    "academio/experience_slots#edit" => ->(_p, id) { "#{ACADEMY}/experience/#{id}" },
    "academio/experience_trainers#index" => ->(_p, _id) { "#{ACADEMY}/experience/formateurs" },
    "academio/experience_agreements#show" => ->(_p, _id) { "#{ACADEMY}/experience/convention" },
    "academio/experience_share_rules#index" => ->(_p, _id) { "#{ACADEMY}/experience/repartition" },
    "academio/experience_conversations#index" => ->(_p, _id) { "#{ACADEMY}/experience/messages" },
    "academio/experience_conversations#show" => ->(_p, id) { "#{ACADEMY}/experience/messages/#{id}" },
    "academio/contacts#index" => ->(p, _id) { avec("#{ACADEMY}/annuaire/reseau", p, "q", "tag_id", "page") },
    "academio/contacts#show" => ->(_p, id) { "#{ACADEMY}/contacts/#{id}" },
    "academio/contacts#new" => ->(p, _id) { avec("#{ACADEMY}/contacts/new", p, "role") },
    "academio/contacts#edit" => ->(_p, id) { "#{ACADEMY}/contacts/#{id}/edit" },
    # Le workflow d'un type : l'écran React est l'éditeur (étapes, actions, emails déjà en place, rôles) ;
    # `?step=` et `?new=` (étape ouverte dans le panneau v1) ne s'emportent pas, il ouvre ses formulaires à sa place.
    "academio/workflows#show" => ->(_p, id) { "#{ACADEMY}/types/#{id}/workflow" },
    "academio/participants#index" => ->(p, _id) { avec("#{ACADEMY}/annuaire", p, "type_id", "session_id", "q", "page") },
    "academio/facilitators#index" => ->(p, _id) { avec("#{ACADEMY}/annuaire/formateurs", p, "q", "page") },
    "academio/venues#index" => ->(p, _id) { avec("#{ACADEMY}/annuaire/lieux", p, "q", "page") },

    # --- Contacto (lentille Contacts) ------------------------------------------
    "contacto/home#index" => ->(_p, _id) { CONTACTS },
    # La v1 dit `portal`, `sort` et `dir` ; l'écran React `acces`, `tri` et `sens`.
    "contacto/contacts#index" => ->(p, _id) { avec(CONTACTS, p, "q", "type", "tag_id", "page", "acces" => "portal", "tri" => "sort", "sens" => "dir") },
    "contacto/contacts#show" => ->(_p, id) { "#{CONTACTS}/#{id}" },
    "contacto/contacts#new" => ->(p, _id) { avec("#{CONTACTS}/nouveau", p, "kind") },
    "contacto/merges#new" => ->(p, _id) { avec("#{CONTACTS}/fusion", p, "contact_id", "q") },
    "contacto/doublons#index" => ->(_p, _id) { "#{CONTACTS}/doublons" },

    # --- Administratio (lentille Administratif) --------------------------------
    # Les paramètres de cadre (structure, exercice) sont ceux que la garde du
    # contrôleur a RETENUS (structure du hub, année), passés à `redirige_vers_react`.
    "administratio/expenses#index" => ->(p, _id) { avec("#{ADMINISTRATIF}/depenses", p, *LISTE_PIECES) },
    "administratio/expenses#show" => ->(_p, id) { "#{ADMINISTRATIF}/depenses?#{{ piece: id }.to_query}" },
    "administratio/revenues#index" => ->(p, _id) { avec("#{ADMINISTRATIF}/recettes", p, *LISTE_PIECES) },
    "administratio/revenues#show" => ->(_p, id) { "#{ADMINISTRATIF}/recettes?#{{ piece: id }.to_query}" },
    # La caisse : la structure et l'exercice sont ceux que la garde a retenus (l'écran React regarde UNE caisse à la fois).
    "administratio/caisse#show" => ->(p, _id) { avec("#{ADMINISTRATIF}/caisse", p, "structure_id", "exercice") },
    "administratio/budgets#show" => ->(p, _id) { avec("#{ADMINISTRATIF}/budget", p, "structure_id", "annee") },
    "administratio/coda_imports#index" => ->(_p, _id) { "#{ADMINISTRATIF}/coda" },
    "administratio/coda_imports#show" => ->(_p, id) { "#{ADMINISTRATIF}/coda?#{{ import: id }.to_query}" },
    "administratio/volunteers#index" => ->(p, _id) { avec("#{ADMINISTRATIF}/volontaires", p, "structure_id", "exercice", "personne" => "piece") },
    "administratio/structures#index" => ->(_p, _id) { "#{ADMINISTRATIF}/structures" },
    "administratio/finance_categories#index" => ->(_p, _id) { "#{ADMINISTRATIF}/categories" },
    # Administratio, partie 2. Un id (`piece`, ou `pole`) n'est emporté que s'il est celui
    # d'un élément que la garde a retrouvé dans le hub.
    "administratio/membership_fee_rates#index" => ->(_p, _id) { "#{ADMINISTRATIF}/membres/bareme" },
    "administratio/general_assemblies#index" => ->(p, _id) { avec("#{ADMINISTRATIF}/assemblees", p, "structure_id", "exercice") },
    # « Nouvelle assemblée » est le tiroir `?piece=nouvelle` de la liste ; `structure_id` est celui que la garde a retenu.
    "administratio/general_assemblies#new" => ->(p, _id) { avec("#{ADMINISTRATIF}/assemblees", p.merge("piece" => "nouvelle"), "structure_id", "piece") },
    "administratio/invoice_email_templates#index" => ->(_p, _id) { "#{ADMINISTRATIF}/modeles-factures" },
    "administratio/invoice_email_templates#edit" => ->(p, _id) { avec("#{ADMINISTRATIF}/modeles-factures", p, "structure" => "structure_id", "pole" => "pole_id") },
    "administratio/peppol_invoices#index" => ->(p, _id) { avec("#{ADMINISTRATIF}/peppol", p, "vue", "facture") },
    "administratio/products#index" => ->(p, _id) { avec("#{ADMINISTRATIF}/produits", p, "piece") },
    "administratio/sales#index" => ->(p, _id) { avec("#{ADMINISTRATIF}/ventes", p, "exercice", "piece") },
    "administratio/sales#show" => ->(_p, id) { "#{ADMINISTRATIF}/ventes?#{{ piece: id }.to_query}" },

    # Administratio, partie 5 : le Rapprochement, les Mouvements et les formulaires des pièces. Les filtres du
    # Rapprochement (`account`, `direction`, `month`, `vue`, `tx`) sont ceux que la garde a BORNÉS au hub (voir
    # `Administratio::VersReact`), jamais ceux de la requête. « Nouvelle » dépense ou recette est le tiroir
    # `?piece=nouvelle` : `dupliquer` est une pièce du hub, `depuis` un mouvement du hub, `retour` le Rapprochement
    # d'où l'on vient (le `return_to` v1, mappé et borné). « Modifier » est le tiroir en mode `modifier`.
    "administratio/reconciliation#show" => ->(p, _id) { rapprochement(p) },
    "administratio/transactions#index" => ->(p, _id) { avec("#{ADMINISTRATIF}/mouvements", p, "exercice", "q", "status", "cash_account_id", "piece") },
    "administratio/transactions#show" => ->(_p, id) { "#{ADMINISTRATIF}/mouvements?#{{ piece: id }.to_query}" },
    "administratio/transactions#new" => ->(_p, _id) { "#{ADMINISTRATIF}/mouvements?piece=nouveau" },
    "administratio/transactions#edit" => ->(_p, id) { "#{ADMINISTRATIF}/mouvements?#{{ piece: id }.to_query}" },
    "administratio/expenses#new" => ->(p, _id) { avec("#{ADMINISTRATIF}/depenses", p.merge("piece" => "nouvelle"), "piece", "dupliquer", "depuis", "retour") },
    "administratio/expenses#edit" => ->(_p, id) { "#{ADMINISTRATIF}/depenses?#{{ piece: id, mode: "modifier" }.to_query}" },
    "administratio/revenues#new" => ->(p, _id) { avec("#{ADMINISTRATIF}/recettes", p.merge("piece" => "nouvelle"), "piece", "dupliquer", "depuis", "retour") },
    "administratio/revenues#edit" => ->(_p, id) { "#{ADMINISTRATIF}/recettes?#{{ piece: id, mode: "modifier" }.to_query}" },
    # Administratio, partie 5 : la liste des exercices ; l'échéancier ; les subsides, les factures de vente et les
    # frais kilométriques. Un id (`piece`, `fiche`) n'est emporté que s'il est celui d'un élément que la garde a
    # retrouvé dans le hub (un id d'ailleurs reste un 404, jamais une redirection).
    "administratio/fiscal_years#index" => ->(p, _id) { avec("#{ADMINISTRATIF}/exercices", p, "structure_id") },
    # L'échéancier : la structure et l'exercice (l'année demandée, sinon celle de la barre) sont ceux que la garde a
    # retenus. `?ancienne=1` garde la page v1 (sondes de la lentille).
    "administratio/deadlines#index" => ->(p, _id) { avec("#{ADMINISTRATIF}/echeancier", p, "structure_id", "exercice") },
    "administratio/subsidies#index" => ->(p, _id) { avec("#{ADMINISTRATIF}/subsides", p, "structure_id", "piece") },
    "administratio/subsidies#show" => ->(p, id) { avec("#{ADMINISTRATIF}/subsides", p.merge("piece" => id.to_s), "structure_id", "piece") },
    "administratio/subsidies#new" => ->(p, _id) { avec("#{ADMINISTRATIF}/subsides", p.merge("piece" => "nouveau"), "structure_id", "piece") },
    "administratio/subsidies#edit" => ->(p, id) { avec("#{ADMINISTRATIF}/subsides", p.merge("piece" => id.to_s, "mode" => "modifier"), "structure_id", "piece", "mode") },
    # Les factures de vente : « nouvelle » est le tiroir `?piece=nouvelle`, dupliqué (`dupliquer`) ou prérempli depuis une
    # recette (`recette`) ; « modifier » ne s'ouvre que sur un brouillon (la garde de la v1 renvoie une émise à sa fiche).
    # Le PDF, l'envoi (Peppol, courriel), « Marquer comme envoyée » et les gestes (POST) ne redirigent jamais.
    "administratio/sales_invoices#index" => ->(p, _id) { avec("#{ADMINISTRATIF}/factures", p, "status", "q", "piece") },
    "administratio/sales_invoices#show" => ->(_p, id) { "#{ADMINISTRATIF}/factures?#{{ piece: id }.to_query}" },
    "administratio/sales_invoices#new" => ->(p, _id) { avec("#{ADMINISTRATIF}/factures", p.merge("piece" => "nouvelle"), "piece", "dupliquer", "recette") },
    "administratio/sales_invoices#edit" => ->(_p, id) { "#{ADMINISTRATIF}/factures?#{{ piece: id, mode: "modifier" }.to_query}" },
    # Les frais km : le statut, l'exercice (celui de la barre, ou `tous`) et la note ouverte sont ceux que la garde a retenus.
    # « Modifier » et « Marquer payée » sont des gestes du tiroir : `geste` l'ouvre sur eux quand la personne peut les faire.
    "administratio/mileage_claims#index" => ->(p, _id) { avec("#{ADMINISTRATIF}/frais-km", p, "status", "exercice", "piece") },
    "administratio/mileage_claims#show" => ->(_p, id) { "#{ADMINISTRATIF}/frais-km?#{{ piece: id }.to_query}" },
    "administratio/mileage_claims#edit" => ->(_p, id) { "#{ADMINISTRATIF}/frais-km?#{{ piece: id, geste: "corriger" }.to_query}" },
    "administratio/mileage_claims#pay" => ->(_p, id) { "#{ADMINISTRATIF}/frais-km?#{{ piece: id, geste: "payer" }.to_query}" },

    # Administratio, partie 4 : la fiche d'un exercice est un tiroir de l'écran Exercices (`?fiche=`), l'annexe son
    # mode `annexe`. L'exercice est celui que la garde a retrouvé dans le hub, `structure_id` celle de l'exercice.
    "administratio/fiscal_years#show" => ->(p, id) { avec("#{ADMINISTRATIF}/exercices", p.merge("fiche" => id.to_s), "structure_id", "fiche") },
    "administratio/fiscal_years#annex" => ->(p, id) { avec("#{ADMINISTRATIF}/exercices", p.merge("fiche" => id.to_s, "mode" => "annexe"), "structure_id", "fiche", "mode") },

    # Administratio, partie 3 : « Ajouter un membre » est un tiroir de l'écran Membres ; le listing annuel
    # des clients assujettis a sa page React (`annee` est celle que la garde a retenue ; le fichier XML,
    # lui, reste servi par la v1 et par l'API).
    # La page d'un fournisseur (contact du hub, ou nom tapé) est le tiroir de l'écran Fournisseurs
    # (`?contact=` ou `?nom=`) ; `exercice` et `structure_id` sont ceux que la garde a retenus. Le
    # panneau (Turbo Frame) des listes v1 reste servi.
    # La liste : `annee` devient `exercice` (vide, `tous`), les rôles se croisent avec ceux du répertoire, le contact
    # ouvert (`piece` en v1) est celui que la garde a retrouvé dans le hub.
    "administratio/suppliers#index" => ->(p, _id) {
      base = avec("#{ADMINISTRATIF}/fournisseurs", p, "structure_id", "exercice", "q", "tri", "sens", "contact" => "piece")
      roles = Array(p["roles"]).grep(String) & AdministratioFournisseur::ROLES
      roles.empty? ? base : "#{base}#{base.include?("?") ? "&" : "?"}#{{ "roles" => roles }.to_query}"
    },
    "administratio/suppliers#show" => ->(p, id) { avec("#{ADMINISTRATIF}/fournisseurs", p.merge("contact" => id.to_s), "structure_id", "exercice", "contact") },
    "administratio/suppliers#par_nom" => ->(p, _id) { avec("#{ADMINISTRATIF}/fournisseurs", p, "structure_id", "exercice", "nom") },
    # La liste des Membres : les filtres de la v1 (`membership_type`, `fee_status`, `structure_id`) et le membre ouvert
    # (`piece`) sont ceux de l'écran React. Les panneaux (Turbo Frame), les gestes et les pages de promotion restent servis.
    "administratio/members#index" => ->(p, _id) { avec("#{ADMINISTRATIF}/membres", p, "structure_id", "membership_type", "fee_status", "piece") },
    "administratio/members#new" => ->(_p, _id) { "#{ADMINISTRATIF}/membres?piece=nouveau" },
    # Les pages de geste d'un membre sont des gestes de son tiroir (`?geste=`), ouverts sur un membre du hub (la garde
    # l'a retrouvé) : le type, la cotisation payée (offerte seulement s'il y en a une à régler), le registre (domicile,
    # sortie) et la section des adresses. La promotion de contacts est la page React du même nom.
    "administratio/members#edit_type" => ->(_p, id) { "#{ADMINISTRATIF}/membres?#{{ piece: id, geste: "type" }.to_query}" },
    "administratio/members#edit_fee" => ->(_p, id) { "#{ADMINISTRATIF}/membres?#{{ piece: id, geste: "payer" }.to_query}" },
    "administratio/members#edit_registry" => ->(_p, id) { "#{ADMINISTRATIF}/membres?#{{ piece: id, geste: "registre" }.to_query}" },
    "administratio/members#edit_emails" => ->(_p, id) { "#{ADMINISTRATIF}/membres?#{{ piece: id, geste: "adresses" }.to_query}" },
    "administratio/members#from_contacts" => ->(_p, _id) { "#{ADMINISTRATIF}/membres/promouvoir" },
    # « Nouvelle période » ouvre le formulaire du barème.
    "administratio/membership_fee_rates#new" => ->(_p, _id) { "#{ADMINISTRATIF}/membres/bareme?nouvelle=1" },
    # Le comptoir : « nouvelle vente » est le tiroir `?piece=nouvelle`, « corriger » le mode `modifier` ; « nouveau » et
    # « modifier » d'un produit et « modifier » d'une AG sont le tiroir de leur liste (la structure de l'AG est celle que
    # la garde a retrouvée, jamais celle de la requête).
    "administratio/sales#new" => ->(_p, _id) { "#{ADMINISTRATIF}/ventes?piece=nouvelle" },
    "administratio/sales#edit" => ->(_p, id) { "#{ADMINISTRATIF}/ventes?#{{ piece: id, mode: "modifier" }.to_query}" },
    "administratio/products#new" => ->(_p, _id) { "#{ADMINISTRATIF}/produits?piece=nouveau" },
    "administratio/products#edit" => ->(_p, id) { "#{ADMINISTRATIF}/produits?#{{ piece: id }.to_query}" },
    "administratio/general_assemblies#edit" => ->(p, id) { avec("#{ADMINISTRATIF}/assemblees", p.merge("piece" => id.to_s), "structure_id", "piece") },
    # La page TVA d'un trimestre : structure, exercice (ou `tous`) et trimestre sont ceux que la garde a retenus
    # (jamais ceux de la requête), l'onglet des pièces et le filtre « À corriger » sont ceux de la v1. Le fichier
    # Intervat, les gestes de dépôt et de régularisation restent servis par la v1 et par l'API.
    "administratio/tva#show" => ->(p, _id) { avec("#{ADMINISTRATIF}/tva", p, "structure_id", "exercice", "quarter", "onglet", "a_corriger") },
    "administratio/tva#listing" => ->(p, _id) { avec("#{ADMINISTRATIF}/tva/listing", p, "structure_id", "annee") },

    # --- Le composer d'un événement ou d'une séance -----------------------------------
    # « Ajouter » depuis le calendrier d'un projet : le composer React, avec ce projet pour calendrier cible
    # (`target_project_id` est celui que la garde a retrouvé dans les cibles de la personne, jamais celui de la
    # requête) et le hub courant. `retour` est le calendrier de CE projet, posé par la garde (jamais celui de la
    # requête) : « Annuler » y revient, comme sur la page v1. « Modifier » : le composer de l'événement. La modale Turbo du calendrier v1
    # (`/calendar` reste servi), la prise d'identité et `?ancienne=1` (où l'écran React renvoie pour un texte
    # d'hébergement ou de repas qui porte une pièce jointe) gardent la page v1.
    "schedule_entries#new" => ->(p, _id) { avec("#{EVENEMENTS}/new", p, "hub", "date", "target_project_id", "retour") },
    "schedule_entries#edit" => ->(_p, id) { "#{EVENEMENTS}/#{id}/edit" },

    # --- Le calendrier du hub : l'Agenda React ------------------------------------------
    # `/calendar` : la vue, le mois, « ce qui me concerne », la personne du hub, les projets que la personne lit, les pôles
    # (en clés de pastille), la recherche et « Événements / Tâches » sont ceux que la garde du contrôleur a RETENUS (jamais la
    # valeur brute de la requête). `/schedules/:id` (le calendrier d'un projet) : l'Agenda filtré sur CE projet, au mois visé.
    # `/calendar/new` en page pleine : le composer prérempli à ce jour, pour le hub courant. La modale Turbo, le flux iCal
    # (`/calendar/feed`, `/schedules/:id/ical`) et la création (POST) restent servis ; `/my/events` mène à `/calendar`.
    "calendar#index" => ->(p, _id) { avec(AGENDA, p, "vue", "date", "scope", "personne", "q", "projets", "favoris", "poles", "show") },
    "calendar#new_event" => ->(p, _id) { avec("#{EVENEMENTS}/new", p, "hub", "date") },
    "schedules#show" => ->(p, _id) { avec(AGENDA, p, "vue", "date", "projets") },

    # --- La page d'un projet -----------------------------------------------------------
    # L'accueil React du projet (jamais un gabarit ni une session Academy, jamais en prise d'identité :
    # voir `ProjectsController#projet_a_son_accueil_react?`).
    "projects#show" => ->(_p, id) { "#{PROJETS}/#{id}" },
    # L'accueil des projets (`/projects`) : l'écran React porte les mêmes blocs (QG, « À lire », projets mis en avant,
    # dossiers, favoris, récemment visités, personnes actives, modèles, archivés). Aucun paramètre ne voyage.
    # La racine `/` (même action, `racine` posé par `ProjectsController#index`, jamais lu de la requête) ouvre l'accueil
    # de l'app : c'est là qu'arrive qui tape my.semisto.org.
    "projects#index" => ->(p, _id) { p["racine"] == "1" ? ACCUEIL : PROJETS },

    # --- Projets et leurs outils (lot 1) ------------------------------------------
    # `projet` est celui du RECORDING que la garde a retrouvé dans le hub (jamais celui
    # de la requête) : voir `redirige_recording_vers_react`. Les réglages des listes suivies
    # sont une section de la page React de la colline (son historique reste en v1 : le ••• de
    # chaque entrée y offre « Copier le lien », que l'écran React n'a pas).
    "cloud_links#show" => ->(p, id) { "#{PROJETS}/#{p["projet"].to_i}/documents/lien/#{id}" },
    "hill_charts#settings" => ->(p, _id) { "#{PROJETS}/#{p["projet"].to_i}/taches/hill-chart#colline-reglages" },
    "todolist_template_copies#new" => ->(p, _id) { "#{PROJETS}/#{p["projet"].to_i}/taches/modeles" },

    # --- Projets et leurs outils (lot 2) --------------------------------------------
    # Même règle : `projet` est celui du recording retrouvé dans le hub. Pour un « nouveau », `id`
    # est celui du tableau, du dossier ou de l'outil où l'on écrit (l'écran React le lit en
    # `?tableau=`, `?dossier=` ou `?board=`). Une rétro et ses post-its portent leur tableau
    # (`board`) et l'étape (`step`) que la garde a retrouvés.
    "cloud_links#new" => ->(p, id) { "#{PROJETS}/#{p["projet"].to_i}/documents/liens/nouveau?#{{ dossier: id }.to_query}" },
    "card_columns#show" => ->(p, id) { "#{PROJETS}/#{p["projet"].to_i}/colonnes/#{id}" },
    "cards#show" => ->(p, id) { "#{PROJETS}/#{p["projet"].to_i}/cartes/#{id}" },
    "retrospectives#new" => ->(p, id) { "#{PROJETS}/#{p["projet"].to_i}/retrospectives/new?#{{ board: id }.to_query}" },
    "retrospectives#show" => ->(p, id) { avec("#{PROJETS}/#{p["projet"].to_i}/retrospectives/#{id}", p, "board", "step") },
    # L'ancre du post-it (`#retro_note_<id>`, celle de la v1) est gardée : l'écran React y fait défiler.
    "retro_notes#show" => ->(p, id) { "#{avec("#{PROJETS}/#{p["projet"].to_i}/retrospectives/#{p["retro"].to_i}", p, "board", "step")}#retro_note_#{id.to_i}" },
    "inbox_forwards#show" => ->(p, id) { "#{PROJETS}/#{p["projet"].to_i}/forwards/#{id}" },
    # L'historique de la colline est une section de sa page React (« Historique de la progression »).
    "hill_charts#history" => ->(p, _id) { "#{PROJETS}/#{p["projet"].to_i}/taches/hill-chart#colline-historique" },

    # --- Projets et leurs outils (lot 3 : messages) -----------------------------------
    # La page d'un message, et le composeur d'un tableau (`id` est celui du tableau : l'écran React
    # le lit en `?tableau=`). `projet` est celui du recording retrouvé dans le hub.
    "messages#show" => ->(p, id) { "#{PROJETS}/#{p["projet"].to_i}/messages/#{id}" },
    "messages#new" => ->(p, id) { "#{PROJETS}/#{p["projet"].to_i}/messages/nouveau?#{{ tableau: id }.to_query}" },

    # --- Projets et leurs outils (lot 4 : documents) ------------------------------------
    # La page d'un document, et son composeur dans un dossier (`id` est celui du dossier : l'écran React
    # le lit en `?dossier=`). `projet` est celui du recording retrouvé dans le hub.
    "documents#show" => ->(p, id) { "#{PROJETS}/#{p["projet"].to_i}/documents/document/#{id}" },
    "documents#new" => ->(p, id) { "#{PROJETS}/#{p["projet"].to_i}/documents/nouveau?#{{ dossier: id }.to_query}" },

    # --- Projets et leurs outils (lot 5 : fichiers) -------------------------------------
    # La page d'un fichier du coffre. `?ancienne=1` la garde en v1 (voir `UploadsController#show`).
    "uploads#show" => ->(p, id) { "#{PROJETS}/#{p["projet"].to_i}/documents/fichier/#{id}" },

    # --- Projets et leurs outils (lot 6 : pages d'outil) ---------------------------------
    # Même règle que les lots précédents (`projet` est celui du recording retrouvé dans le hub), plus les exceptions
    # de la page d'un projet : prise d'identité, `?ancienne=1` et cadre Turbo (voir `redirige_outil_vers_react`).
    # La page d'une liste et celle d'une tâche ; le tableau de cartes (`filter`, le filtre de la v1, s'emporte) ; la
    # boîte de transferts et la liste des rétros (`board` : le tableau de rétros que la garde a retrouvé). Les
    # composeurs de la modale v1 : « Ajouter une colonne » est le bouton du tableau (`id` est celui du tableau),
    # « Ajouter une carte » le composeur React réglé sur la colonne (`tableau` est celui de la colonne, jamais de la
    # requête) ; le composeur de la colline mène à la page de la colline, où « Mettre à jour » ouvre le même geste.
    "todolists#show" => ->(p, id) { "#{PROJETS}/#{p["projet"].to_i}/todolists/#{id}" },
    "todos#show" => ->(p, id) { "#{PROJETS}/#{p["projet"].to_i}/todos/#{id}" },
    "card_tables#show" => ->(p, id) { avec("#{PROJETS}/#{p["projet"].to_i}/tableaux/#{id}", p, "filter") },
    "card_columns#new" => ->(p, id) { "#{PROJETS}/#{p["projet"].to_i}/tableaux/#{id}" },
    "cards#new" => ->(p, id) { "#{PROJETS}/#{p["projet"].to_i}/tableaux/#{p["tableau"].to_i}/cartes/nouvelle?#{{ colonne: id }.to_query}" },
    "inboxes#show" => ->(p, id) { "#{PROJETS}/#{p["projet"].to_i}/inboxes/#{id}" },
    "retrospective_boards#show" => ->(p, id) { "#{PROJETS}/#{p["projet"].to_i}/retrospectives?#{{ board: id }.to_query}" },
    "hill_charts#composer" => ->(p, _id) { "#{PROJETS}/#{p["projet"].to_i}/taches/hill-chart" },

    # --- Racines d'outil : Messages (PR « racines d'outil, 1/3 ») ------------------------------------------------------
    # Le tableau de messages : `id` est le tableau (l'écran React le lit en `?tableau=`), `sort` (le tri de la v1) devient
    # `tri`, `category` (l'id de la catégorie) devient `categorie`, `q` voyage ; tous trois sont ceux que la garde a bornés.
    # « Modifier les catégories… » est l'écran des catégories du même tableau.
    "message_boards#show" => ->(p, id) { avec("#{PROJETS}/#{p["projet"].to_i}/messages", p.merge("tableau" => id.to_s), "tableau", "q", "tri" => "sort", "categorie" => "category") },
    "message_categories#index" => ->(p, id) { "#{PROJETS}/#{p["projet"].to_i}/messages/categories?#{{ tableau: id }.to_query}" },

    # --- Racines d'outil : Tâches (PR « racines d'outil, 2/3 ») -------------------------------------------------------
    # Le todoset d'un projet (`id` est le todoset que la garde a retrouvé ; l'écran React sert le premier outil Tâches du
    # projet, `LienV2.todoset_lisible?`) : `q` est le « Filtrer… » que la garde a nettoyé. Les listes terminées dépliées
    # (`completed`) ne voyagent pas : l'écran React les retient par personne.
    "todosets#show" => ->(p, _id) { avec("#{PROJETS}/#{p["projet"].to_i}/taches", p, "q") },

    # --- Racines d'outil : Docs (PR « racines d'outil, 3/3 ») ----------------------------------------------------------
    # Un coffre « Docs & fichiers », sa racine ou un de ses dossiers (`id` est le dossier que la garde a retrouvé, rattaché à
    # un coffre visible du projet) : `sort` (le tri de la v1, jamais le défaut) devient `tri`, `type` (dossiers, documents,
    # fichiers, liens cloud) devient `type` en français, `file_type` (l'extension) devient `fichier`. Le filtre texte de la
    # v1 (`q`, une recherche plein texte) ne voyage pas : l'écran React filtre les noms de la liste affichée.
    "vaults#show" => ->(p, id) { coffre("#{PROJETS}/#{p["projet"].to_i}/documents/#{id}", p) },

    # Les Documents d'Academy (`academio/documents#show`) : le coffre du projet « maison » du pôle, dans la lentille. `id` est
    # le dossier que la garde a retrouvé sous la racine (nil pour la racine), les filtres sont ceux d'un coffre de projet.
    "academio/documents#show" => ->(p, id) { coffre("#{ACADEMY}/documents#{"/#{id}" if id}", p) },

    # Les pages d'un PROJET (`id` est celui du projet que la garde a retrouvé dans le hub) : son reporting (heures,
    # finances, rapport de design) et ses réglages (nom, description, onglets, image ; la v1 reste servie pour une
    # description que l'éditeur ne sait pas garder). « Modifier mes heures » : `id` est la ligne de MES heures, `retour`
    # l'événement que la garde a résolu dans le hub.
    "reporting#show" => ->(_p, id) { "#{PROJETS}/#{id}/reporting" },
    "projects#edit" => ->(_p, id) { "#{PROJETS}/#{id}/reglages" },
    "timesheets#edit" => ->(p, id) { avec("/app/timesheets/#{id}/edit", p, "retour") },

    # --- Sous-pages d'un événement, réglages du hub, Réseau, Contacts, Playbook (« réglages fin ») ---------------
    # Les sous-pages d'un événement (`id` est le recording de l'événement que la garde a retrouvé dans le hub, ouvert et
    # écrit par la personne ; `hub` est celui de la garde) : l'éditeur du formulaire d'inscription, le pointage (le CSV
    # reste servi), le composer de la prochaine édition (`next_from` est l'édition terminée ; `target_project_id` son
    # projet, retenu par la garde quand c'est un calendrier cible de la personne) et « Créer la page » (la réunion ou
    # l'événement, selon `reunion`, comme `schedule_entries#show`).
    "schedule_entries/registration_forms#edit" => ->(p, id) { avec("#{EVENEMENTS}/#{id}/registration-form", p, "hub") },
    "schedule_entries/registrations#index" => ->(p, id) { avec("#{EVENEMENTS}/#{id}/registrations", p, "hub") },
    "schedule_entries/next_editions#new" => ->(p, id) { avec("#{EVENEMENTS}/new", p.merge("next_from" => id.to_s), "hub", "target_project_id", "next_from") },
    "schedule_entries/pages#new" => ->(p, id) { p["reunion"] == "true" ? "#{REUNIONS}/#{id}" : "#{EVENEMENTS}/#{id}" },
    # Les réglages du hub : le tableau de bord (`?ancienne=1` le garde servi, sonde des lentilles), la corbeille, les
    # modèles de projet (actifs et archivés : une seule page React), la réassignation (la personne et le projet sont
    # ceux que la garde a retrouvés dans le hub), les carnets (la page React ouvre le formulaire et les lecteurs sur
    # place : « modifier » ne redirige que si le descriptif tient dans l'éditeur) et les savoirs de Nova (`new`, `edit` :
    # le formulaire s'ouvre dans la page React ; `?ancienne=1` garde la page v1, que prouve le banc Lexxy).
    # « Réglages de l'outil » d'un projet (nom, cases propres au type, retrait) : `projet` est celui que la garde a
    # retrouvé dans le hub, `id` l'outil. Les onglets, le Chat et le Calendrier ; `?ancienne=1` garde la page v1.
    "tools#edit" => ->(p, id) { "#{PROJETS}/#{p["projet"].to_i}/reglages/outils/#{id}" },
    # Le sélecteur de hub : l'écran « Mes hubs » de l'app. Une personne sans hub, `?ancienne=1` et la prise d'identité
    # gardent la page v1 (`HubsController#index`).
    "hubs#index" => ->(_p, _id) { "/app/hubs" },
    # Les catégories financières du hub (admin du hub, sans la lentille `administratio`) et la fusion de personnes du hub
    # (`survivor_id` et `absorbed_id` sont ceux que la garde a retrouvés dans le hub, jamais ceux de la requête).
    "hub_settings/finance_categories#index" => ->(_p, _id) { "#{REGLAGES}/categories-financieres" },
    "adminland/people_merges#new" => ->(p, _id) { avec("#{REGLAGES_SIMPLES}/people-merges", p, "survivor_id", "absorbed_id") },
    # Un outil Participants posé sur un projet qui n'est pas une formation : vide, l'accueil React du projet ; avec des
    # inscriptions, des tarifs ou des packs (`donnees`), son écran `/app/projets/:projet/participants/:liste`, où `?collect=`
    # ouvre « Encaisser » sur une ligne (la page d'une formation, elle, mène à `/app/academy/sessions/:id` hors de cette table).
    "participant_lists#show" => ->(p, id) do
      projet = "#{PROJETS}/#{p["projet"].to_i}"
      p["donnees"].present? ? avec("#{projet}/participants/#{id}", p, "collect") : projet
    end,
    "hub_settings/dashboard#index" => ->(_p, _id) { REGLAGES_SIMPLES },
    "hub_settings/trash#index" => ->(_p, _id) { "#{REGLAGES}/trash" },
    "hub_settings/templates#index" => ->(_p, _id) { "#{REGLAGES}/modeles" },
    "hub_settings/templates#archived" => ->(_p, _id) { "#{REGLAGES}/modeles" },
    "hub_settings/reassignments#new" => ->(p, _id) { avec("#{REGLAGES_SIMPLES}/reassign", p, "person_id", "project_id") },
    "hub_settings/carnets#new" => ->(_p, _id) { "#{REGLAGES}/notebooks" },
    "hub_settings/carnets#show" => ->(_p, _id) { "#{REGLAGES}/notebooks" },
    "hub_settings/carnets#edit" => ->(_p, _id) { "#{REGLAGES}/notebooks" },
    "hub_settings/nova_skills#new" => ->(_p, _id) { "#{REGLAGES_SIMPLES}/nova" },
    "hub_settings/nova_skills#edit" => ->(_p, _id) { "#{REGLAGES_SIMPLES}/nova" },
    # Réseau : l'édition d'un savoir global se fait dans la page React ; `?ancienne=1` garde la page v1 (sonde de la lentille).
    "network/nova_skills#edit" => ->(_p, _id) { "/app/network/nova" },
    # Contacts : « Modifier » mène au formulaire React quand les notes tiennent dans l'éditeur ; sinon, et en `?ancienne=1`
    # (sonde de la lentille), la page v1 reste servie.
    "contacto/contacts#edit" => ->(_p, id) { "#{CONTACTS}/#{id}/modifier" },
    # Playbook : « Modifier » un chapitre ou une page mène au formulaire React quand le texte tient dans l'éditeur.
    "playbook_chapters#edit" => ->(_p, id) { "/app/playbook/chapitres/#{id}/modifier" },
    "playbook_pages#edit" => ->(_p, id) { "/app/playbook/pages/#{id}/modifier" },

    # --- Les écrans transverses du hub -------------------------------------------------
    # Tout (le lanceur, Messages, Fichiers, Tâches et Commentaires), les Rapports, Mon activité, les Signets et Mes heures. La
    # garde (hub courant) passe avant ; aucun id ne voyage, et ce que la requête porte est BORNÉ par le contrôleur : la personne
    # d'un filtre est un membre du hub (`person_id`), les dates sont des dates, le preset, la période et le type sont ceux que
    # l'écran offre. `?ancienne=1` et la prise d'identité gardent la page v1 (voir `redirige_ecran_du_hub_vers_react`) ; les
    # exports (CSV), les panneaux de la barre (`tray`, `popup`), les gestes (POST, PATCH, DELETE) et le calendrier ne sont jamais
    # redirigés par ces entrées.
    "everything#index" => ->(_p, _id) { TOUT },
    "everything#messages" => ->(p, _id) { avec("#{TOUT}/messages", p, "person" => "person_id") },
    "everything#tasks" => ->(p, _id) { avec("#{TOUT}/tasks", p, "person" => "person_id") },
    "everything#files" => ->(p, _id) { avec("#{TOUT}/files", p, "person" => "person_id") },
    "everything#comments" => ->(p, _id) { avec("#{TOUT}/comments", p, "person" => "person_id") },
    "reports#index" => ->(_p, _id) { RAPPORTS },
    "reports#upcoming" => ->(_p, _id) { "#{RAPPORTS}/a-venir" },
    "reports#overdue" => ->(_p, _id) { "#{RAPPORTS}/retards" },
    "reports#unassigned" => ->(_p, _id) { "#{RAPPORTS}/non-assignes" },
    # Le débit : l'écran React offre 7, 30 ou 90 jours (comme la v1) et les trois types ; le reste tombe.
    "reports#throughput" => ->(p, _id) {
      bornes = { "days" => (p["days"] if %w[7 30 90].include?(p["days"])), "kind" => (p["kind"] if %w[todo card].include?(p["kind"])) }.compact
      avec("#{RAPPORTS}/debit", bornes, "days", "kind")
    },
    # Les feuilles de temps : dates, personne et projet sont ceux que la garde a retenus (personne du hub, projet actif du hub).
    "reports#timesheets" => ->(p, _id) { avec("#{RAPPORTS}/timesheets", p, "from", "to", "person_id", "project_id") },
    # Mes tâches : `completed=1` ouvre la vue « Terminées » ; « Ce que j'ai confié » est la vue « Assignées par moi »
    # (`completed=1` y déplie « Voir ce qui est fait »). Le filtre `q` est celui que le contrôleur a borné.
    # La v1 montrait toutes les tâches groupées par projet : la vue « Toutes » par projet, ou « Terminées » si `completed=1`.
    "my_tasks#index" => ->(p, _id) { avec(TACHES, p.slice("q").merge(p["completed"] == "1" ? { "vue" => "terminees" } : { "vue" => "toutes", "groupe" => "projet" }), "vue", "groupe", "q") },
    "my_tasks#assigned" => ->(p, _id) { avec(TACHES, p.slice("q").merge("vue" => "confiees", "fait" => ("1" if p["completed"] == "1")).compact, "vue", "q", "fait") },
    # La recherche : les paramètres de la v1 (`tool`, `sort`, `range`, `person_id`, `hide_chats`, `archived`,
    # `project_ids`) sont ceux que `SearchController` a BORNÉS ; l'écran React les nomme `outil`, `tri`, `periode`,
    # `personne`, `sans_chats`, `archives` et `projets`. Le panneau de saut (`mode=jump`) reste servi.
    "search#index" => ->(p, _id) {
      avec(RECHERCHE, p, "q", "hub", "outil" => "tool", "tri" => "sort", "periode" => "range", "personne" => "person_id",
                         "sans_chats" => "hide_chats", "archives" => "archived", "projets" => "project_ids")
    },
    "my_activity#index" => ->(p, _id) { avec("/app/my/activity", p, "q") },
    # Boosts removed from the React surface: old bookmarks land on home.
    "boosts#index" => ->(_p, _id) { "/app/" },
    "my_bookmarks#index" => ->(_p, _id) { "/app/bookmarks" },
    # Mes heures : un preset connu, ou deux dates (lues par `MyTimesheetsReport.date`) qui priment. Le CSV reste servi.
    "my_timesheets#index" => ->(p, _id) { avec("/app/my/timesheets", p, "preset", "from", "to") },

    # --- Compte ----------------------------------------------------------------
    "account#show" => ->(_p, _id) { COMPTE },
    "account#password" => ->(_p, _id) { "#{COMPTE}/password" },
    "account#language" => ->(_p, _id) { "#{COMPTE}/language" },
    "account#preferences" => ->(_p, _id) { "#{COMPTE}/preferences" },
    "account#notifications" => ->(_p, _id) { "#{COMPTE}/notifications" },
    "account#api_tokens" => ->(_p, _id) { "#{COMPTE}/api_tokens" },

    # --- Réglages du hub (admins du hub) ---------------------------------------
    # Deux familles d'adresses React : `/app/hub/reglages/…` (organisation, données,
    # Semos, carnets) et `/app/hub/settings/…` (réglages simples).
    "hub_settings/poles#index" => ->(_p, _id) { "#{REGLAGES}/poles" },
    "hub_settings/message_categories#index" => ->(_p, _id) { "#{REGLAGES}/categories-messages" },
    "hub_settings/exports#index" => ->(_p, _id) { "#{REGLAGES}/exports" },
    "hub_settings/email_deliveries#index" => ->(p, _id) { avec("#{REGLAGES}/emails", p, "q", "kind", "status", "page") },
    "hub_settings/marketplace#show" => ->(_p, _id) { "#{REGLAGES}/marketplace" },
    "hub_settings/carnets#index" => ->(_p, _id) { "#{REGLAGES}/notebooks" },
    "hub_settings/carnet_team#show" => ->(_p, _id) { "#{REGLAGES}/notebook-team" },
    "hub_settings/carnet_requests#index" => ->(_p, _id) { "#{REGLAGES}/notebook-requests" },
    "hub_settings/fiscality#show" => ->(_p, _id) { "#{REGLAGES_SIMPLES}/taxes" },
    "hub_settings/finances#show" => ->(_p, _id) { "#{REGLAGES_SIMPLES}/finances" },
    "hub_settings/welcome_screen#show" => ->(_p, _id) { "#{REGLAGES_SIMPLES}/welcome-screen" },
    "hub_settings/google_calendar#index" => ->(_p, _id) { "#{REGLAGES_SIMPLES}/google-calendar" },
    "hub_settings/api_tokens#index" => ->(_p, _id) { "#{REGLAGES_SIMPLES}/api-tokens" },
    # Réglages du hub, lot 3.
    "hub_settings/groups#index" => ->(_p, _id) { "#{REGLAGES}/groupes" },
    "hub_settings/tools#index" => ->(_p, _id) { "#{REGLAGES}/outils" },
    "hub_settings/projects#index" => ->(_p, _id) { "#{REGLAGES}/projets" },
    "hub_settings/school_holidays#index" => ->(_p, _id) { CONGES_SCOLAIRES },
    "hub_settings/meeting_types#index" => ->(_p, _id) { "#{REGLAGES}/types-reunion" },
    "hub_settings/meeting_types#show" => ->(_p, _id) { "#{REGLAGES}/types-reunion" },
    "hub_settings/nova_skills#index" => ->(_p, _id) { "#{REGLAGES_SIMPLES}/nova" },
    "hub_settings/nova_skill_repos#index" => ->(_p, _id) { "#{REGLAGES_SIMPLES}/nova" },
    "hub_settings/semos_outlets#index" => ->(_p, _id) { "#{REGLAGES}/semos-outlets" },
    # Personnes et rôles : l'écran React porte la liste (nom, connexion, dernière visite, rôle, niveau Projets, accès aux
    # lentilles, menu), l'invitation en lot et l'étape « dans quels projets ? ». Cette étape (`invitation_assignments#new`)
    # est `?affecter=` de la même page : `user_ids` est celui que la garde a borné au hub (jamais celui de la requête).
    "hub_settings/people#index" => ->(_p, _id) { "#{REGLAGES}/personnes" },
    "hub_settings/invitation_assignments#new" => ->(p, _id) { avec("#{REGLAGES}/personnes", p, "affecter" => "user_ids") },
    # Gestes isolés : la bibliothèque des modèles de liste (liste, ajout, modification, suppression) et la
    # page d'un type de réunion. Le modèle ou le type est celui que la garde a retrouvé dans le hub (un id
    # étranger reste un 404).
    "hub_settings/todolist_templates#index" => ->(_p, _id) { "#{REGLAGES}/modeles-listes" },
    "hub_settings/todolist_templates#show" => ->(_p, _id) { "#{REGLAGES}/modeles-listes" },
    "meeting_types#show" => ->(_p, id) { "#{REUNIONS}/types/#{id}" },
    # La page d'un dossier de projets : le hub est retenu par la garde (le dossier est cherché dans le hub courant).
    "folders#show" => ->(p, id) { avec("#{PROJETS}/dossiers/#{id}", p, "hub") },

    # « Nouveau projet » : le type (`kind`) devient `type`, le hub est celui de la garde (jamais celui de la
    # requête). Le contrôleur ne redirige pas une création lancée depuis une lentille (`return_to`,
    # `training_type_id`) : l'écran React ne sait pas y ramener.
    "projects#new" => ->(p, _id) { avec("#{PROJETS}/nouveau", p, "hub", "type" => "kind") },
    # L'annuaire des projets : la vue « Tous les projets » de l'écran React ; `scope=mine` en est la vue par défaut.
    "projects#directory" => ->(p, _id) { p["scope"] == "mine" ? PROJETS : "#{PROJETS}?vue=tous" },

    # --- Portail My Semisto (session du portail : membres, Semos, marketplace) --
    "my_semisto/dashboard#show" => ->(_p, _id) { ACCUEIL },
    "my_semisto/profile#show" => ->(_p, _id) { "#{MEMBRE}/profile" },
    "my_semisto/directory#show" => ->(_p, _id) { "#{MEMBRE}/directory" },
    "my_semisto/directory#member" => ->(_p, id) { "#{MEMBRE}/directory/#{id}" },
    "my_semisto/academy#index" => ->(_p, _id) { "#{MEMBRE}/activities" },
    "my_semisto/academy#show" => ->(_p, id) { "#{MEMBRE}/activities/#{id}" },
    "my_semisto/nouvelles#show" => ->(_p, id) { "#{NOUVELLES}/#{id}" },
    "my_semisto/membership#show" => ->(_p, _id) { "#{MEMBRE}/membership" },
    "my_semisto/member_card#show" => ->(_p, _id) { "#{MEMBRE}/card" },
    "my_semisto/herbarium#show" => ->(_p, _id) { "#{MEMBRE}/herbarium" },
    "my_semisto/assemblies#show" => ->(_p, id) { "#{MEMBRE}/assemblies/#{id}" },
    "my_semisto/carnets#index" => ->(_p, _id) { "#{MEMBRE}/notebooks" },
    "my_semisto/carnets#show" => ->(_p, id) { "#{MEMBRE}/notebooks/#{id}" },
    "my_semisto/carnet_proposals#new" => ->(_p, _id) { "#{MEMBRE}/notebooks/propose" },
    "my_semisto/carnet_requests#index" => ->(_p, _id) { "#{MEMBRE}/notebooks/requests" },
    "my_semisto/carnet_workshop#index" => ->(_p, _id) { "#{MEMBRE}/notebooks/workshop" },
    "my_semisto/missions#show" => ->(_p, id) { "#{MEMBRE}/missions/#{id}" },
    "my_semisto/missions#new" => ->(_p, _id) { "#{MEMBRE}/missions/new" },
    "my_semisto/missions#edit" => ->(_p, id) { "#{MEMBRE}/missions/#{id}/edit" },
    "my_semisto/missions#index" => ->(p, _id) { avec("#{MEMBRE}/missions", p, "q", "category") },
    "my_semisto/mission_proposals#new" => ->(_p, _id) { "#{MEMBRE}/missions/propose" },
    "my_semisto/hero_profile#show" => ->(_p, _id) { "#{MEMBRE}/missions/positioning" },
    "my_semisto/hero_journey#show" => ->(_p, _id) { "#{MEMBRE}/missions/journey" },
    # La v1 dit `hero-du-mois`, l'écran React `hero-month`. Le hub est celui que la garde a retenu.
    "my_semisto/heroes_together#hero_month" => ->(p, _id) { avec("#{MEMBRE}/missions/hero-month", p, "hub_id") },
    "my_semisto/welcome_quest#index" => ->(p, _id) { avec("#{MEMBRE}/missions/welcome", p, "q") },
    "my_semisto/mission_team#engagement" => ->(_p, id) { "#{MEMBRE}/missions/#{id}/engagement" },
    "my_semisto/trainer#show" => ->(_p, id) { "#{MEMBRE}/trainer/#{id}" },
    "my_semisto/trainer#index" => ->(_p, _id) { "#{MEMBRE}/trainer" },
    "my_semisto/experience#index" => ->(_p, _id) { "#{MEMBRE}/experience" },
    "my_semisto/experience#show" => ->(_p, id) { "#{MEMBRE}/experience/#{id}" },
    "my_semisto/experience#conversation" => ->(p, id) { "#{MEMBRE}/experience/#{id}/messages/#{p["relais"].to_i}" },
    "my_semisto/experience#expenses" => ->(_p, id) { "#{MEMBRE}/experience/#{id}/expenses" },
    "my_semisto/experience#attendance" => ->(_p, id) { "#{MEMBRE}/experience/#{id}/presences" },
    "my_semisto/semos#show" => ->(_p, _id) { SEMOS },
    "my_semisto/semos#charter" => ->(_p, _id) { "#{SEMOS}/charter" },
    # La v1 dit `a` (le destinataire), l'écran React `to`.
    "my_semisto/semos_transfers#new" => ->(p, _id) { avec("#{SEMOS}/send", p, "to" => "a") },
    "my_semisto/semos_guide#index" => ->(p, _id) { avec("#{SEMOS}/guide", p, "q") },
    # Le chapitre est celui que la garde a reconnu (`SemosGuide.chapter?`), jamais le brut de l'adresse.
    "my_semisto/semos_guide#show" => ->(p, _id) { "#{SEMOS}/guide/#{ERB::Util.url_encode(p["chapitre"])}" },
    "my_semisto/semos_outlets#show" => ->(_p, id) { "#{MARKETPLACE}/semisto/#{id}" },
    "my_semisto/marketplace#index" => ->(p, _id) { avec(MARKETPLACE, p, "filter", "kind", "q", "pay", "validated") },
    "my_semisto/marketplace#review" => ->(_p, _id) { "#{MARKETPLACE}/review" },
    "my_semisto/marketplace#new" => ->(p, _id) { avec("#{MARKETPLACE}/new", p, "kind") },
    "my_semisto/marketplace#edit" => ->(_p, id) { "#{MARKETPLACE}/#{id}/edit" },
    "my_semisto/marketplace#show" => ->(_p, id) { "#{MARKETPLACE}/#{id}" },
    "my_semisto/marketplace_orders#index" => ->(_p, _id) { "#{MARKETPLACE}/orders" },
    "my_semisto/marketplace_orders#show" => ->(p, id) { avec("#{MARKETPLACE}/orders/#{id}", p, "paid") }
  }.freeze

  class << self
    # Le chemin React de « controller#action », avec les paramètres utiles de la
    # requête v1. `id` est celui d'un élément DÉJÀ retrouvé par la garde du contrôleur.
    # `retenus` : ce que la garde a décidé à la place de la requête (la structure par
    # défaut quand aucune n'est demandée, l'année d'un exercice) : il PRIME sur les
    # paramètres de la requête ; nil dit « la garde n'a rien retenu » : le paramètre de
    # la requête (une structure d'un autre hub, une personne hors liste) tombe.
    def chemin(cle, params = {}, id: nil, **retenus)
      params = (params.respond_to?(:to_unsafe_h) ? params.to_unsafe_h : params.to_h).stringify_keys
      retenus.each { |nom, valeur| valeur.nil? ? params.delete(nom.to_s) : params[nom.to_s] = valeur.to_s }
      ENTREES.fetch(cle).call(params, id&.to_i)
    end

    # Le Rapprochement React d'après les paramètres de la page v1 (`vue`, `account`, `direction`, `month`, `q`, `page`,
    # `tx`). `base` : `/app/administratif/rapprochement` pour une redirection, l'adresse du routeur de l'app
    # (`/administratif/rapprochement`) pour le `retour` d'une pièce créée depuis un mouvement.
    def rapprochement(params, base: "#{ADMINISTRATIF}/rapprochement")
      avec(base, params, "q", "page", "exercice", "status" => "vue", "compte" => "account", "sens" => "direction", "mois" => "month", "piece" => "tx")
    end

    private

    # Un coffre « Docs & fichiers » : `sort` (le tri de la v1, jamais le défaut) devient `tri`, `type` (dossiers, documents,
    # fichiers, liens cloud) devient `type` en français, `file_type` (l'extension) devient `fichier`.
    def coffre(base, params)
      tri = { "name" => "nom", "recent" => "recents", "manual" => "manuel" }[params["sort"]]
      type = { "folders" => "dossiers", "documents" => "documents", "uploads" => "fichiers", "cloud_links" => "liens" }[params["type"]]
      avec(base, params.merge("tri" => tri, "type" => type), "tri", "type", "fichier" => "file_type")
    end

    # Ajoute au chemin les paramètres demandés quand la requête les porte : un nom
    # (même nom des deux côtés) ou « nom React » => « nom v1 ». Seules les valeurs
    # simples passent (jamais un tableau ni un hash forgé), jamais une valeur vide.
    def avec(base, params, *memes, **renommes)
      cles = memes.to_h { |k| [ k, k ] }.merge(renommes.transform_keys(&:to_s))
      requete = cles.filter_map do |react, v1|
        valeur = params[v1]
        [ react, valeur.to_s ] if valeur.is_a?(String) && valeur.present?
      end
      requete.empty? ? base : "#{base}?#{requete.to_h.to_query}"
    end
  end
end
