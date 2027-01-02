Rails.application.routes.draw do
  # T7d (ISC-502) — ActionCable (présence + curseurs + mutations live de
  # l'éditeur Conception). Premier canal de l'app : le mount n'existait pas.
  mount ActionCable.server => "/cable"

  # ===== design.semisto.org — LES PLANS PUBLIÉS (#1326, ISC-1387/1390) =====
  # La vitrine. Un hôte à part, SANS session : la racine y est l'espace des
  # slugs de plans publiés, et rien d'autre n'y est monté. Déclaré EN TÊTE pour
  # que `:slug` gagne sur les routes internes de l'app — le catch-all d'un hôte
  # dédié suit la même logique que celui de My Semisto, quinze lignes plus bas.
  #
  # Le DNS (Cloudflare) et le domaine Coolify sont le geste de Michael : tant
  # qu'ils ne sont pas posés, les MÊMES actions se servent sur l'app, à
  # `/plans/:slug` (cf. plus bas). Le code n'attend rien pour être vrai.
  design_host = Class.new do
    def matches?(request)
      request.host.to_s == (ENV["DESIGN_HOST"].presence || "design.semisto.org") ||
        request.host.to_s.start_with?("design.")
    end
  end.new

  constraints(design_host) do
    # La sonde de santé reste joignable sur l'hôte dédié : sans elle, « up »
    # serait lu comme un slug de plan et répondrait 404 à l'uptime monitor.
    get "up", to: "rails/health#show", as: :design_host_health
    get ":slug/plants/:number", to: "public/plans#plant", as: :design_host_plan_plant,
        constraints: { slug: /[a-z0-9][a-z0-9\-]*/, number: /\d+/ }
    get ":slug", to: "public/plans#show", as: :design_host_plan,
        constraints: { slug: /[a-z0-9][a-z0-9\-]*/ }
  end

  # ===== v2 — l'app React (frontend/) ===============================  # Toutes les adresses /app/* rendent le même HTML, derrière la connexion ;
  # React Router lit le chemin. Jamais sur l'hôte dédié du portail membre (le
  # cookie de session de l'équipe n'y arrive pas) : là, son catch-all répond.
  # Un fichier d'/app/assets absent (ancien build) répond 404, jamais le HTML.
  get "app(/*path)", to: "spa#show", as: :spa, format: false,
                     constraints: ->(req) { !req.path.start_with?("/app/assets/") && !Address.dedicated_portal?(req.host) }

  # v2 : la porte d'un lien de la couche perso (tous hubs) vers un écran v1,
  # qui pose le hub de l'objet dans la session avant de rediriger. Pas de
  # contrainte de route sur :type : un type inconnu passe d'abord par la porte
  # d'authentification, puis répond 404 (PublicRoutesLintTest).
  get "open/:type/:id", to: "open#show", as: :open_item

  # ===== My Semisto — portail membre (ISC-210.1) ====================  # Double accès, une seule définition d'actions (concern). Sujet = Member, cookie
  # dédié (voir MySemisto::BaseController). Placé EN TÊTE pour que le catch-all du
  # host dédié gagne sur les routes internes.
  concern :my_semisto_portal do
    get    "login",       to: "my_semisto/sessions#new",     as: :login
    post   "login",       to: "my_semisto/sessions#create"
    get    "auth/verify", to: "my_semisto/sessions#verify",  as: :verify
    delete "logout",      to: "my_semisto/sessions#destroy", as: :logout
    # Sections FUTURES (It.3+) — routes réelles + vues « bientôt » pour que la nav
    # du shell soit vraie dès maintenant (pas de liens morts).
    get    "directory",   to: "my_semisto/directory#show",   as: :directory
    # It.5b — fiche membre en modal (Turbo Frame). 404 si le membre n'est pas opt-in
    # (ISC-213 : un opt-out n'est JAMAIS joignable, même par URL directe).
    # 2026-10-28 — l'invitation à rejoindre l'annuaire : s'y ajouter d'un clic,
    # ou la remettre à plus tard (un mois).
    post   "directory/join",   to: "my_semisto/directory#join",   as: :directory_join
    post   "directory/snooze", to: "my_semisto/directory#snooze", as: :directory_snooze
    get    "directory/:id", to: "my_semisto/directory#member", as: :directory_member
    get    "academy",     to: "my_semisto/academy#index",    as: :academy
    get    "academy/:id", to: "my_semisto/academy#show",     as: :activity
    get    "profile",     to: "my_semisto/profile#show",     as: :profile
    # It.5 — écran Mon Profil : mise à jour classique (multipart), toggle annuaire
    # (persistance immédiate optimiste) et suppression d'avatar.
    patch  "profile",            to: "my_semisto/profile#update"
    patch  "profile/visibility", to: "my_semisto/profile#visibility", as: :profile_visibility
    delete "profile/avatar",     to: "my_semisto/profile#avatar",     as: :profile_avatar
    # 2026-10-27 — stagiaires du Design Labs : la personne invitée se rend
    # disponible (ou non) pour un stage.
    patch  "profile/internship", to: "my_semisto/profile#internship", as: :profile_internship
    # 2026-11-04 — Food Forest Heroes : apparaître (ou non) dans « Qui a semé ».
    patch  "profile/heroes",     to: "my_semisto/profile#heroes",     as: :profile_heroes
    # Epic #355 — espace « Membre de l'association » (sorti du profil, 2026-07-23) :
    # adhésion (statut, cotisation, devenir effectif) + Assemblées Générales, avec
    # la fiche détaillée d'une AG (PV et documents) — accessible aux effectifs.
    # Refonte, étape 4b — une nouvelle du mois en entier (« Lire la suite »).
    get    "news/:id",      to: "my_semisto/news#show", as: :news_item
    get    "membership",  to: "my_semisto/membership#show", as: :membership
    post   "membership/full-member-request", to: "my_semisto/membership#request_full_membership", as: :membership_full_member_request
    # 2026-11-04 — la carte de membre animée, à l'image du membre.
    get    "card",        to: "my_semisto/member_card#show",   as: :member_card
    patch  "card",        to: "my_semisto/member_card#update"
    # 2026-11-04 — mon herbier : un tampon par activité vécue.
    get    "herbarium",   to: "my_semisto/herbarium#show",     as: :herbarium
    get    "assemblies/:id", to: "my_semisto/assemblies#show", as: :assembly
    # Semos (epic #826, phase 3) — le portefeuille du membre et la charte qu'il
    # accepte en l'activant (D32, P54).
    # 2026-10-23 — les carnets (PDF écrits par des membres), à télécharger.
    get    "notebooks",        to: "my_semisto/notebooks#index",  as: :notebooks
    # La liseuse (lecture en ligne, sans téléchargement) et les octets qu'elle
    # dessine — servis à la liseuse seulement, jamais en page.
    # Phase 2 : les membres proposent leurs carnets et demandent des sujets,
    # pour lesquels les autres votent. Avant `carnets/:id`.
    get    "notebooks/propose",           to: "my_semisto/notebook_proposals#new",     as: :new_notebook_proposal
    post   "notebooks/proposals",         to: "my_semisto/notebook_proposals#create",  as: :notebook_proposals
    delete "notebooks/proposals/:id",     to: "my_semisto/notebook_proposals#destroy", as: :notebook_proposal
    patch  "notebooks/proposals/:id/manuscript", to: "my_semisto/notebook_proposals#manuscript", as: :notebook_proposal_manuscript
    # L'atelier de l'équipe éditoriale (relecteurs, graphiste).
    get    "notebooks/workshop",                   to: "my_semisto/notebook_workshop#index",              as: :notebook_workshop
    get    "notebooks/workshop/:id/manuscript",    to: "my_semisto/notebook_workshop#manuscript",         as: :notebook_workshop_manuscript
    patch  "notebooks/workshop/:id/approve-topic",  to: "my_semisto/notebook_workshop#approve_topic",      as: :notebook_workshop_approve_topic
    patch  "notebooks/workshop/:id/request-changes", to: "my_semisto/notebook_workshop#request_changes",    as: :notebook_workshop_request_changes
    patch  "notebooks/workshop/:id/approve-manuscript", to: "my_semisto/notebook_workshop#approve_manuscript", as: :notebook_workshop_approve_manuscript
    patch  "notebooks/workshop/:id/decline",       to: "my_semisto/notebook_workshop#decline",            as: :notebook_workshop_decline
    patch  "notebooks/workshop/:id/publish",       to: "my_semisto/notebook_workshop#publish",            as: :notebook_workshop_publish
    get    "notebooks/requests",          to: "my_semisto/notebook_requests#index",    as: :notebook_requests
    post   "notebooks/requests",          to: "my_semisto/notebook_requests#create"
    delete "notebooks/requests/:id",      to: "my_semisto/notebook_requests#destroy",  as: :notebook_request
    post   "notebooks/requests/:id/vote", to: "my_semisto/notebook_requests#vote",     as: :notebook_request_vote
    delete "notebooks/requests/:id/vote", to: "my_semisto/notebook_requests#unvote"
    get    "notebooks/:id",       to: "my_semisto/notebooks#show",     as: :notebook
    get    "notebooks/:id/read",  to: "my_semisto/notebooks#document", as: :notebook_document
    get    "notebooks/:id/cover",   to: "my_semisto/notebooks#cover", as: :notebook_cover
    post   "notebooks/:id/thank", to: "my_semisto/notebooks#thank",    as: :notebook_thank
    get    "semos",            to: "my_semisto/semos#show",     as: :semos
    get    "semos/charter",    to: "my_semisto/semos#charter",  as: :semos_charter
    post   "semos/activation", to: "my_semisto/semos#activate", as: :semos_activation
    post   "semos/charter",    to: "my_semisto/semos#accept"
    # Les débouchés (phase 7, D17/D21) : ce que les pôles vendent en Semos, et
    # les bons du membre. Acheter demande une confirmation explicite (P33).
    # 2026-11-03 (Michael) : ils se trouvent désormais dans la marketplace,
    # « Proposé par Semisto » ; l'ancienne adresse y renvoie.
    get    "semos/spend",             to: "my_semisto/semos_outlets#index", as: :semos_outlets
    post   "semos/spend/:id",         to: "my_semisto/semos_outlets#buy",   as: :semos_outlet_buy
    # Les transferts entre membres (D17 b, P33) : immédiats et définitifs.
    get    "semos/send",             to: "my_semisto/semos_transfers#new",    as: :semos_transfer
    post   "semos/send",             to: "my_semisto/semos_transfers#create"
    # Le guide des Semos (D32) : sommaire et recherche, puis un chapitre par page.
    get    "semos/guide",            to: "my_semisto/semos_guide#index", as: :semos_guide
    get    "semos/guide/:chapitre",  to: "my_semisto/semos_guide#show",  as: :semos_guide_chapter
    # 2026-11-03 — les missions des Food Forest Heroes (bénévolat).
    get    "missions",                 to: "my_semisto/missions#index",             as: :missions
    get    "missions/new",             to: "my_semisto/missions#new",               as: :new_mission
    # Étape 5 — les membres proposent des missions, les autres les soutiennent.
    get    "missions/propose",         to: "my_semisto/mission_proposals#new",      as: :new_mission_proposal
    # Étape 6 — mon parcours de Hero : niveau, badges, compteur.
    get    "missions/positioning",     to: "my_semisto/hero_profile#show",          as: :missions_positioning
    patch  "missions/positioning",     to: "my_semisto/hero_profile#update"
    get    "missions/journey",         to: "my_semisto/hero_journey#show",          as: :missions_journey
    # Étape 8 — ensemble : le Hero du mois, « Ma semaine ».
    get    "missions/hero-month",    to: "my_semisto/heroes_together#hero_month",      as: :missions_hero_month
    post   "missions/hero-month",    to: "my_semisto/heroes_together#vote_hero_month"
    patch  "missions/week",            to: "my_semisto/heroes_together#week",            as: :missions_week
    post   "missions/proposals",       to: "my_semisto/mission_proposals#create",   as: :mission_proposals
    # Étape 3 — la quête du Welcome Day, côté admins.
    get    "missions/welcome",                 to: "my_semisto/welcome_quest#index", as: :missions_welcome
    post   "missions/welcome/:member_id/met",  to: "my_semisto/welcome_quest#met",   as: :missions_welcome_met
    post   "missions",                 to: "my_semisto/missions#create"
    get    "missions/:id",             to: "my_semisto/missions#show",              as: :mission
    get    "missions/:id/edit",        to: "my_semisto/missions#edit",              as: :edit_mission
    patch  "missions/:id",             to: "my_semisto/missions#update"
    post   "missions/:id/interest",    to: "my_semisto/missions#interest",          as: :mission_interest
    delete "missions/:id/interest",    to: "my_semisto/missions#withdraw_interest"
    # Étape 2 — l'équipe, l'engagement, le projet, les heures au-delà du temps prévu.
    post   "missions/:id/assignments",                 to: "my_semisto/mission_team#assign",   as: :mission_assignments
    delete "missions/:id/assignments/:assignment_id",  to: "my_semisto/mission_team#unassign", as: :mission_assignment
    get    "missions/:id/engagement",                  to: "my_semisto/mission_team#commitment", as: :mission_engagement
    post   "missions/:id/engagement",                  to: "my_semisto/mission_team#accept"
    post   "missions/:id/project",                     to: "my_semisto/mission_team#link_project", as: :mission_project
    post   "missions/:id/flags/:flag_id/clear",        to: "my_semisto/mission_team#clear_flag",   as: :mission_flag_clear
    patch  "missions/:id/envelope",                    to: "my_semisto/mission_team#envelope",     as: :mission_envelope
    # Étape 4 — la vie d'une mission : nouvelles, pause, relais, accomplie.
    post   "missions/:id/updates",                     to: "my_semisto/mission_life#create_update",  as: :mission_updates
    delete "missions/:id/updates/:update_id",          to: "my_semisto/mission_life#destroy_update", as: :mission_update
    post   "missions/:id/pause",                       to: "my_semisto/mission_life#pause",          as: :mission_pause
    delete "missions/:id/pause",                       to: "my_semisto/mission_life#resume"
    post   "missions/:id/renew",                       to: "my_semisto/mission_life#renew",          as: :mission_renew
    post   "missions/:id/handover",                    to: "my_semisto/mission_life#handover",       as: :mission_handover
    post   "missions/:id/assignments/:assignment_id/remove", to: "my_semisto/mission_life#remove",   as: :mission_assignment_remove
    post   "missions/:id/complete",                    to: "my_semisto/mission_life#complete",       as: :mission_complete
    post   "missions/:id/crest",                       to: "my_semisto/mission_life#crest",          as: :mission_crest
    post   "missions/:id/thanks",                      to: "my_semisto/heroes_together#thank",       as: :mission_thanks
    post   "missions/:id/assignments/:assignment_id/mentor", to: "my_semisto/heroes_together#mentor", as: :mission_assignment_mentor
    post   "missions/:id/vote",                        to: "my_semisto/mission_proposals#vote",      as: :mission_vote
    delete "missions/:id/vote",                        to: "my_semisto/mission_proposals#unvote"
    post   "missions/:id/accept",                      to: "my_semisto/mission_proposals#accept",    as: :mission_accept
    post   "missions/:id/decline",                     to: "my_semisto/mission_proposals#decline",   as: :mission_decline
    # 2026-10-28 — la marketplace des membres : produits, services et locations
    # liés au jardin-forêt, en Semos ou contre un don à Semisto.
    get    "marketplace",                to: "my_semisto/marketplace#index",     as: :marketplace
    get    "marketplace/new",            to: "my_semisto/marketplace#new",       as: :new_marketplace_listing
    get    "marketplace/review",         to: "my_semisto/marketplace#review",    as: :marketplace_review
    get    "marketplace/semisto/:id",         to: "my_semisto/semos_outlets#show",         as: :marketplace_outlet
    post   "marketplace/semisto/:id/buy",     to: "my_semisto/semos_outlets#buy",          as: :marketplace_outlet_buy
    get    "marketplace/orders",              to: "my_semisto/marketplace_orders#index",   as: :marketplace_orders
    get    "marketplace/orders/:id",          to: "my_semisto/marketplace_orders#show",    as: :marketplace_order
    patch  "marketplace/orders/:id/accept",   to: "my_semisto/marketplace_orders#accept",  as: :accept_marketplace_order
    patch  "marketplace/orders/:id/refuse",   to: "my_semisto/marketplace_orders#refuse",  as: :refuse_marketplace_order
    patch  "marketplace/orders/:id/cancel",   to: "my_semisto/marketplace_orders#cancel",  as: :cancel_marketplace_order
    patch  "marketplace/orders/:id/receive",  to: "my_semisto/marketplace_orders#receive", as: :receive_marketplace_order
    post   "marketplace/orders/:id/pay",      to: "my_semisto/marketplace_orders#pay",     as: :pay_marketplace_order
    post   "marketplace/:listing_id/orders",  to: "my_semisto/marketplace_orders#create",  as: :marketplace_listing_orders
    post   "marketplace",                to: "my_semisto/marketplace#create"
    get    "marketplace/:id",            to: "my_semisto/marketplace#show",      as: :marketplace_listing
    get    "marketplace/:id/edit",       to: "my_semisto/marketplace#edit",      as: :edit_marketplace_listing
    patch  "marketplace/:id",            to: "my_semisto/marketplace#update"
    patch  "marketplace/:id/archive",    to: "my_semisto/marketplace#archive",   as: :archive_marketplace_listing
    patch  "marketplace/:id/republish",  to: "my_semisto/marketplace#republish", as: :republish_marketplace_listing
    patch  "marketplace/:id/approve",    to: "my_semisto/marketplace#approve",   as: :approve_marketplace_listing
    patch  "marketplace/:id/withdraw",   to: "my_semisto/marketplace#withdraw",  as: :withdraw_marketplace_listing
    # 2026-10-08 — Semisto Experience : l'espace du formateur (ses sessions,
    # ses inscrits par leur nom, l'email groupé avec copie à formations@).
    # 2026-10-28 (Michael) — l'Espace formateur : ressources partagées, activités
    # animées, dépôt de documents pour les participant·es.
    get    "trainer",                to: "my_semisto/trainer#index",    as: :trainer_space
    get    "trainer/resources/:id",  to: "my_semisto/trainer#resource", as: :trainer_resource
    get    "trainer/:id",            to: "my_semisto/trainer#show",     as: :trainer_activity
    get    "experience",                      to: "my_semisto/experience#index", as: :experience
    get    "experience/:activity_id",         to: "my_semisto/experience#show",  as: :experience_session
    post   "experience/:activity_id/email",   to: "my_semisto/experience#email", as: :experience_session_email
    get    "experience/:activity_id/messages/:relay_id", to: "my_semisto/experience#conversation", as: :experience_conversation
    post   "experience/:activity_id/messages/:relay_id", to: "my_semisto/experience#write",        as: :experience_conversation_write
    get    "experience/:activity_id/attendance", to: "my_semisto/experience#attendance",      as: :experience_attendance
    post   "experience/:activity_id/attendance", to: "my_semisto/experience#save_attendance", as: :experience_attendance_save
    get    "experience/:activity_id/expenses",  to: "my_semisto/experience#expenses",        as: :experience_expenses
    post   "experience/:activity_id/expenses",  to: "my_semisto/experience#create_expense",  as: :experience_expenses_create
    delete "experience/:activity_id/expenses/:expense_id", to: "my_semisto/experience#destroy_expense", as: :experience_expense

    # It.4 — écritures activité : documents de formation (dépôt/suppression
    # formateur) + album photo par session. Droits résolus LIVE (ActivityRights).
    post   "academy/:activity_id/documents",                        to: "my_semisto/documents#create",    as: :activity_documents
    delete "academy/:activity_id/documents/:id",                    to: "my_semisto/documents#destroy",   as: :activity_document
    patch  "academy/:activity_id/sessions/:session_id/photo-album", to: "my_semisto/photo_albums#update", as: :activity_session_photo_album

    # It.4b — écritures membre : avis de séance (inscrit), covoiturage (trajet +
    # relais email anonyme). Droits résolus LIVE (ActivityRights).
    post   "academy/:activity_id/sessions/:session_id/feedback", to: "my_semisto/session_feedbacks#create", as: :activity_session_feedback
    patch  "academy/:activity_id/carpooling",                    to: "my_semisto/carpooling#update",         as: :activity_carpooling
    post   "academy/:activity_id/carpooling/contact",            to: "my_semisto/carpooling#contact",        as: :activity_carpooling_contact

    # P.2 — Pépinière : catalogue par usages, fiche plante (page), panier serveur,
    # commande + « Mes commandes ». Les segments statiques (plants/cart/orders)
    # discriminent sans collision.
    get    "nursery",                to: "my_semisto/nursery#index",           as: :nursery
    get    "nursery/plants/:id",     to: "my_semisto/nursery#plant",           as: :nursery_plant
    get    "nursery/cart",           to: "my_semisto/nursery_cart#show",        as: :nursery_cart
    post   "nursery/cart",           to: "my_semisto/nursery_cart#add"
    patch  "nursery/cart/batches/:stock_batch_id", to: "my_semisto/nursery_cart#set", as: :nursery_cart_batch
    post   "nursery/cart/checkout",  to: "my_semisto/nursery_cart#checkout",    as: :nursery_checkout
    patch  "nursery/cart/items/:id", to: "my_semisto/nursery_cart#update",      as: :nursery_cart_item
    delete "nursery/cart/items/:id", to: "my_semisto/nursery_cart#remove"
    get    "nursery/orders",         to: "my_semisto/nursery_orders#index",     as: :nursery_orders
    get    "nursery/orders/:id",     to: "my_semisto/nursery_orders#show",       as: :nursery_order

    # V1.x T4 (D8) — « Mon jardin » : la page projet du porteur de projet design
    # (accès résolu LIVE via ProjectHolder → Contact → Member) et ses réponses
    # aux questionnaires, qui atterrissent dans l'analyse de site du designer.
    get   "designs",            to: "my_semisto/designs#index",  as: :designs
    get   "designs/:id",        to: "my_semisto/designs#show",   as: :design
    patch "designs/:id/answer", to: "my_semisto/designs#answer",  as: :design_answer
    # Vague devis (réponse 2) — le porteur accepte SA proposition depuis sa page.
    post  "designs/:id/quotes/:quote_id/accept", to: "my_semisto/designs#accept_quote", as: :design_quote_accept

    # Base de données botanique (Planto côté membre) : recherche à facettes, fiches
    # espèce/variété, palettes personnelles partageables, commentaires.
    get    "database",                to: "my_semisto/database#index",   as: :database
    get    "database/columns",        to: "my_semisto/database#columns",  as: :database_columns
    patch  "database/columns",        to: "my_semisto/database#update_columns"
    get    "database/species/:id",    to: "my_semisto/database#species",  as: :database_species
    get    "database/varieties/:id",  to: "my_semisto/database#variety",  as: :database_variety
    get    "database/palettes",       to: "my_semisto/palettes#index",    as: :palettes
    post   "database/palettes",       to: "my_semisto/palettes#create"
    get    "database/palettes/:id",   to: "my_semisto/palettes#show",     as: :palette
    patch  "database/palettes/:id",   to: "my_semisto/palettes#update"
    delete "database/palettes/:id",   to: "my_semisto/palettes#destroy"
    post   "database/palettes/:id/entries",             to: "my_semisto/palettes#add_species",    as: :palette_entries
    delete "database/palettes/:id/entries/:entry_id",   to: "my_semisto/palettes#remove_species", as: :palette_entry
    patch  "database/palettes/:id/entries/:entry_id",   to: "my_semisto/palettes#update_entry"
    post   "database/palettes/:id/cart",                to: "my_semisto/palettes#to_cart",        as: :palette_cart
    post   "database/palettes/:id/shares",              to: "my_semisto/palettes#share",          as: :palette_shares
    delete "database/palettes/:id/shares/:share_id",    to: "my_semisto/palettes#unshare",        as: :palette_share
    post   "database/thumbs",         to: "my_semisto/plant_thumbs#toggle",    as: :plant_thumbs
    post   "database/comments",       to: "my_semisto/plant_comments#create",  as: :plant_comments
    delete "database/comments/:id",   to: "my_semisto/plant_comments#destroy", as: :plant_comment
  end

  # Le portail n'est servi à la RACINE que sur le host dédié. Les contraintes sont
  # des objets `matches?` (interface documentée des request-constraints ; un bare
  # Proc en forme-bloc `constraints(...)` n'est PAS appliqué) et lisent ENV AU
  # MOMENT DE LA REQUÊTE : absente ⇒ ne matche jamais (« monté seulement si la var
  # est présente »), et c'est testable sans redraw des routes.
  # Étape 8 — l'adresse unique (`Adresse`) : le host n'est plus « dédié » dès
  # qu'il est l'adresse canonique.
  my_semisto_host = Class.new do
    def matches?(request) = Address.dedicated_portal?(request.host)
  end.new
  my_semisto_not_internal = Class.new do
    def matches?(request)
      !request.path.match?(%r{\A/(api|rails)(/|\z)})
    end
  end.new

  constraints(my_semisto_host) do
    scope as: :my_semisto_host do
      get "/", to: "my_semisto/dashboard#show", as: :root
      concerns :my_semisto_portal
    end
    # Tout le reste du host dédié → racine du portail (sauf API et internals Rails,
    # qui restent servis) : empêche les shells internes de fuiter sur my.semisto.org.
    constraints(my_semisto_not_internal) do
      get "*path", to: "my_semisto/redirects#catch_all"
    end
  end

  # Préfixe /my — TOUJOURS monté sur l'app principale. Helpers `my_semisto_*`.
  scope "/my", as: :my_semisto do
    get "/", to: "my_semisto/dashboard#show", as: :dashboard
    # Refonte, étape 2 — le pont de la connexion unique : une session Terranova
    # ouvre le portail. Seulement ici, pas sur l'hôte dédié, où le cookie de
    # l'app n'arrive pas.
    get "from-app", to: "my_semisto_bridges#show", as: :bridge
    concerns :my_semisto_portal
  end
  # ==================================================================
  # Scoped to the actions the controllers actually implement. `resource :session`
  # / `resources :passwords` without `only:` also declared show/edit/update/index/
  # destroy — routes with no matching action → ActionNotFound (404) on GET. Trimming
  # the dead routes keeps the surface honest (cf. routes_smoke_test).
  resource :session, only: %i[new create destroy]
  resources :passwords, only: %i[new create edit update], param: :token do
    # #1187 b — le bouton de l'écran « ce lien a expiré ». POST : un GET qui
    # envoie un email se fait déclencher par les scanners de messagerie.
    post :resend, on: :member
  end

  # ISC-1554→1563 — la connexion sans mot de passe. Demande (new/create), saisie
  # du code (la voie PWA), et le lien de l'email : un GET qui MONTRE un bouton,
  # un POST qui connecte — les scanners de messagerie suivent les GET.
  #
  # Le jeton voyage en PARAMÈTRE (`/login_code?token=…`), jamais dans le chemin :
  # `filtered_path` le masque dans `Started GET …`, et le bouton le repose en
  # champ caché (relecture de sécurité, PR #1407).
  resource :login_code, only: %i[new create show] do
    get  :code, action: :code
    post :code, action: :verify
    post :redeem
  end

  # 2026-10-21 — confirmer une adresse SECONDAIRE (voir `MemberEmail`). Même
  # forme que le lien de connexion : jeton en paramètre, GET = bouton, POST = geste.
  resource :member_email_confirmation, only: %i[show create], path: "email-address/confirm"

  # ── #1045 (ISC-918→924) — L'ÉCRAN D'ACCUEIL DE L'ÉQUIPE ──────────────────────
  #
  # Servi SANS authentification (comme `passwords`, voisin du dessus) et
  # uniquement quand l'interrupteur du hub est allumé — éteint, tout ce bloc rend
  # un 404. Trois portes publiques (la liste, la confirmation, le mot de passe),
  # puis un parcours qui suppose la session ouverte.
  #
  # `identify` et `finish` sont des POST : ils écrivent (le jeton de parcours,
  # le drapeau de fête) et un GET qui mute est consommé par le préchargement au
  # survol de Turbo — le défaut déjà payé sur les notifications (#872).
  get  "welcome",             to: "welcome#index",           as: :welcome
  get  "welcome/people/:id",  to: "welcome#confirm",         as: :welcome_confirm
  post "welcome/people/:id",  to: "welcome#identify",        as: :welcome_identify
  get  "welcome/password",    to: "welcome#password",        as: :welcome_password
  post "welcome/password",    to: "welcome#create_password", as: :welcome_create_password
  get  "welcome/projects",    to: "welcome#projects",        as: :welcome_projects
  get  "welcome/tour/:step",  to: "welcome#discover",        as: :welcome_discover

  # #131 — SORTIE d'impersonation, joignable depuis n'importe quelle page (le
  # bandeau permanent poste ici). Hors garde superadmin : l'impersoné peut sortir.
  resource :impersonation, only: [ :destroy ], controller: "impersonations"
  # ISC-1364 (#1321) — bascule bandeau ↔ languette. À la RACINE pour la même
  # raison que la sortie ci-dessus : l'impersoné n'est pas superadmin et doit
  # pouvoir replier depuis n'importe quel écran, y compris l'éditeur Conception.
  patch "impersonation/banner", to: "impersonations#banner", as: :impersonation_banner

  # #109 (Basecamp art. 1086) — JSON suggestions for the @mention autocomplete
  # (people + groups of Current.hub, filtered by ?q=).
  resources :mentions, only: [ :index ]

  # La fiche d'une personne (fiche « profil » de Basecamp, demandée par Michael
  # le 2026-10-06) : cliquer une @mention ou un nom l'ouvre en panneau flottant.
  # Sans JavaScript, le lien reste une vraie page. Bornée au hub courant.
  get "people/:id/card", to: "person_cards#show", as: :person_card

  # #26 — Account & Settings (réglages perso de l'utilisateur connecté).
  # Singular resource scoped to Current.user (un user ne touche QUE son compte).
  #   show          = profil (nom, e-mail, fuseau) + nav par sections
  #   password      = changer le mot de passe connecté (réutilise has_secure_password)
  #   language      = sélecteur de locale (FR/EN)
  #   preferences   = ≥1 réglage d'affichage persistant (format d'heure)
  resource :account, only: [ :show ], controller: "account" do
    get :password,    on: :member
    patch :password,   on: :member, action: :update_password
    get :language,    on: :member
    patch :language,   on: :member, action: :update_language
    get :preferences, on: :member
    patch :preferences, on: :member, action: :update_preferences
    get :notifications, on: :member
    patch :notifications, on: :member, action: :update_notifications
    # « Emailing a daily summary » — un interrupteur, une route : passer par
    # `update_notifications` sourdinerait tout ce que le formulaire n'envoie pas.
    patch :daily_digest, on: :member, action: :update_daily_digest
    patch :weekly_tasks_email, on: :member, action: :update_weekly_tasks_email
    # #823 — « Out of Office » : l'absence datée. Sa propre route, même raison
    # que les deux du dessus — un formulaire ne touche que ce qu'il montre.
    patch :away, on: :member, action: :update_away
    # #894 — la teinte de fond personnelle. Sa propre route, comme les trois
    # interrupteurs ci-dessus et pour la même raison : elle se règle depuis
    # l'accueil, pas depuis un formulaire de préférences — la faire passer par
    # `update_preferences` remettrait à leur défaut tout ce que la goutte
    # n'envoie pas.
    patch :background_tint, on: :member, action: :update_background_tint
    delete :avatar, on: :member, action: :remove_avatar # #76 — retirer son avatar
    # 2026-10-21 — ses adresses secondaires (voir `MemberEmail`).
    post   "emails",                 on: :member, action: :add_email,     as: :emails
    delete "emails/:email_id",       on: :member, action: :remove_email,  as: :email
    post   "emails/:email_id/resend", on: :member, action: :resend_email, as: :resend_email
    patch  "emails/:email_id/primary", on: :member, action: :primary_email, as: :primary_email
    # ISC-371 — jetons API PERSONNELS. L'émission vivait dans /hub_settings, sous
    # `require_admin` : un membre ordinaire ne pouvait pas se servir de l'API du
    # tout. Elle est ici, où tout opère sur Current.user sans `:id` dans le chemin
    # — on ne peut donc émettre ou révoquer que les siens. /hub_settings garde la
    # vue d'administration (voir et révoquer ceux du hub).
    get :api_tokens, on: :member
    post :api_tokens, on: :member, action: :create_api_token
    delete "api_tokens/:id", on: :member, action: :revoke_api_token, as: :revoke_api_token
    patch "/", on: :member, action: :update # profil
  end

  # Self-leave the active hub (#30, Basecamp art. 1184 "Remove me from this
  # account"). DELETE on the singular resource — the hub is Current.hub.
  resource :membership, only: [ :destroy ]

  # Hub switcher (multi-tenant).
  resources :hubs, only: [ :index ] do
    member { post :switch }
  end

  # Projects (buckets) and their tools.
  # ISC-1075 (#1170) — L'ANNUAIRE DES PROJETS. DÉCLARÉ AVANT `resources :projects`,
  # et c'est la seule chose à retenir : posé après, `/projects/directory` serait lu
  # comme le projet d'identifiant « directory » et répondrait 404 à tout le monde.
  # Nommé dans le sens de lecture de l'URL (`projects_directory_path`).
  get "projects/directory", to: "projects#directory", as: :projects_directory

  resources :projects, only: [ :index, :new, :create, :show, :edit, :update ] do
    collection { post :from_template }
    member do
      get :trash
      get :archived # 1133 — vue des archivés
      patch :star # 1159 — favori (épingle perso, réutilise ProjectMembership.starred)
      # #824 — ranger/déranger un projet d'un dossier d'un GESTE, depuis
      # l'accueil. Porte séparée d'`update` : celle-ci redirige vers le projet
      # (on quitterait l'accueil à chaque glissement) et accepte bien d'autres
      # champs. Ici, un seul : `folder_id`.
      patch :filing
      patch :move_to_trash # #807 — mettre le projet à la corbeille (admins du hub)
      post :save_as_template # #809 — COPIER le projet en modèle (l'original ne bouge pas)
      delete :icon, action: :remove_icon # ISC-596 — retirer l'image du projet (retour à la pastille pôle)
    end
    collection { get :archives } # « Projets archivés » du hub (les archivés gardent une porte)
    resources :tools, only: [ :create, :edit, :update, :destroy ] do # #808 — `edit` : les réglages d'une instance
      collection { patch :reorder } # #50 — drag-and-drop layout (column + position)
    end
    # Le chat du projet (2026-10-05) : activer/désactiver, ajouter un salon.
    # Les salons s'ouvrent dans la Messagerie, pas ici.
    resource :chat, only: [ :update ], controller: "projects/chats" do
      post :salons, action: :rooms, path: "channels"
    end
    resources :timesheets, only: [ :create ]
    resources :needle_updates, only: [ :create ]
    resources :project_memberships, only: [ :create, :destroy ]
    resource :nova_sharing, only: [ :create, :destroy ] # ISC-33 governed opt-in

    # ISC-908 (#1038) — le FIL D'ACTIVITÉ du projet, sous la grille d'outils.
    #   show = la première tranche, servie dans le cadre paresseux de la page ;
    #   page = la suivante, désignée par le curseur `(created_at, id)`.
    # Deux URL parce que le fil est paresseux et paginé, pas parce qu'il est un
    # second fil : le moteur et le rendu sont ceux de « Toute l'activité ».
    resource :activity, only: [ :show ], controller: "projects/activity" do
      get :feed
      get :page
    end

    # #52 — écran « Personnes » du projet : liste + invitation + rôles + groupes.
    #   show   = l'écran (project_people_path)
    #   create = inviter une personne (existante du hub ou créée/invitée)
    #   role   = promouvoir/rétrograder au niveau HUB (réutilise la sémantique de
    #            Adminland::PeopleController#role), :id = id d'une Membership
    # La grille de groupes (ISC-46) est rendue ici ; sa création passe par
    # Projects::GroupsController pour rester sur l'écran projet.
    resource :people, only: [ :show, :create ], controller: "projects/people"
    patch "people/roles/:id", to: "projects/people#role", as: :person_role
    # #52 — chaque personne coupe/active ses notifications POUR CE projet (parité
    # Basecamp « Get notifications about this project ») sans quitter le projet.
    patch "people/notifications", to: "projects/people#notifications", as: :person_notifications
    resources :groups, only: [ :create ], controller: "projects/groups"
    # #1021 (ISC-860) — LIER un groupe du hub au projet, et le DÉLIER. `:id` est
    # l'id du GROUPE : c'est lui qu'on délie, l'id de la jointure ne sort jamais
    # du modèle. Route distincte de `projects/groups` ci-dessus, qui CRÉE un
    # groupe du hub depuis cet écran — deux gestes, deux portes.
    resources :project_groups, only: [ :create, :destroy ], controller: "projects/project_groups"

    # Epic #1014 (ISC-843/844) — l'outil « Conception » du projet design. Sa PAGE
    # est celle de sa racine (`/concepts/:id`) ; `conception` en est la porte
    # stable, qui pose la racine à la demande. Les trois gestes de la fiche
    # (phase, porteurs, champs du design) sont désormais des contrôleurs Projecto,
    # gardés par l'appartenance au projet et non plus par le grant `conceptio`.
    resource :conception, only: [ :show ], controller: "projects/conceptions" do
      # Epic #1014 (ISC-848, Phase 4) — L'ÉDITEUR PLEIN ÉCRAN, SOUS SON PROJET.
      # Il vivait sous `/conceptio/designs/:design_id/conception`, donc dans le
      # shell de la lentille, derrière le grant. Il appartient au PROJET comme
      # l'amont (Phase 2) et l'aval (Phase 3) : même garde
      # (`Projects::DesignBaseController`), et une sortie qui revient à la page
      # de l'outil (`/concepts/:id`) plutôt qu'à la lentille.
      #
      # Nesté sous `conception` et non à côté : la porte stable au-dessus pose la
      # racine à la demande, l'éditeur fait de même — les deux sont deux entrées
      # du MÊME outil, et le chemin le dit.
      resource :editor, only: [ :show ], controller: "projects/conception_editors"
    end
    resources :phase_transitions, only: [ :create ], module: :projects
    # #1174 — la liste des porteurs possibles, pour le typeahead. Même porte que
    # la page (DesignBaseController) : hors projet, c'est 404, pas une liste du CRM.
    resources :holders, only: [ :create, :destroy ], module: :projects do
      get :candidates, on: :collection
      # #1179 (ISC-1124/1125) — la fiche du porteur, lisible et MODIFIABLE depuis
      # la conception, sans la lentille Contacts. Ressource SINGULIÈRE : un porteur
      # n'a qu'un contact, et l'id qui garde l'accès est celui du PORTEUR, résolu
      # depuis `@design` — jamais un `contact_id` porté par la requête.
      resource :contact, only: %i[show edit update], controller: "holder_contacts"
    end
    resource :design, only: [ :update ], controller: "projects/designs"
    # Epic #1014 (ISC-846, Phase 2) — « l'amont » : la page d'analyse du design et
    # ses cinq registres d'écriture. Ils vivaient sous `conceptio/designs/:id/…`,
    # donc dans le shell de la lentille ; ils appartiennent au PROJET, comme tout
    # ce qui concerne un projet chez Basecamp. La page rend dans le shell Projecto,
    # sous le fil « Projet › Conception › Analyse » (#1050, ISC-925).
    #   analysis          → la page (5 onglets)
    #   site_analysis     → l'analyse de site (autosave, écriture partielle)
    #   interview         → l'entrevue du porteur (autosave)
    #   methodology_items → la trame Semisto cochable
    #   observation_notes → les notes de terrain
    #   soil_samples      → les échantillons de sol
    resource :analysis, only: [ :show ], controller: "projects/analysis"
    resource :site_analysis, only: [ :update ], controller: "projects/site_analyses"
    resource :interview, only: [ :update ], controller: "projects/interviews"
    resources :methodology_items, only: [ :create, :update ], module: :projects
    resources :observation_notes, only: [ :create, :destroy ], module: :projects
    resources :soil_samples, only: [ :create, :update, :destroy ], module: :projects
    # Epic #1014 (ISC-847, Phase 3) — « l'aval » : ce qu'on produit une fois le
    # terrain lu et le plan dessiné. Devis, photos de chantier, suivi de vie,
    # plan PDF et exports tableur vivaient sous `conceptio/designs/:id/…` ; ils
    # appartiennent au PROJET, comme l'amont depuis la phase 2. Même garde
    # (`Projects::DesignBaseController` — l'appartenance au projet et rien
    # d'autre), même shell Projecto, même fil « Projet › Conception › … ».
    #   quotes (+ lines, new_version) → le module devis
    #   worksite_photos               → l'album Immich projeté (+ miniature, vidéo)
    #   follow_up (+ follow_up_entries) → le suivi de vie après plantation
    #   plan.pdf                      → le plan imprimable, à l'échelle
    #   palette_export / planting_export → les exports tableur
    resources :quotes, only: [ :index, :show, :new, :create, :update, :destroy ], module: :projects do
      member { post :new_version }
      resources :lines, only: [ :create, :update, :destroy ], controller: "quote_lines"
    end
    resource :worksite_photos, only: [ :show, :update ], controller: "projects/worksite_photos" do
      get "thumbnail/:asset_id", action: :thumbnail, as: :thumbnail
      # ISC-928 (#1050) — le relais d'octets d'une vidéo, par tranches bornées :
      # un `<video src>` ne peut pas porter la clé d'API d'Immich.
      get "video/:asset_id", action: :video, as: :video
    end
    # ISC-931 (#1051, phase 2) — le rattachement d'une photo de chantier à ce
    # qu'elle montre (un plant du plan, un élément de calque). Ressource à part
    # de `worksite_photos` : `update` de l'album porte déjà quatre gestes
    # (rattacher un album, le détacher, poser une position, décaler le calque),
    # et un cinquième branchement dans le même `if` aurait rendu l'action
    # illisible. Les URL restent en anglais, les libellés en français.
    resources :worksite_photo_links, only: [ :create, :destroy ], module: :projects
    resource :follow_up, only: [ :show, :update ], controller: "projects/follow_ups"
    resources :follow_up_entries, only: [ :create, :update, :destroy ], module: :projects
    # V1.x T10 (ISC-535) — le plan en PDF, à l'échelle, avec cartouche. Contrôleur
    # à lui seul : l'éditeur (phase 4) est encore dans la lentille, et le document
    # imprimé n'a jamais eu besoin de lui pour se composer.
    get "plan.pdf", to: "projects/plan_pdfs#show", as: :plan_pdf
    # T4b (ISC-492) — les exports tableur : palette (colonnes de la vue courante)
    # et liste de plantation par patch, en `.xlsx` et `.csv`.
    get "palette_export", to: "projects/palette_exports#palette", as: :palette_export
    get "planting_export", to: "projects/palette_exports#planting", as: :planting_export
    # #1061 (ISC-957/958) — les deux états que la phase ne sait pas dire.
    #   design_hold    : mettre en veille (create) / réveiller (destroy)
    #   design_outcome : classer sans suite (create) / reprendre (destroy)
    # Deux ressources singulières : un projet a AU PLUS une veille et AU PLUS une
    # issue — un `resources` pluriel promettrait des ids qui n'existent pas.
    resource :design_hold, only: [ :create, :destroy ], controller: "projects/design_holds"
    resource :design_outcome, only: [ :create, :destroy ], controller: "projects/design_outcomes"

    # ISC-837/838 (epic #1013, phase 1) — les champs de FORMATION d'un projet
    # `kind: academy`. Ils s'écrivaient depuis la lentille Academio, derrière un
    # grant ; ils appartiennent au projet, comme tout ce qui concerne un projet
    # chez Basecamp. Porte Projecto, gardée par `accessible_projects` —
    # l'appartenance au projet et rien d'autre.
    #   edit → « Réglages de la formation » (le ••• de l'outil)
    #   update / apply_template → les écritures.
    resource :training, only: %i[edit update], controller: "trainings" do
      post :apply_template
      # 2026-11-04 — « Supprimer la session » : la session (le projet academy)
      # part à la corbeille du hub. Admins du hub, et seulement sans inscrit·e.
      patch :trash
      # 2026-11-04 — le CALCUL DU PRIX de la session : enregistrer, appliquer le
      # prix au tarif de base, repartir du modèle du type (destroy).
      resource :price_estimate, only: %i[update destroy], controller: "trainings/price_estimates" do
        post :apply
      end
    end
  end
  resources :mutes, only: [ :create, :destroy ] # ISC-44 Shhh (mute a person)
  resources :recordings, only: [] do
    # #1062 (ISC-960) — « Mis en avant » : DEUX gestes sur la spine, hérités par
    # les 50 recordables, plutôt qu'une paire d'actions par outil.
    member do
      patch :trash; patch :archive; patch :restore; patch :move; patch :copy
      patch :spotlight; patch :unspotlight
    end
  end
  resources :folders, only: [ :create, :show, :update, :destroy ] do
    # #824 — le glisser-déposer range la rangée de dossiers de l'accueil.
    # Même forme que `tools#reorder` : PATCH de collection, corps JSON.
    collection { patch :reorder }
  end
  get "projects/:id/reporting", to: "reporting#show", as: :project_reporting
  get "my/timesheets", to: "my_timesheets#index", as: :my_timesheets
  # 2026-10-24 — édition en ligne d'UN champ depuis la liste de « Mes heures ».
  patch "my/timesheets/:id/field", to: "my_timesheets#field", as: :field_my_timesheet
  # #770 — l'édition d'une ligne d'heures. `:id` est l'id du RECORDING, pas du
  # Timesheet : c'est la spine qui porte la visibilité et l'isolation de hub, et
  # `visible_recording!("Timesheet", id)` les applique d'un coup. Même convention
  # que `schedules#show`. La SUPPRESSION n'est pas ici : elle réutilise la
  # corbeille des recordings (`PATCH /recordings/:id/trash`), comme tout le reste
  # de la spine — un `destroy` parallèle serait un second chemin à tenir.
  resources :timesheets, only: [ :edit, :update ]
  # Le Playbook de Semisto (2026-10-24) — chapitres et pages, recordables de la
  # spine rangés dans le QG. Les gestes de la spine (corbeille, restauration)
  # passent par `recordings#…`, gardés par les droits du Playbook.
  # 2026-12 — le Playbook est en React (v2, `/app/playbook`, API
  # `/api/v1/my/playbook`) : ses écrans v1 sont retirés, leurs adresses y
  # mènent, `edit` d'un chapitre et d'une page compris tant que le texte tient
  # dans l'éditeur de l'app. Restent en v1 ces formulaires pour un texte que
  # l'éditeur ne garde pas (vidéo, cadre intégré), et les gestes qu'ils postent.
  get "playbook", to: redirect("/app/playbook"), as: :playbook
  # 2026-10-28 (Michael) — « Outils d'équipe » : la page qui range les outils
  # de toute l'équipe ; la barre latérale pointe vers elle. Les SONDAGES
  # (2026-10-22, ouverts à toute l'équipe le 2026-10-27 : dates façon Doodle ou
  # réponses libres, répondus par lien ouvert `/poll/:token`) en sont la
  # première sous-page. Les anciens liens `/polls…` y mènent toujours.
  scope path: "team-tools" do
    # 2026-12 — la page « Outils d'équipe » est en React (`/app/tools`, API
    # `/api/v1/my/tools`) : l'écran v1 est retiré, son adresse y mène.
    get "", to: redirect("/app/tools"), as: :team_tools
    # 2026-12 — les Sondages sont en React (v2, `/app/tools/polls`, API
    # `/api/v1/my/polls`) : l'écran v1 est retiré, ses adresses y mènent.
    get "polls", to: redirect("/app/tools/polls"), as: :polls
    get "polls/new", to: redirect { |_p, req| Poll::KINDS.include?(req.params[:kind]) ? "/app/tools/polls/new?kind=#{req.params[:kind]}" : "/app/tools/polls/new" }, as: nil
    get "polls/:id/edit", to: redirect("/app/tools/polls/%{id}/edit"), as: nil, constraints: { id: /\d+/ }
    get "polls/:id", to: redirect("/app/tools/polls/%{id}"), as: nil, constraints: { id: /\d+/ }
  end
  get "polls(/*rest)", to: redirect { |p, _| [ "/team-tools/polls", p[:rest] ].compact.join("/") }, format: false
  get "playbook/trash", to: redirect("/app/playbook/trash"), as: :playbook_trash
  get "playbook/chapters/new", to: redirect("/app/playbook/chapters/new"), as: :new_playbook_chapter
  get "playbook/chapters/:id", to: redirect("/app/playbook/chapters/%{id}"), as: :playbook_chapter, constraints: { id: /\d+/ }
  get "playbook/chapters/:playbook_chapter_id/pages/new", to: redirect("/app/playbook/chapters/%{playbook_chapter_id}/pages/new"),
                                                           as: :new_playbook_chapter_playbook_page, constraints: { playbook_chapter_id: /\d+/ }
  get "playbook/pages/:id", to: redirect("/app/playbook/pages/%{id}"), as: :playbook_page, constraints: { id: /\d+/ }
  get "playbook/pages/:id/history", to: redirect("/app/playbook/pages/%{id}/history"), as: :history_playbook_page, constraints: { id: /\d+/ }
  resources :playbook_chapters, path: "playbook/chapters", only: %i[create edit update] do
    member { patch :move, action: :move, path: "move" }
    resources :playbook_pages, path: "pages", only: %i[create]
    resources :coauthors, only: %i[create destroy], controller: "playbook_coauthors"
  end
  resources :playbook_pages, path: "playbook/pages", only: %i[edit update] do
    member do
      patch :move, action: :move, path: "move"
      post :read, action: :read, path: "read"
    end
    resources :comments, only: [ :create ]
  end
  get "my/bookmarks", to: "my_bookmarks#index", as: :my_bookmarks
  # « Mes notes » = UN pad par (user, hub), pas une collection — le panneau de la
  # barre est l'éditeur lui-même, auto-sauvegardé (parité Basecamp, 2026-08-17).
  get "my/notes", to: "notes#show", as: :my_notes
  patch "my/notes", to: "notes#update"
  # 2026-11-04 (Mohammad) : plusieurs notes, en onglets : créer, renommer,
  # enregistrer le contenu, supprimer, réordonner par glisser.
  post "my/notes/tabs", to: "notes#create", as: :my_note_tabs
  patch "my/notes/tabs/:id", to: "notes#update", as: :my_note_tab
  delete "my/notes/tabs/:id", to: "notes#destroy"
  patch "my/notes/tabs/:id/move", to: "notes#move", as: :move_my_note_tab
  # #788 — `edit`/`update` : « Continue writing… » de Basecamp. Un brouillon qu'on
  # ne peut pas rouvrir n'est pas un brouillon, c'est un presse-papier.
  resources :drafts, only: [ :index, :edit, :update, :create, :destroy ] do
    member do
      post :publish
      patch :unschedule # ISC-159 — retirer la date, le brouillon reste un brouillon
      post :share # #789 — engendrer le lien de relecture (à la demande)
    end
  end
  # #789 — la lecture d'un brouillon partagé. Clé sur le JETON, pas sur l'id : un
  # `/drafts/:id` en lecture aurait deux gardes possibles (« son auteur » et « le
  # jeton »), et c'est le genre d'écran où l'on finit par oublier laquelle tient.
  # Ici l'URL n'existe que parce qu'un jeton existe. Route authentifiée : le jeton
  # dit quel brouillon, la garde du contrôleur dit qui a le droit de le lire.
  get "drafts/shared/:token", to: "drafts#show", as: :shared_draft

  # Tool screens keyed on recording ids.
  resources :message_boards, only: [ :show ] do
    resources :messages, only: [ :new, :create ]
    # « Modifier les catégories… » (parité Basecamp, relevé 2026-08-01).
    resources :categories, only: [ :index, :create, :update, :destroy ],
              controller: "message_categories"
  end
  # `edit`/`update` (2026-08-01) : leur barre de message porte « Edit » et nous
  # n'avions AUCUNE route d'édition — un message publié avec une faute restait
  # faux pour toujours.
  resources :messages, only: [ :show, :edit, :update ] do
    resources :comments, only: [ :create ]
    # ISC-14 — ••• → Épingler / Désépingler (≤10 par board, cap au modèle).
    member { patch :pin }
  end
  resources :todosets, only: [ :show ] do
    # ISC-889 — « Déplacer… » du ••• DE LA PAGE : l'outil entier change de
    # projet, là où le « Déplacer » du menu d'une liste n'emmène que la liste.
    member { patch :move }
    # « Utiliser un modèle de liste… » (leur `template_library/copies/new`).
    resource :template_copy, only: %i[new create], controller: "todolist_template_copies"
    resources :todolists, only: [ :create ] do
      # #738 — `reorder` : le drag & drop des LISTES du todoset. Même forme que
      # celui des tâches (ISC-613) : le client PATCHe l'ordre COMPLET, relu du
      # DOM vivant, et le serveur ne repositionne QUE des listes de ce todoset.
      collection { patch :reorder }
    end
    # ISC-598 — les tâches LIBRES naissent sous le todoset lui-même : le
    # contrôleur résout leur conteneur (la todolist système, cachée).
    resources :todos, only: [ :create ] do
      # #791 — les gestes groupés de l'outil To-dos. Sur le TODOSET et non sur
      # une liste : une sélection traverse les listes de la page.
      collection { post :bulk }
    end
  end
  # T-k — la page de LISTE (leur a.todolist__permalink → /todolists/<id>) ;
  # une liste se COMMENTE par la spine, comme n'importe quel recording.
  resources :todolists, only: [ :update, :show ] do
    # ISC-613 — `reorder` : le drag & drop des tâches. `:todolist_id` accepte
    # tout CONTENEUR de tâches (liste OU groupe, #649), comme la création.
    resources :todos, only: [ :create ] do
      collection { patch :reorder }
    end
    resources :comments, only: [ :create ]
    # #649 — « Ajouter un groupe » : un GROUPE naît dans sa liste. Sa fin de vie
    # passe par la spine (`recordings#archive`) — aucun `destroy` propre.
    resources :todo_groups, only: [ :create ] do
      # #738 — `reorder` : les groupes se réordonnent DANS leur liste. Le
      # `:todolist_id` de la route EST le refus du cross-conteneur — un groupe
      # d'une autre liste n'y est simplement pas trouvé.
      collection { patch :reorder }
    end
    # `rename` et non `update` : `update` est déjà pris par le déplacement du
    # point sur la colline (ISC-136), qui ne porte qu'une position.
    member { post :track_on_hill; delete :untrack_on_hill; patch :rename }
  end

  # Hill Chart (ISC-135→145) — lives inside the To-dos tool, keyed on the
  # Todoset recording. Updates are manual; each one creates a timestamped snapshot.
  get  "todosets/:todoset_id/hill_chart/composer", to: "hill_charts#composer", as: :hill_chart_composer
  post "todosets/:todoset_id/hill_chart/updates",  to: "hill_charts#create",   as: :hill_chart_updates
  get  "todosets/:todoset_id/hill_chart/history",  to: "hill_charts#history",  as: :hill_chart_history
  # ISC-889 — « Paramètres du hill chart » : quelles listes sont suivies, en un
  # seul endroit. La porte que le ••• de la page ouvre.
  get  "todosets/:todoset_id/hill_chart/settings", to: "hill_charts#settings", as: :hill_chart_settings
  resources :hill_chart_snapshots, only: [ :show ] do
    resources :comments, only: [ :create ] # "Discuss" (ISC-142/145)
  end
  # #649 — un groupe se RENOMME (son titre est tout ce qu'il porte). Le reste de
  # son cycle de vie est celui de la spine.
  # #739 — un commentaire s'ÉDITE (le ··· de sa ligne, geste en place). Aucune
  # route d'édition n'existait : un commentaire publié avec une faute restait faux
  # pour toujours. Sa naissance reste imbriquée sous son porteur ; sa correction,
  # elle, ne dépend d'aucun parent — le commentaire se suffit par son id.
  resources :comments, only: [ :update ]
  resources :todo_groups, only: [ :update ]
  resources :todos, only: [ :show, :update ] do
    # 2026-08-28 — glisser-pour-imbriquer : `nest` range la tâche SOUS une autre
    # (elle en devient une sous-tâche), `unnest` la ressort dans une liste. Deux
    # gestes nommés plutôt qu'un `reorder` élargi : la règle du modèle n'est pas
    # la même, et un geste qui change la NATURE d'une tâche mérite son verbe.
    member do
      patch :nest
      patch :unnest
    end
    # ISC-126 — `reorder` : l'ordre des sous-tâches survit au rechargement.
    # `destroy` (2026-08-28) : une sous-tâche se retire de la liste où elle vit,
    # sans passer par sa page propre — elle part à la corbeille, récupérable.
    resources :subtasks, only: [ :create, :destroy ] do
      collection { patch :reorder }
    end
    resources :comments, only: [ :create ]
  end

  resources :card_tables, only: [ :show ] do
    # ISC-131 — `new` = la modale d'ajout de colonne.
    # ISC-362 — `reorder` : l'ordre des colonnes de travail survit au rechargement.
    resources :card_columns, only: [ :new, :create ] do
      collection { patch :reorder }
    end
  end
  resources :card_columns, only: [ :show, :update, :destroy ] do
    resources :cards, only: [ :new, :create ]
    resources :comments, only: [ :create ]
    member do
      post :archive
      post :collapse
    end
  end
  resources :cards, only: [ :show, :edit, :update ] do
    # ISC-126 — `reorder` : l'ordre des sous-tâches survit au rechargement.
    # `destroy` (2026-08-28) : une sous-tâche se retire de la liste où elle vit,
    # sans passer par sa page propre — elle part à la corbeille, récupérable.
    resources :subtasks, only: [ :create, :destroy ] do
      collection { patch :reorder }
    end
    resources :comments, only: [ :create ]
  end

  resources :vaults, only: [ :show ] do
    resources :documents, only: [ :new, :create ]
    resources :uploads, only: [ :create ]
    resources :folders, only: [ :create ], controller: "vault_folders" do
      member { patch :toggle } # #569 — ouvrir / replier un dossier, état par lecteur
    end
    resources :cloud_links, only: [ :new, :create ] # ISC-157 — link to files from an external service
    member { get :download } # ISC-158 — "Download this folder" (zip async)
    member { get :preview, action: :preview, path: "preview" } # V4 — le contenu d'un dossier, DANS la liste (frame paresseuse)
    member { patch :reorder } # V2 — « Sort manually » : l'ordre rangé à la main
  end
  # #569 — « garder les dossiers ouverts » est une préférence PERSONNELLE, pas
  # un réglage du coffre : elle vit donc hors de `vaults`. Chemin préfixé pour ne
  # pas entrer en collision avec les `folders` de projet (l. 208).
  patch "vault_folders/keep_open", to: "vault_folders#keep_open", as: :vault_folders_keep_open
  # ISC-365 — les trois recordables de Docs & Files acceptent des commentaires,
  # comme tout recording : la spine ne connaît pas d'exception par outil.
  resources :documents, only: [ :show, :edit, :update ] do
    resources :comments, only: [ :create ]
  end
  resources :cloud_links, only: %i[show edit update] do # ISC-152 — page propre ; #817 — éditables
    resources :comments, only: [ :create ]
  end
  resources :uploads, only: [ :show, :update ] do # #816 — renommer + notes éditables
    member { post :replace }              # ISC-151 — "Replace with a new version"
    # #1259 (ISC-1293→1300) — « Transcrire ce fichier audio ». Ressource
    # SINGULIÈRE bien qu'un fichier puisse en porter plusieurs (D4) : ce qui se
    # pilote, c'est LA transcription courante — `create` en lance une nouvelle,
    # `retry` relance la dernière (l'action ne peut pas s'appeler `retry`, c'est
    # un mot-clé Ruby), `actions` rend la frame des affordances, chargée PAR
    # UTILISATEUR parce qu'elle porte des jetons CSRF que la diffusion Turbo ne
    # saurait pas produire.
    resource :transcript, only: [ :create ], controller: "uploads/transcripts" do
      get :actions
      post :retry, action: :follow_up
    end
    resources :comments, only: [ :create ]
  end
  resources :vault_items, only: [] do     # ISC-154 — bulk actions on a multi-selection
    collection { post :bulk }
  end

  resources :schedules, only: [ :show ] do
    member { get :ical }
    resources :schedule_entries, only: [ :new, :create ]
  end
  resources :schedule_entries, only: [ :show, :edit, :update, :destroy ] do
    # ISC-170 — « Ajouter à mon agenda… », relevé sur la fiche d'événement de
    # Basecamp. Un TÉLÉCHARGEMENT, pas un abonnement : on emporte une rencontre
    # dans son téléphone sans s'abonner à tout le calendrier du projet.
    member { get :ical }
    # Phase 12 T1 (ISC-818/D9) — statut de réunion 100 % manuel : un organisateur
    # démarre, un organisateur termine (fin confirmée en modale côté écran).
    member { post :meeting_start; post :meeting_end }
    # T10 (retour de vérification prod, 2026-09-01) — « Cette réunion a eu
    # lieu » : le RATTRAPAGE d'un événement passé que personne n'a démarré.
    member { post :meeting_held }
    # ISC-1255 (#1255) — ACTIVER / DÉSACTIVER le mode réunion. `PATCH` avec la
    # valeur VOULUE (`enabled=true|false`), jamais une bascule aveugle : un
    # double clic ou un rejeu ne doit pas retourner l'état par accident. Les
    # gardes (organisateur, réunion en cours) vivent au MODÈLE
    # (`ScheduleEntry#set_meeting_mode!`), le contrôleur les traduit.
    member { patch :meeting_mode }
    # T10 (ISC-830) — LE MUR : la réunion rendue pour être lue de loin. Ressource
    # singulière en LECTURE PURE, layout à part (aucun chrome d'app).
    resource :projection, only: [ :show ], controller: "schedule_entries/projections"
    # 2026-11-27 (Michael) — L'INSCRIPTION PUBLIQUE : le formulaire (ouvrir,
    # configurer, fermer), les inscriptions (retirer, exporter, pointer le jour J)
    # et le message de remerciement aux présent·es.
    resource :registration_form, only: [ :create, :edit, :update ], controller: "schedule_entries/registration_forms"
    resources :registrations, only: [ :index, :destroy ], controller: "schedule_entries/registrations" do
      member { patch :check_in }
      collection { post :thank }
    end
    # T10 (ISC-833) — PLANIFIER LA PROCHAINE : `new` seulement — cette route
    # MONTE le composer prégarni (date VIDE, décision Michael) ; la création
    # reste `schedule_entries#create`, une seule porte pour une seule chose.
    resource :next_edition, only: [ :new ], controller: "schedule_entries/next_editions"
    # #1140 — POINTER LES HEURES DE TOUS LES PARTICIPANTS, en un geste, depuis
    # la page de la réunion. Ressource SINGULIÈRE : il n'y a qu'un lot par
    # geste, et rien à relire ni à défaire ici — chacun garde la main sur SA
    # ligne dans « Mes heures ». `new` monte la modale, `create` compose le lot.
    # Les gardes (organisateur, réunion terminée, suivi du temps) vivent AU
    # MODÈLE (`ScheduleEntry#compose_group_timesheets!`).
    resource :group_timesheet, only: [ :new, :create ], controller: "schedule_entries/group_timesheets"
    # T9 (ISC-821/D13) — LE LIEN DE VISIO : ressource SINGULIÈRE (une réunion
    # n'a qu'une porte), `create` seulement. Le lien atterrit dans le champ
    # Lieu — il n'y a donc rien à lire ni à supprimer ici : on modifie le lieu.
    # Garde organisateurs AU MODÈLE (`create_meeting_link!`).
    resource :meeting_link, only: [ :create ], controller: "schedule_entries/meeting_links"
    # 2026-10-28 (Michael) — « N en ligne » à côté de « Rejoindre » : le nombre
    # de personnes dans la visio Google Meet, relu toutes les 30 s par un
    # turbo-frame. Action `count`, pas `show` : un rafraîchissement n'est pas
    # une visite (`note_visit`).
    resource :meet_presence, only: [], controller: "schedule_entries/meet_presences" do
      get :count
    end
    # G1 Phase 14 (ISC-1085, #1172) — « Renvoyer vers Google Agenda » : rejouer
    # la poussée après un refus de Google, ou après avoir allumé la bascule sur
    # un événement déjà là. Ressource SINGULIÈRE et `create` seulement : il n'y
    # a rien à lire ici (l'état se lit sur la fiche) ni à défaire (supprimer
    # l'événement Terranova retire son jumeau tout seul).
    resource :google_sync, only: [ :create ], controller: "schedule_entries/google_syncs"
    # ISC-1039 (#1161) — ANNULER sans supprimer. Ressource SINGULIÈRE : un
    # événement a un état d'annulation, pas une collection d'annulations.
    # `create` annule, `destroy` rétablit. Droits = ceux de Modifier /
    # Supprimer (pas de garde organisateur) ; les refus vivent au modèle.
    resource :cancellation, only: [ :create, :destroy ], controller: "schedule_entries/cancellations"
    # ISC-449 — un événement est un Recording : il hérite du fil de commentaires
    # comme les messages, les tâches, les cartes et les documents. Il en était le
    # dernier privé — même motif que les trois recordables de Docs & Files (#435).
    resources :comments, only: [ :create ]
    # G9 — page riche liée à l'événement : un Document recordable, enfant de la
    # Recording de l'événement. Singulier (une page par événement). new/create
    # ici ; show/edit/update réutilisent le contrôleur Document top-level (agnostique
    # du parent), donc pas de route dédiée pour eux.
    resource :page, only: [ :new, :create ], controller: "schedule_entries/pages"
    # ISC-811 (T2 Réunions) — l'ordre du jour : points et pauses, aux mains des
    # ORGANISATEURS (garde au modèle, D2). `reorder` : même forme que le drag
    # des tâches (PATCH de collection, ordre complet relu du DOM).
    resources :agenda_items, only: [ :show, :create, :edit, :update, :destroy ], controller: "schedule_entries/agenda_items" do
      collection { patch :reorder }
      # ISC-1062 (#1168) — « traité » / « à traiter », état EXPLICITE et jamais
      # un toggle aveugle (patron `done_inline` du relevé d'actions) : POST pose,
      # DELETE retire. La garde et l'effet sur le curseur vivent au MODÈLE.
      member do
        post   :cover
        delete :cover, action: :uncover
      end
      # ISC-1065→1067 (#1169) — LA NOTE DU POINT, ressource SINGULIÈRE : il n'y
      # a pas d'id à connaître, il y en a exactement une par point, créée
      # implicitement à la première écriture (patron `meeting_note`). `show`
      # rend la MODALE dans la frame par utilisateur ; `update` est l'autosave.
      # Il n'y a plus de plume (2026-09-21, ISC-1437) : le texte vit dans un
      # document Yjs (`CollabDocChannel`), `update` n'écrit que sa copie HTML.
      resource :note, only: [ :show, :update ], controller: "schedule_entries/agenda_notes"
    end
# ISC-1574→1588 — les PROPOSITIONS de points, à part de l'ordre du jour.
# Déposer (participants et organisateurs), retirer (l'auteur) ; les gestes
# d'organisateur : `accept` (→ point en fin d'ODJ), `postpone` (→ prochaine
# édition du même type). `postponement` et `deletion` sont les MODALES, par
# utilisateur : elles nomment la destination (ou disent qu'il n'y en a pas)
# et portent le vrai jeton CSRF que le HTML diffusé ne saurait pas porter.
# Les gardes vivent AU MODÈLE (`AgendaProposal`).
resources :agenda_proposals, only: [ :create, :destroy ], controller: "schedule_entries/agenda_proposals" do
  member do
    post :accept
    get  :postponement
    post :postpone
    get  :deletion
  end
end
    # T3 (ISC-828/D9) — le POINT COURANT, ressource singulière de l'événement :
    # PATCH = « passer à ce point », POST finish = « terminer ce point »
    # (avance au suivant de l'ODJ, libère au bout). La garde — organisateurs,
    # réunion en cours — vit au MODÈLE (ScheduleEntry#move_to_agenda_item!).
    resource :current_agenda_item, only: [ :update ], controller: "schedule_entries/current_agenda_items" do
      post :finish
    end
    # T4 (ISC-812/D7) — MA note de réunion, ressource SINGULIÈRE : la note est
    # celle du lecteur, créée implicitement à la première écriture (autosave).
    # La garde auteur vit au MODÈLE (MeetingNote).
    # ISC-1048 (#1162) — `import` : le MÊME upsert que l'autosave, nourri par un
    # fichier Word au lieu d'une frappe. Une seule porte d'écriture.
    resource :meeting_note, only: [ :update ], controller: "schedule_entries/meeting_notes" do
      post :import
    end
    # T5 (ISC-813/814) — le relevé d'actions, OUVERT à tous ceux qui ont accès
    # (D2). `done_inline` en POST/DELETE (état explicite, jamais un toggle
    # aveugle) ; `promotion` = la modale (GET, par utilisateur — elle liste SES
    # projets), `promote` = le geste (garde d'accès au MODÈLE, ISC-814).
    # ISC-1052→1058 (#1167) — l'action naît to-do : `promotion` devient la
    # modale « Ranger la tâche » (le même GET par utilisateur, le même select),
    # `promote` DÉPLACE le to-do quand il existe déjà et le compose sinon
    # (rattrapage d'un projet mal outillé) — une seule porte, deux cas d'état.
    # `detail` = la modale de détail (description + sous-tâches), `deletion` =
    # la modale de confirmation de suppression.
    resources :meeting_actions, only: [ :show, :create, :edit, :update, :destroy ], controller: "schedule_entries/meeting_actions" do
      member do
        post :done_inline
        delete :done_inline, action: :undo_inline
        get :promotion
        post :promote
        get :detail
        get :deletion
        patch :description
        post :subtasks
        patch "subtasks/:subtask_id", action: :toggle_subtask, as: :subtask
      end
    end
    # T6 (ISC-810/817) — « La dernière fois » : ressource SINGULIÈRE de
    # l'événement (il n'y a qu'une édition précédente). `people/:user_id` est
    # le DÉTAIL par personne en modale (D14 — on ne quitte jamais la page) ;
    # `carry` reprend UNE action restée ouverte, `carry_all` toutes celles qui
    # restent. Les gardes (édition précédente visible, action non soldée)
    # vivent AU MODÈLE (MeetingAction#carry_forward!).
    # T7 (ISC-816/824/825) — LE transcript de la réunion, ressource SINGULIÈRE
    # (il n'y en a qu'un par réunion, quelle que soit sa provenance). `audio` =
    # le dépôt de l'enregistrement (job serveur), `create` = le dépôt d'un JSON
    # déjà fait (D8, toujours ouvert), `voices` = la modale d'attribution puis
    # le geste, `retry` = relancer (l'action ne peut pas s'appeler `retry`,
    # c'est un mot-clé Ruby). Ouvert à quiconque VOIT l'événement.
    resource :transcript, only: [ :show, :create ], controller: "schedule_entries/transcripts" do
      post :audio
      get :voices
      patch :voices, action: :update_voices
      # #1109 (ISC-1017) — l'enregistrement SERVI pour l'écoute, derrière la
      # même frontière que la page (`visible_recording!`). Le `<audio>` de
      # l'écran d'attribution pointe ici, jamais sur une adresse publique.
      get :audio_file

      # #1110 (ISC-1023) — CRÉER la personne extérieure sans quitter l'écran.
      # Une réunion sur trois a un invité qui n'a pas de compte ; l'obliger à
      # passer par Contacto d'abord, c'est garantir que personne ne le fera.
      post :contact, action: :create_contact
      post :retry, action: :follow_up
      get :download
    end
    resource :last_time, only: [], controller: "schedule_entries/last_times" do
      get "people/:user_id", action: :person, as: :person
      post "carry/:action_id", action: :carry, as: :carry
      post :carry_all
    end
    # T8 (ISC-815/832) — le COMPTE RENDU : `create` demande sa rédaction à Nova
    # (job), `share` re-prévient les participants. Ressource SINGULIÈRE — il n'y
    # a qu'un compte rendu par réunion, et il vit dans `minutes` (D3). Les trois
    # gardes vivent au MODÈLE (`request_minutes!`), le contrôleur les traduit.
    # ISC-1034 (#1113) — `update` : ÉCRIRE le compte rendu à la main, sur le
    # compte rendu SEUL. `create` reste « demande sa rédaction à Nova » : deux
    # verbes pour deux gestes, sur la même ressource singulière, plutôt qu'un
    # détour par le formulaire de tout l'événement.
    resource :minutes, only: [ :create, :update ], controller: "schedule_entries/minutes" do
      post :share
    end
    # ISC-1091 (#1173) — « Regénérer le résumé » : redemander à Nova le RÉSUMÉ
    # NARRATIF que lit « La dernière fois » de l'édition suivante, sans toucher
    # au compte rendu. Ressource SINGULIÈRE, `create` seulement — une réunion a
    # un résumé, il se lit ailleurs, et rien ne se défait ici.
    resource :recap_summary, only: [ :create ], controller: "schedule_entries/recap_summaries"
    # T8 (ISC-831) — les actions oubliées suggérées par Nova : `accept` fait
    # naître la vraie action du relevé, `destroy` écarte. Ouvert à quiconque
    # voit l'événement (D2) — rien ne s'ajoute au relevé sans ce clic.
    resources :meeting_action_suggestions, only: [ :destroy ],
              controller: "schedule_entries/meeting_action_suggestions" do
      member { post :accept }
    end
  end

  # T10 Réunions (ISC-834) — LA PAGE DU TYPE : toutes les éditions d'une réunion
  # récurrente + le registre des décisions. Lecture seule ; le type se crée et se
  # pose depuis le composer d'événement (D1), jamais ici.
  resources :meeting_types, only: [ :show ]

  # L'outil « Rétrospective » (2026-10-27) — la trame de rétro de fin de projet
  # jouée dans le projet : la liste des rétros, une rétro (page guidée), ses
  # post-its et ses actions (des tâches du projet).
  resources :retrospective_boards, only: [ :show ] do
    resources :retrospectives, only: [ :new, :create ]
  end
  resources :retrospectives, only: [ :show, :update ] do
    resources :retro_notes, only: [ :create ]
    resources :retro_actions, only: [ :create ]
    resources :comments, only: [ :create ]
    # « Préparer la rétro de suivi » : une nouvelle rétro, même trame, datée du
    # jour de la visite de suivi.
    member { post :follow_up }
  end
  resources :retro_notes, only: [ :show ] do
    member { patch :vote }
  end

  resources :questionnaires, only: [ :show ] do
    resources :questions, only: [ :create ]
  end
  # 1051 §3.6 — Edit (question/cadence/heure/participants) + pause admin
  # (« Ne plus poser cette question »), via update.
  resources :questions, only: [ :show, :update ] do
    resources :answers, only: [ :create ]
    # "Ne plus me poser cette question" / "Me la reposer" (ISC-10/11).
    resource :optout, only: [ :create, :destroy ], controller: "checkin_optouts"
  end

  # La Messagerie v1 (`/messaging`, la vue « façon Slack » de 2026-10-05) est
  # RETIRÉE (2026-12) : la Messagerie React (`/app/messaging`) la remplace.
  # Chaque ancienne adresse REDIRIGE vers son équivalent React, sans jamais
  # tomber en 404 (lien d'e-mail, favori, notification d'hier) ; le hub
  # demandé (`?hub=`) et le message visé (`?message=` ou `?autour=`) sont gardés,
  # et `?status=completed` des gardés devient `?statut=traites` (cf.
  # `MessagingHub::Links.from_messaging`, qui n'accepte que des entiers).
  # `:id` est celui du RECORDING du salon ou de la conversation de ping, comme
  # dans la Messagerie React. Les gestes (POST/PATCH/DELETE) n'ont plus d'adresse :
  # la Messagerie React passe par l'API (`/api/v1/my/messaging`).
  get "messaging", to: redirect { |_params, req| MessagingHub::Links.from_messaging(req.params) }, as: nil
  get "messaging/channels/new", to: redirect { |_params, req| MessagingHub::Links.from_messaging(req.params) }, as: nil
  get "messaging/threads", to: redirect { |_params, req| MessagingHub::Links.from_messaging(req.params, view: :fils) }, as: nil
  get "messaging/saved", to: redirect { |_params, req| MessagingHub::Links.from_messaging(req.params, view: :gardes) }, as: nil
  # Le rappel de « Mes tâches » né d'un message gardé rouvre le message : il faut
  # retrouver la marque pour savoir dans quel canal (cf. `SavedMessagesController`).
  get "messaging/saved/:id", to: "saved_messages#show", as: :saved_message, constraints: { id: /\d+/ }
  { "channels" => :salon, "pings" => :ping }.each do |segment, venue|
    get "messaging/#{segment}/:id", constraints: { id: /\d+/ }, as: nil,
        to: redirect { |params, req| MessagingHub::Links.from_messaging(req.params, location: venue == :salon ? :salon : :direct, id: params[:id]) }
    %w[search older].each do |rest|
      get "messaging/#{segment}/:id/#{rest}", constraints: { id: /\d+/ }, as: nil,
          to: redirect { |params, req| MessagingHub::Links.from_messaging(req.params, location: venue == :salon ? :salon : :direct, id: params[:id]) }
    end
    get "messaging/#{segment}/:id/threads/:thread", constraints: { id: /\d+/, thread: /\d+/ }, as: nil,
        to: redirect { |params, req| MessagingHub::Links.from_messaging(req.params, location: venue == :salon ? :salon : :direct, id: params[:id], thread: params[:thread]) }
  end
  # « En ligne » (2026-10-14) : le battement d'un onglet ouvert, qui répond
  # lesquelles des personnes affichées sont en ligne (cf. OnlinePresencesController).
  # Posé par le gabarit de TOUTES les pages v1 ; la Messagerie React a le sien
  # (`/api/v1/my/messaging/presence`).
  post "presence", to: "online_presences#create", as: :presence

  # Les gestes du chat (écrire, modifier, supprimer une ligne, booster, masquer un
  # aperçu, marquer lu, supprimer un canal) n'ont plus d'adresse v1 : la
  # Messagerie React les fait par l'API (`/api/v1/recordings/:id/lines`,
  # `/api/v1/my/messaging/channels`).
  # 2026-12 : les pages Chat (Campfire) de la v1 sont RETIRÉES. `/campfires/:id`
  # (l'id du RECORDING du salon) REDIRIGE vers le canal de la Messagerie React
  # (un lien d'e-mail ou une notification d'hier ne se solde pas par un 404) ;
  # `:campfire` reste un helper nommé, car la table de liens profonds
  # (`EverythingHelper::DEEP_LINKED_TYPES`) et les e-mails le lisent.
  get "campfires/:id", to: redirect { |params, req| MessagingHub::Links.from_former_address(:salon, params[:id], req.params) },
                       as: :campfire, constraints: { id: /\d+/ }
  get "campfires/:id/files", to: redirect { |params, _req| MessagingHub::Links.room(params[:id]) },
                             as: nil, constraints: { id: /\d+/ }
  # Chatbot management (#49) : 2026-12, l'écran est en React
  # (`/app/chats/:id/chatbots`, API `/api/v1/recordings/:id/chatbots`) ; l'écran
  # v1 et ses gestes sont retirés, son adresse y mène.
  get "campfires/:campfire_id/chatbots", to: redirect("/app/chats/%{campfire_id}/chatbots"), as: :campfire_chatbots,
                                         constraints: { campfire_id: /\d+/ }

  resources :inboxes, only: [ :show ]
  # Email Forwards (#47 / ISC-21) — reader for a single forwarded email; its
  # comment thread reuses the universal Recording#comment! spine.
  resources :inbox_forwards, only: [ :show ] do
    resources :comments, only: [ :create ]
  end

  resources :participant_lists, only: [ :show ] do
    # Refonte, étape 6 (2026-10-16) — L'ONGLET « APERÇU » d'une session : la fiche
    # modifiable sur place, les séances, ce qui partira tout seul. Lecture seule :
    # la fiche écrit par `projects/:id/training`.
    resource :overview, only: [ :show ], controller: "participant_lists/overviews"
    # Refonte, étape 6 — L'ONGLET « TÂCHES » : les to-dos de la session, et le
    # geste qui active l'outil To-dos sur une session qui n'en a pas.
    resource :tasks, only: [ :show ], controller: "participant_lists/tasks" do
      post :seed
    end
    resources :participant_categories, only: [ :create ]
    resources :participants, only: [ :create ]
    # ISC-854/855 (#1017) — la sous-page « Bilan » de l'outil Formation. Ressource
    # SINGULIÈRE : une formation n'a qu'un bilan. Porte Projecto, gardée par la
    # visibilité du recording — aucun grant `academio` ni `administratio`.
    resource :finances, only: [ :show ], controller: "participant_lists/finances"
    # 2026-10-07 — clôturer le bilan (fige la contribution au pot commun) / rouvrir.
    resource :finance_closing, only: %i[create destroy], controller: "participant_lists/finance_closings"
    # #1015 — LES DOCUMENTS DE LA FORMATION, sous-page de l'outil. Ils ne se
    # déposaient que depuis le portail My Semisto : poser un support de cours
    # obligeait le coordinateur à sortir de Terranova. Porte Projecto, gardée par
    # l'appartenance au PROJET et rien d'autre — aucun grant `academio`
    # (ISC-850). `:id` est celui du RECORDING, comme partout où la spine porte la
    # visibilité : le renommage et le retrait passent par elle.
    resources :documents, only: %i[index create update destroy], controller: "training_documents"
    # #1018 (ISC-856) — LA SOUS-PAGE « EMAILS » : ce qui est parti, ce qui va
    # partir. Route en anglais, écran en français (« Emails » se dit pareil).
    # Porte Projecto, gardée par la visibilité du recording — aucun grant.
    resources :emails, only: [ :index ], controller: "participant_lists/emails"
    # 2026-10-24 — ÉCRIRE AUX PARTICIPANT·ES (depuis formations@, sans gabarit),
    # et le RATTRAPAGE de qui s'inscrit après un envoi. `:id` du rattrapage =
    # recording du participant.
    resources :messages, only: %i[new create show], controller: "participant_lists/messages" do
      post :retry, on: :member
    end
    resources :catch_ups, only: %i[create destroy], controller: "participant_lists/catch_ups"
    # 2026-10-28 — L'ONGLET « WORKFLOW » : les échéances datées du workflow du
    # type d'activité dans CETTE session (lancer, publier, décaler, passer,
    # relire et envoyer). Porte Projecto, gardée par la visibilité du recording.
    resource :workflow, only: [ :show ], controller: "participant_lists/workflows" do
      post :start
      post :publish
      patch :roles
    end
    resources :workflow_runs, only: [], controller: "participant_lists/workflow_runs" do
      member do
        post :deliver
        post :skip
        post :restore
        patch :shift
      end
    end
    # 2026-10-09 — LA SOUS-PAGE « RÉPONSES » : la question libre du formulaire
    # d'inscription et ce que chacun·e y a répondu (HTML + export CSV).
    resource :answers, only: [ :show ], controller: "participant_lists/answers"
    # ISC-841 (epic #1013, phase 2) — LA SOUS-PAGE « PRÉSENCES ». Il n'existe plus
    # qu'UNE matrice : celle qui bascule en Turbo Stream, sœur des autres
    # sous-pages de l'outil. La matrice compacte de `participant_lists#show` et le
    # `AttendancesController` de la racine ont disparu avec elle.
    # Ressource SINGULIÈRE : une formation n'a qu'une matrice de présences.
    resource :attendance, only: [ :show ], controller: "participant_lists/attendances" do
      post :toggle
    end
    # Refonte, étape 6 (2026-10-16) — LE MODE « JOUR J » : l'accueil d'une séance
    # sur téléphone (cocher les arrivées d'un pouce, les remarques, les
    # formateur·rices, écrire au groupe). Mêmes Attendance que la matrice.
    resource :day_of, only: [ :show ], path: "day-of", controller: "participant_lists/day_of" do
      post :toggle
    end
    # ISC-842 — LA SOUS-PAGE « RETOURS DE SÉANCE » : les retours groupés par séance
    # et leur saisie. Porte Projecto, gardée par la visibilité du recording.
    resources :session_feedbacks, only: %i[index create], controller: "participant_lists/session_feedbacks"
    # ISC-842 — LES PACKS d'inscription, pilotés depuis la page de l'outil. Un pack
    # n'a aucun sens hors de sa formation : il est nested sous elle, et n'a pas
    # d'index (la page de l'outil EST son index).
    resources :training_packs, only: %i[create update destroy], controller: "participant_lists/training_packs" do
      member do
        post :add_selection
        delete "selections/:registration_pack_id", action: :remove_selection, as: :remove_selection
      end
    end
  end
  # Édition d'un tarif existant (label/prix/acompte/quota) — le tarif reste la
  # source de vérité de la facturation du formulaire public, donc corrigeable.
  # 2026-11-04 — et sa suppression (corbeille, refusée s'il porte des inscriptions).
  resources :participant_categories, only: [ :update, :destroy ]
  # inc. 5 — édition d'une inscription (covoiturage, départ, consentement, note interne).
  # + paylink : créer un paiement en attente et envoyer/copier son lien de paiement.
  resources :participants, only: [ :edit, :update ] do
    # #1016 — coordonnées du contact (prénom, nom, e-mail, téléphone, région)
    # éditables depuis l'inscription, par appartenance au projet et SANS grant
    # `contacto`. Ressource SINGULIÈRE imbriquée : le contact modifiable est celui
    # du participant visible, jamais un `contact_id` porté par la requête.
    resource :contact, only: [ :update ], controller: "participants/contacts"
    member do
      post :create_payment      # crée un Payment en attente (montant = dû restant)
      post :send_payment_link   # envoie le lien de paiement par e-mail au contact
      post :remind_deposit      # #1077 — relance l'acompte non réglé, tout de suite
      post :refund_payment      # rembourse un paiement encaissé (Payment#refund!)
      # #1018 (ISC-857) — renvoie la confirmation d'inscription. POST : un email
      # réel ne part jamais d'un GET (ni d'un préchargement, ni d'un crawler).
      post :resend_confirmation
    end
  end

  resources :payments, only: [ :create ]
  resources :payment_plans, only: [ :create ] do
    collection do
      post :deliver   # envoie l'échéancier à la personne (copie formations@)
      delete :remove
    end
  end
  resources :payment_installments, only: [] do
    member do
      post :mark_paid
      post :unmark_paid
    end
  end

  resources :palettes, only: [ :show ] do
    resources :palette_items, only: [ :create ]
  end

  # D15 — le Concept absorbe le Plan : même outil (kind `plan`), scène Concept.
  resources :concepts, only: [ :show, :update ] do
    resources :plant_markers, only: [ :create ]
    # #709 — les tuiles du fond de plan. Chemin plat plutôt qu'une ressource
    # imbriquée : trois indices positionnels se lisent mieux ainsi, et c'est la
    # forme qu'attend le gabarit d'URL passé au contrôleur Stimulus.
    #
    # Les indices sont validés DANS le contrôleur, pas par une contrainte de
    # route : une contrainte `\d+` rendrait la route invisible au lint des
    # surfaces publiques (ISC-41), qui matérialise les segments dynamiques en
    # `x` pour prouver que chaque route traverse bien la pile d'authentification.
    # Une route qu'on ne peut pas prouver protégée ne vaut pas mieux qu'une
    # route non protégée.
    #
    # #1325 (ISC-1372) — une scène porte plusieurs fonds, chacun sa pyramide :
    # l'URL nomme donc le fond. L'ancienne forme reste servie et rend les tuiles
    # du fond PAR DÉFAUT — un canvas ouvert avant le déploiement continue de
    # dessiner au lieu de perdre ses tuiles en plein travail.
    get "backgrounds/:background_id/tiles/:level/:tx/:ty", to: "concept_tiles#show", as: :background_tile
    post "backgrounds/:background_id/tiles", to: "concept_tiles#create", as: :background_tiles
    get "tiles/:level/:tx/:ty", to: "concept_tiles#show", as: :tile
    post "tiles", to: "concept_tiles#create", as: :tiles
    # #751 — le relais same-origin des calques WalOnMap, pour que le mode
    # offline puisse les mettre en cache avec de vrais codes HTTP (le motif
    # complet est en tête de `ConceptGeoLayersController`). Le `kind` est
    # validé au contrôleur contre le catalogue, pas par une contrainte de
    # route — même raison qu'au-dessus (lint des surfaces publiques, ISC-41).
    get "geo_layers/:kind", to: "concept_geo_layers#show", as: :geo_layer
  end

  # Boosts (ISC-183→190). index = "Vous avez des 🚀 Boosts !" (ISC-188);
  # create/destroy = boost / remove-own-boost on a recording (ISC-183/186).
  resources :boosts, only: [ :index, :create, :destroy ]
  # "Notify me about new boosts every 3 hours" opt-in toggle (ISC-189).
  resource :boost_notifications, only: [ :create, :destroy ]
  resources :bookmarks, only: [ :create ]
  # :id is the recording id — "stop notifications" (ISC-196) unsubscribes from a thread.
  resources :subscriptions, only: [ :create, :destroy ]
  resources :public_links, only: [ :create, :update ] # ISC-16/156 — Get a public link (spine)
  resources :push_subscriptions, only: [ :create ]
  # L'historique est en React (`/app/notifications/history`, API
  # `/api/v1/my/notifications/history`) ; l'adresse redirige, le nom de route reste.
  get "notifications", to: redirect("/app/notifications/history"), as: :notifications
  resources :notifications, only: [ :update ] do
    collection { post :read_all }
    # Vitesse (2026-10-19) — le CORPS du panneau des notifications, chargé à
    # l'ouverture par un frame paresseux au lieu d'être rendu, caché, sur
    # chaque page (voir `shared/_notifications_sidebar`).
    collection { get :panel, action: :panel, path: "panel" }
    # « Consommer, c'est lire » (parité sidebar, 2026-08-17) : suivre une
    # notification la marque lue PUIS mène à ce dont elle parle.
    member { get :open }
  end
  # "Shhh…" global silence toggle (ISC-197).
  resource :notifications_silence, only: [ :create, :destroy ]
  # #771, l'écran plein `/pings` est RETIRÉ (décision Michael, 2026-08-20), puis
  # 2026-12 la page d'une conversation, ses fichiers et la réponse rapide de la
  # barre latérale : la Messagerie les remplace. Toutes ces adresses REDIRIGENT
  # (favori, lien collé dans un message ou un e-mail). `POST /pings` (créer une
  # conversation) reste : les boutons « Écrire à… » s'en servent.
  get "pings", to: redirect("/app/messaging"), as: nil
  get "pings/:id", to: redirect { |params, req| MessagingHub::Links.from_former_address(:direct, params[:id], req.params) },
                   as: :ping, constraints: { id: /\d+/ }
  get "pings/:id/files", to: redirect { |params, _req| MessagingHub::Links.direct(params[:id]) },
                         as: nil, constraints: { id: /\d+/ }
  get "pings/:id/quick_reply", to: redirect { |params, _req| MessagingHub::Links.direct(params[:id]) },
                               as: nil, constraints: { id: /\d+/ }
  # Seul reste le démarrage d'un message direct : les boutons « Écrire à… » (fiche
  # personne, projet, recherche, retours) le postent, puis la personne arrive dans
  # la Messagerie React. Renommer, ajouter, quitter et archiver passent par l'API
  # (`/api/v1/pings`).
  resources :pings, only: [ :create ]

  # Header nav.
  get "activity", to: "activity#index", as: :activity
  # 2026-10-28 — le fil complet, derrière « Voir tout le fil » ; `index` est l'essentiel.
  get "activity/feed", to: "activity#feed", as: :activity_feed
  # #802 — la TRANCHE suivante du fil, par curseur. Une page à part entière (donc
  # atteignable sans JS), rendue dans un cadre paresseux par la tranche précédente.
  get "activity/page", to: "activity#page", as: :activity_page
  get "calendar", to: "calendar#index", as: :calendar
  get "calendar/new", to: "calendar#new_event", as: :new_calendar_event
  post "calendar/events", to: "calendar#create_event", as: :calendar_events
  get "calendar/feed", to: "calendar#ical", as: :calendar_feed
  get "reports", to: "reports#index", as: :reports
  # ISC-39 (art. 1161) — un écran par rapport, comme Basecamp.
  get "reports/upcoming", to: "reports#upcoming", as: :upcoming_report
  get "reports/overdue", to: "reports#overdue", as: :overdue_report
  get "reports/unassigned", to: "reports#unassigned", as: :unassigned_report
  # Les deux rapports « par personne » sont en React (`/app/tasks/people` et
  # `/app/finances/activity`) ; les adresses redirigent avec leur `person_id` (et la
  # période), les noms de route restent (la fiche d'une personne s'en sert).
  get "reports/assignments", as: :person_assignments_report,
                             to: redirect { |_p, req| [ "/app/tasks/people", req.params.slice("person_id").to_query.presence ].compact.join("?") }
  get "reports/activity", as: :person_activity_report,
                          to: redirect { |_p, req| [ "/app/finances/activity", req.params.slice("person_id", "days").to_query.presence ].compact.join("?") }
  get "reports/activity/page", as: :person_activity_report_page, # #802
                               to: redirect { |_p, req| [ "/app/finances/activity", req.params.slice("person_id", "days").to_query.presence ].compact.join("?") }
  get "reports/throughput", to: "reports#throughput", as: :throughput_report
  # v2: the finance report is « Chiffres » › « Par projet », with its year; the
  # timeline is gone with the projects, its address leads to the agenda.
  get "reports/finance", to: redirect { |_p, req| [ "/app/finances/projects", req.params.slice("year").to_query.presence ].compact.join("?") }, as: :finance_report
  get "reports/timesheets", to: "reports#timesheets", as: :timesheets_report
  get "reports/lineup", to: redirect("/app/agenda"), as: :lineup_report
  # #772 — « La totale » est un LANCEUR : `/everything` ne montre que quatre
  # cartes, et le contenu vit derrière elles, un écran par carte (relevé du
  # 2026-08-20, VISUAL-SPEC §23 ; décision Michael). Quatre routes nommées plutôt
  # qu'une route paramétrée : chaque écran a son URL partageable, son titre et son
  # fil d'Ariane — `?screen=` les rendrait indiscernables dans les logs.
  get "everything", to: "everything#index", as: :everything
  get "everything/messages", to: "everything#messages", as: :everything_messages
  get "everything/files",    to: "everything#files",    as: :everything_files
  get "everything/tasks",    to: "everything#tasks",    as: :everything_tasks
  get "everything/comments", to: "everything#comments", as: :everything_comments
  get "search", to: "search#index", as: :search
  # Refonte, étape 4 — « /home » mène à l'accueil de la personne : Projets
  # pour qui travaille dans un hub, My Semisto sinon. 2026-10-27 — l'accueil
  # travail est supprimé ; son adresse mène à Projets.
  get "home", to: "home_pages#show", as: :home
  get "home/work", to: redirect("/")
  get "my/tasks", to: "my_tasks#index", as: :my_tasks
  # 2026-10-28 (Michael) — « Mes événements » faisait doublon avec la vue
  # Agenda du calendrier : il n'en reste que le calendrier, et l'ancienne
  # adresse y mène pour ne casser aucun lien.
  get "my/events", to: redirect("/calendar")

  # Les PANNEAUX de la barre du bas (leurs « trays »). Relevé le 2026-08-01 : chez
  # eux « My Tasks » n'est pas un lien mais un bouton qui ouvre un panneau ancré,
  # dont le contenu est une Turbo Frame paresseuse (`/my/navigation/assignment`,
  # `…/schedule`, `…/bookmarks`, `…/notes`). Mêmes quatre ici.
  get "my/tasks/assigned", to: "my_tasks#assigned", as: :my_assigned_tasks
  # #784 — la POPUP remplace le panneau de 320 px : l'onglet de la barre du bas
  # ouvre l'écran complet en overlay, sans quitter la page de fond.
  get "my/tasks/popup", to: "my_tasks#popup", as: :my_tasks_popup
  # #742 — « Mon activité » : le tray de la My Bar et sa page complète, au
  # registre des `my_tasks`/`my_events` existants (une page, un tray).
  get "my/activity", to: "my_activity#index", as: :my_activity
  get "my/activity/tray", to: "my_activity#tray", as: :my_activity_tray
  get "my/activity/page", to: "my_activity#page", as: :my_activity_page # #802
  # « Up Next » — la bascule ↑ d'une tâche vers la liste courte.
  patch "my/tasks/:id/up_next", to: "my_tasks#toggle_up_next", as: :toggle_up_next
  # #884 — ARCHIVER une tâche depuis « Mes tâches », sans quitter l'écran.
  # Même patron de retour que la flèche ci-dessus : depuis la popup, on
  # revient sur SON contenu, pas sur la page de fond.
  patch "my/tasks/:id/archive", to: "my_tasks#archive", as: :archive_my_task
  # 2026-10-27 (Michael) — la CRÉATION RAPIDE depuis « Mes tâches » : une
  # to-do dans un projet, un point pour une réunion à venir, ou un rappel à soi.
  post "my/tasks", to: "my_tasks#create", as: :create_my_task
  patch "my/reminders/:id/toggle", to: "personal_reminders#toggle", as: :toggle_personal_reminder
  # 2026-10-28 (Mohammad, par Michael) — DÉPLACER depuis « Mes tâches » : une
  # to-do vers une autre liste ou un autre projet, un rappel vers une liste (il
  # devient une to-do). `TaskMove`.
  patch "my/tasks/:id/move", to: "my_tasks#move", as: :move_my_task
  patch "my/reminders/:id/move", to: "personal_reminders#move", as: :move_personal_reminder
  get "my/events/tray", to: "my_events#tray", as: :my_events_tray
  get "my/bookmarks/tray", to: "my_bookmarks#tray", as: :my_bookmarks_tray
  get "my/notes/tray", to: "notes#tray", as: :my_notes_tray
  # #770 — le sixième panneau : pointer ses heures sans quitter ce qu'on fait.
  get "my/timesheets/tray", to: "my_timesheets#tray", as: :my_timesheets_tray
  # #770 — le panneau POSTE ici. Le projet vient du `<select>`, donc du CORPS de
  # la requête et non du chemin : sur la route imbriquée
  # (`/projects/:project_id/timesheets`), le segment d'URL gagne sur le champ
  # (Rails fusionne `path_parameters` en dernier), et il faudrait réécrire
  # l'action du formulaire en JS à chaque changement de projet — une saisie
  # muette et FAUSSE dès que le JS ne tourne pas. Même action, même garde #112,
  # un chemin de moins à tenir.
  post "my/timesheets", to: "timesheets#create", as: :my_timesheets_entry

  # Paramètres du hub (ISC-205/206) — namespace unique de réglages du hub, extraits
  # de l'Adminland Projecto : membres & rôles (+ grants d'interface), pôles, tokens
  # API, Nova (config + conso). Une seule implémentation ; chaque shell y pointe.
  # Admins du hub uniquement (HubSettings::BaseController).
  namespace :hub_settings do
    get "/", to: "dashboard#index", as: :root
    resources :people, only: [ :index, :create, :destroy ] do
      member do
        patch :role
        post :login_link # 1185 — "Send a login link"
        patch :avatar, action: :update_avatar # #76 — admin définit l'avatar d'un membre
        delete :avatar, action: :remove_avatar
        post :grant          # ISC-205 — attribuer un InterfaceGrant (décision 2026-07-02 c)
        delete :revoke_grant # ISC-205 — révoquer un InterfaceGrant
      end
    end
    # #812 — l'étape « dans quels projets ? » qui suit une invitation.
    resources :invitation_assignments, only: %i[new create]
    resources :poles, only: [ :index, :create, :update ] do
      # 2026-10-07 — la règle de contribution du pôle au pot commun : on en pose
      # une nouvelle à une nouvelle date, on retire celle qu'aucun bilan n'a servie.
      resources :contribution_rules, only: %i[create destroy], controller: "pole_contribution_rules"
    end
    # #874 — les groupes d'utilisateurs ont quitté Adminland : ce sont des objets
    # DU HUB (ISC-46, `scope_regime :hub`), ils vivent donc là où vivent les
    # pôles et les personnes. `add_members` au pluriel : un lot, pas une personne.
    resources :groups, only: [ :index, :create, :update, :destroy ] do
      member { post :add_members; delete :remove_member }
    end
    # Semos, phase 7 (D17/D19/D21/D38) — les débouchés que vendent les pôles et
    # les bons à remettre. Les admins du hub sont les opérateurs des pôles (D8).
    resources :semos_outlets, only: %i[index create update] do
      collection { post :seed_ratified }
      collection do
        patch "vouchers/:redemption_id/honor",  action: :honor,  as: :honor
        patch "vouchers/:redemption_id/cancel", action: :cancel, as: :cancel
      end
    end
    # 2026-10-23 — les CARNETS (PDF des membres) : les admins les déposent et les
    # mettent en ligne ; les membres les lisent dans My Semisto (« Carnets »).
    resources :notebooks, only: %i[index show new create edit update destroy], path: "notebooks" do
      member do
        patch :publish
        patch :unpublish
        patch :decline
      end
    end
    # 2026-10-28 — la marketplace des membres : ses modérateurs et le plafond
    # mensuel des récompenses.
    resource :marketplace, only: %i[show update], controller: "marketplace"
    # L'équipe éditoriale des carnets (relecteurs, graphiste).
    resource :notebook_team, only: %i[show update], controller: "notebook_team", path: "notebook_team"
    # Phase 2 — les sujets demandés par les membres (et leurs votes).
    resources :notebook_requests, only: %i[index destroy], path: "notebook_requests" do
      member do
        patch :fulfill
        patch :close
        patch :reopen
      end
    end
    # 2026-10-28 — les CONGÉS SCOLAIRES du hub (ex-« Congés » d'Academy) : posés
    # ici en périodes, affichés sur le calendrier global et la frise d'Academy.
    resources :school_holidays, only: %i[index create destroy]
    resources :finance_categories, only: [ :index, :create, :update ] # #387 — référentiel catégories
    # ISC-1536/1545 — les deux réglages de la lentille Finances (seuil de
    # sécurité, taux horaire de référence du Design Lab).
    resource :finances, only: %i[show update], controller: "finances"
    # ISC-371 — administration seulement : l'émission est passée au compte
    # personnel (`/account/api_tokens`), sans quoi aucun non-admin ne pouvait
    # obtenir de jeton, donc utiliser l'API.
    resources :api_tokens, only: [ :index ] do
      member { delete :revoke }
    end
    resources :nova_skill_repos, only: [ :index, :create, :destroy ] # ISC-34 config Nova
    # ISC-618/835 — les SAVOIRS de Nova écrits dans Terranova, et ses GABARITS
    # DE COMPTE RENDU (D4 : un par hub, un par type de réunion qui prime). Un
    # seul écran pour les deux : c'est le même objet, seul son emploi diffère.
    # ISC-620 — `toggle` en membre : activer ou couper un savoir est le geste
    # qu'on fait EN PARCOURANT la liste, pas après avoir ouvert un formulaire.
    resources :nova_skills, only: [ :index, :new, :create, :edit, :update, :destroy ] do
      member do
        patch :toggle
        patch :approve # mémoire d'équipe — valider un savoir proposé par Nova
      end
    end
    # ISC-1567 — les TYPES de réunion du hub et leurs « Liens utiles ». Depuis
    # le 2026-11-27, c'est LE seul endroit où un type se crée, se renomme ou se
    # supprime (admins du hub). `move` en membre : monter/descendre d'un cran
    # est le geste qu'on fait en parcourant la liste.
    resources :meeting_types, only: %i[index show create update destroy] do
      resources :links, only: %i[create update destroy], controller: "meeting_type_links" do
        member { patch :move }
      end
    end

    # ── #875 — les écrans mono-hub descendus d'Adminland (décision Michael du
    # 2026-08-24). Le critère de tri est écrit dans les deux BaseController :
    # UN hub → ici ; PLUSIEURS hubs → Adminland. Rien n'est refondu au passage,
    # les écrans arrivent tels quels. Les anciennes URL redirigent en 301.
    get "trash", to: "trash#index", as: :trash   # « View everything in the trash »
    get "email_deliveries", to: "email_deliveries#index", as: :email_deliveries # 2026-10-27 — journal des emails envoyés
    patch "trash/projects/:id/restore", to: "trash#restore_project", as: :restore_trashed_project
    resources :exports, only: %i[index create show]                  # #813 — export du hub
    get "projects", to: "projects#index", as: :projects              # #783 — qui a accès à quoi
    patch "projects/:id", to: "projects#update", as: :project       # 2026-10-07 — réglages en un geste
    patch "projects/:id/archive",   to: "projects#archive",   as: :archive_project   # 2026-10-28 — archiver depuis la liste
    patch "projects/:id/unarchive", to: "projects#unarchive", as: :unarchive_project # 2026-10-28 — section « Archivés »
    resources :todolist_templates, only: %i[index show create update destroy]
    # #1025 — l'écran des NOMS d'outils est devenu l'écran des OUTILS : il
    # renomme ET il active/désactive. L'ancienne adresse redirige (même patron
    # que les écrans descendus d'Adminland) : elle a circulé par signet.
    get   "tools",              to: "tools#index",  as: :tools
    patch "tools",              to: "tools#update"                            # renommer
    patch "tools/:kind/toggle", to: "tools#toggle", as: :toggle_tool          # activer / désactiver
    get   "tool_names",         to: redirect("/hub_settings/tools")
    # G1 Phase 14 (ISC-1085, #1172) — LA BASCULE Google Agenda du hub. Un hub →
    # `/hub_settings` (le critère de tri de `HubSettings::BaseController`), même
    # si l'issue parlait d'Adminland : ce réglage ne regarde qu'un seul hub.
    get   "google_calendar",    to: "google_calendar#index",  as: :google_calendar
    patch "google_calendar",    to: "google_calendar#update"
    get    "message_categories", to: "message_categories#index", as: :message_categories
    patch  "message_categories", to: "message_categories#update"
    delete "message_categories", to: "message_categories#destroy"
    get  "reassignments/new", to: "reassignments#new", as: :new_reassignment
    post "reassignments",     to: "reassignments#create", as: :reassignments
    resources :templates, only: [ :index, :create, :update, :destroy ] do
      member do
        post :duplicate
        patch :archive
        patch :restore
      end
      collection { get :archived }
    end

    # #875: la conso Nova a été montée dans Adminland, puis portée en React
    # (`/app/hub/settings/nova-usage`, API `/api/v1/my/hub/settings/nova_usage`) :
    # ce qui reste ici n'est qu'une redirection, pour les liens déjà en
    # circulation. La plage de dates (`start_date`, `end_date`) suit.
    get "nova_usage", to: redirect { |_p, req| [ "/app/hub/settings/nova-usage", req.query_string.presence ].compact.join("?") }
    resource :fiscality, only: [ :show, :update ], controller: "fiscality" # ISC-222 — taux TVA par hub
    # #1045 (ISC-918) — l'interrupteur de l'écran d'accueil public. Réservé aux
    # admins du hub par `HubSettings::BaseController`, comme tout ce namespace.
    resource :welcome_screen, only: [ :show, :update ], controller: "welcome_screen"
    # 4.4 (reste) — la langue par défaut du hub, posée à la création réseau,
    # devient éditable par les admins du hub (cascade user → hub → fr).
    resource :locale, only: [ :update ], controller: "locale"
  end

  # ── Adminland — L'ADMINISTRATION MULTI-HUBS (décision Michael, 2026-08-24, #875)
  #
  # LE CRITÈRE DE TRI, une fois pour toutes : ce qui concerne UN hub vit dans
  # `/hub_settings` ; ce qui traverse les hubs vit ici. Onze écrans mono-hub sont
  # descendus le 2026-08-27 ; la conso Nova est montée, parce qu'elle deviendra
  # cross-hubs. Les anciennes adresses redirigent en 301 — une URL d'admin a
  # circulé par courriel, elle ne meurt pas.
  #
  # Il n'existe PAS encore de rôle superadmin multi-hubs : Adminland reste
  # gardée par `require_admin` du hub courant, exactement comme avant. Le cadre
  # de droit multi-hubs fera l'objet d'une décision séparée (#875 ne l'invente
  # pas).
  namespace :adminland do
    # Le tableau de bord est en React (`/app/hub/settings/adminland`, API
    # `/api/v1/my/hub/settings/adminland`, admins du hub) ; l'adresse redirige, le
    # nom de route reste (le fil d'Ariane des écrans v1 qui restent s'en sert).
    get "/", to: redirect("/app/hub/settings/adminland"), as: :root

    # ISC-105→116: la conso de tokens de Nova est en React
    # (`/app/hub/settings/nova-usage`) ; l'adresse d'Adminland redirige, avec sa
    # plage de dates. Le nom de route reste : des liens et des tests s'en servent.
    get "nova_usage", as: :nova_usage,
                      to: redirect { |_p, req| [ "/app/hub/settings/nova-usage", req.query_string.presence ].compact.join("?") }

    # « Merge people » (#549) — RESTE ici, et c'est un choix, pas un oubli : un
    # `User` est GLOBAL, une fusion peut donc porter sur deux comptes présents
    # dans des hubs différents. #549 pose déjà que le droit dépend de la portée
    # (« admin du hub si les deux comptes sont mono-hub, sinon superadmin »).
    # C'est le seul écran d'Adminland qui traverse les hubs par nature.
    get "people_merges/new", to: "people_merges#new", as: :new_people_merge
    post "people_merges", to: "people_merges#create", as: :people_merges

    # ── Redirections 301 des écrans descendus vers /hub_settings ──────────────
    # Anti ISC-206, et #875 : aucune adresse d'admin ne renvoie 404.
    get "people",              to: redirect("/hub_settings/people")
    get "poles",               to: redirect("/hub_settings/poles")
    get "api_tokens",          to: redirect("/hub_settings/api_tokens")
    get "nova_skill_repos",    to: redirect("/hub_settings/nova_skill_repos")
    get "groups",              to: redirect("/hub_settings/groups")            # #874
    get "trash",               to: redirect("/hub_settings/trash")             # #875
    get "exports",             to: redirect("/hub_settings/exports")
    get "exports/:id",         to: redirect("/hub_settings/exports/%{id}")
    get "projects",            to: redirect("/hub_settings/projects")
    get "todolist_templates",  to: redirect("/hub_settings/todolist_templates")
    get "todolist_templates/:id", to: redirect("/hub_settings/todolist_templates/%{id}")
    get "tool_names",          to: redirect("/hub_settings/tools")           # #1025
    get "message_categories",  to: redirect("/hub_settings/message_categories")
    get "reassignments/new",   to: redirect("/hub_settings/reassignments/new")
    get "templates",           to: redirect("/hub_settings/templates")
    get "templates/archived",  to: redirect("/hub_settings/templates/archived")
  end

  # Public, UNAUTHENTICATED, read-only viewer for a tokenised public link
  # (ISC-16/156, Basecamp art. 1098). Served by Public::RecordingsController,
  # which does NOT inherit the authenticated stack. GET-only.
  get "public/:token", to: "public/recordings#show", as: :public_recording

  # #1326 (ISC-1390) — LA MÊME CARTE PUBLIQUE, EN SECOURS SUR L'APP. Tant que
  # `design.semisto.org` n'existe pas (DNS + domaine Coolify = geste de
  # Michael), c'est CETTE adresse qui prouve la fonctionnalité — et c'est celle
  # que les tests système et le navigateur ouvrent. Même contrôleur, même
  # rendu, toujours sans session.
  get "plans/:slug/plants/:number", to: "public/plans#plant", as: :public_plan_plant,
      constraints: { slug: /[a-z0-9][a-z0-9\-]*/, number: /\d+/ }
  get "plans/:slug", to: "public/plans#show", as: :public_plan,
      constraints: { slug: /[a-z0-9][a-z0-9\-]*/ }

  # Academio — INSCRIPTION PUBLIQUE (non authentifiée). Chemin d'écriture dédié,
  # tokenisé par la liste de participants. show = formulaire, create = inscription,
  # confirmation = page de remerciement. (Distinct du viewer lecture seule ci-dessus.)
  # 2026-11-27 — l'inscription publique à un ÉVÉNEMENT (chantier participatif,
  # journée bénévoles), distincte de celle d'une activité Academy ci-dessous.
  get  "events/:token/register",          to: "public/event_registrations#show", as: :public_event_registration
  post "events/:token/register",          to: "public/event_registrations#create"
  get  "events/:token/register/thanks",   to: "public/event_registrations#thanks", as: :public_event_registration_thanks
  get  "events/:token/register/calendar", to: "public/event_registrations#calendar", as: :public_event_registration_calendar
  get  "event-registrations/:token/cancel",  to: "public/event_unregistrations#show", as: :public_event_unregistration
  post "event-registrations/:token/cancel",  to: "public/event_unregistrations#create"
  get  "registration/:token",       to: "public/registrations#show", as: :public_registration
  post "registration/:token",       to: "public/registrations#create"
  get  "registration/:token/thanks", to: "public/registrations#confirmation", as: :public_registration_confirmation
  # Academy (2026-10-07) — contrôle d'un code promo depuis le formulaire (« Appliquer »).
  get  "registration/:token/code",  to: "public/registrations#promo_code", as: :public_registration_promo_code

  # Semisto Experience (2026-10-07) — LE LIEN PERSONNEL d'un formateur invité.
  # Non authentifié, tokenisé par le formateur : il y voit les dates ouvertes,
  # propose une activité, corrige ou retire sa proposition, lit la convention.
  scope "experience/:token", controller: "public/experience", as: :public_experience do
    get   "",                          action: :show, as: ""
    get   "convention",                action: :agreement, as: :agreement
    get   "propose",                   action: :new, as: :new_proposal
    post  "proposals",                 action: :create, as: :proposals
    get   "proposals/:id/edit",        action: :edit, as: :edit_proposal
    patch "proposals/:id",             action: :update, as: :proposal
    post  "proposals/:id/withdraw",    action: :withdraw, as: :withdraw_proposal
  end

  # Semisto Experience (Michael, 2026-12-22) — L'APPEL À FORMATEUR·RICES : un
  # seul lien public par hub (slug), le calendrier des dates et la demande du
  # lien personnel, envoyé par e-mail. 404 plat sans type Semisto Experience.
  get  "semisto-experience/:hub",        to: "public/experience_calls#show", as: :public_experience_call,
       constraints: { hub: /[a-z0-9][a-z0-9\-]*/ }
  post "semisto-experience/:hub",        to: "public/experience_calls#create",
       constraints: { hub: /[a-z0-9][a-z0-9\-]*/ }
  get  "semisto-experience/:hub/thanks", to: "public/experience_calls#thanks", as: :public_experience_call_thanks,
       constraints: { hub: /[a-z0-9][a-z0-9\-]*/ }

  # Adhésion en autonomie (2026-10-14) — DEVENIR MEMBRE de l'ASBL d'un hub sans
  # intermédiaire : formulaire public → Stripe Checkout → adhésion au paiement.
  # Le hub est désigné par son slug ; sans barème adhérent en vigueur, 404 plat.
  get  "join/:hub", to: "public/memberships#show", as: :public_membership,
       constraints: { hub: /[a-z0-9][a-z0-9\-]*/ }
  post "join/:hub", to: "public/memberships#create",
       constraints: { hub: /[a-z0-9][a-z0-9\-]*/ }

  # Academio — PAIEMENT EN LIGNE (Stripe). Non authentifié, tokenisé par le Payment
  # (chemin d'ÉCRITURE dédié, distinct du viewer lecture seule). show = page de
  # paiement (Stripe Payment Element) ; intent = crée le PaymentIntent (JSON, CSRF).
  # 2026-12-09 : offrir une activité Semisto Academy : achat d'un bon-cadeau.
  get  "gift-vouchers/:hub", to: "public/gift_vouchers#show", as: :public_gift_vouchers,
       constraints: { hub: /[a-z0-9][a-z0-9\-]*/ }
  post "gift-vouchers/:hub", to: "public/gift_vouchers#create",
       constraints: { hub: /[a-z0-9][a-z0-9\-]*/ }
  # 2026-12-15 : l'offre entreprises : commande de bons en nombre (facture
  # émise automatiquement), puis la page de suivi de la commande et ses bons.
  get  "gift-vouchers/orders/:token", to: "public/gift_voucher_orders#show", as: :public_gift_voucher_order
  get  "gift-vouchers/orders/:token/pdf", to: "public/gift_voucher_orders#pdf", as: :public_gift_voucher_order_pdf
  get  "gift-vouchers/:hub/business", to: "public/gift_voucher_orders#new", as: :public_gift_voucher_business,
       constraints: { hub: /[a-z0-9][a-z0-9\-]*/ }
  post "gift-vouchers/:hub/business", to: "public/gift_voucher_orders#create",
       constraints: { hub: /[a-z0-9][a-z0-9\-]*/ }
  # Le n° de TVA saisi → registre VIES (nom, adresse) et Peppol, pendant la frappe.
  get  "gift-vouchers/:hub/business/vat-lookup", to: "public/gift_voucher_orders#vat_lookup", as: :public_gift_voucher_vat_lookup,
       constraints: { hub: /[a-z0-9][a-z0-9\-]*/ }

  get  "pay/:token",            to: "public/payments#show",     as: :public_payment
  # Le formulaire d'avis de l'email « Comment c'était ? », sans connexion (2026-10-19).
  get  "feedback/:token",       to: "public/session_feedbacks#show",   as: :public_session_feedback
  post "feedback/:token",       to: "public/session_feedbacks#create"
  # Academy (2026-10-22) — un SONDAGE, lien ouvert : n'importe qui répond avec son nom.
  get  "poll/:token",           to: "public/polls#show", as: :public_poll
  post "poll/:token",           to: "public/polls#create"
  # Academy › Idées (2027-01-02): « Ça te tenterait ? », the public question about an idea.
  get  "interest/:token",        to: "public/interest_tests#show", as: :public_interest
  post "interest/:token",        to: "public/interest_tests#create"
  get  "interest/:token/thanks", to: "public/interest_tests#thanks", as: :public_interest_thanks
  post "pay/:token/checkout",   to: "public/payments#checkout", as: :public_payment_checkout
  # Webhook Stripe (payment_intent.succeeded) — non authentifié, signature vérifiée.
  # Distinct de /api/v1/stripe/webhook (checkout.session.completed, flux site externe).
  post "stripe/webhook", to: "public/stripe_webhooks#create", as: :public_stripe_webhook

  # Hotwire Native path configuration (native-ready).
  get "configurations/native", to: "native#path_configuration", as: :native_path_configuration

  # Health for load balancers / uptime monitors.
  get "up" => "rails/health#show", as: :rails_health_check

  # PWA (manifest + service worker) — installable app.
  get "manifest" => "rails/pwa#manifest", as: :pwa_manifest
  get "service-worker" => "rails/pwa#service_worker", as: :pwa_service_worker
  # #751 — le jeton CSRF frais que la file de synchronisation offline demande
  # avant de rejouer ses écritures (motif complet dans le contrôleur).
  get "csrf_token" => "csrf_tokens#show", as: :csrf_token
  get "vat_lookup" => "vat_lookups#show", as: :vat_lookup # 2026-10-28 — n° de TVA → fiche (VIES + Peppol)

  # Inbound chatbot webhook (#49) — UNAUTHENTICATED, token-only. The :token in
  # the path authenticates the external service and resolves to exactly one
  # campfire/hub. Served by ChatbotLinesController, which deliberately does NOT
  # inherit the authenticated base (no session, no Current.hub).
  post "chatbots/:token/lines", to: "chatbot_lines#create", as: :chatbot_lines

  # ISC-201/230 — les shells des « apps » de la constellation (Semisto OS). Chaque
  # app a son namespace de chemin ; Current.interface en dérive. Projecto reste à la
  # racine (root ci-dessous), INCHANGÉ. Contenu métier = phases 6-9.
  # ISC-1509/1510 (Phase 16) — Finances, la face LECTURE des finances, pour les
  # membres actifs à qui l'admin donne le droit `financio`. Tout y est en GET,
  # sauf la relecture des Semos : `test/integration/financio_routes_test.rb`
  # échoue sur tout autre verbe.
  #
  # v2 (F8) : les écrans sont en React sous /app/finances ; leurs adresses v1
  # y mènent, avec la même requête (structure, période, filtres), et gardent
  # leur nom de route (Financio::Screen et Calculs construisent leurs liens
  # avec, puis les traduisent en v2). Restent en Rails : l'export CSV du
  # budget et la relecture des Semos. Une dépense prévue se signale et se
  # retire par l'API (/api/v1/financio/planned_expenses).
  finances_v2 = ->(path) { redirect { |_params, req| [ path, req.query_string.presence ].compact.join("?") } }
  namespace :financio do
    root to: finances_v2.("/app/finances")
    get "treasury", to: finances_v2.("/app/finances/treasury"), as: :treasury
    get "ledger", to: finances_v2.("/app/finances/ledger"), as: :ledger
    get "documents", to: finances_v2.("/app/finances/records"), as: :pieces
    get "poles", to: finances_v2.("/app/finances/poles"), as: :poles
    # 2026-10-28 (Michael) — l'écran Design Lab a déménagé dans le Design Labs
    # Dashboard (onglet « Reporting ») ; les anciens liens y mènent.
    get "design-lab", to: redirect("/conceptio/reporting"), as: nil
    get "mileage", to: finances_v2.("/app/finances/mileage"), as: :mileage
    get "semos", to: finances_v2.("/app/finances/semos"), as: :semos # ISC-1606 : le tableau de bord des Semos (D39)
    # ISC-1610 — relire ce que le contrôle nocturne a retenu : valider ou écarter.
    patch "semos/flags/:id/clear", to: "semos_flags#clear", as: :clear_semos_flag
    patch "semos/flags/:id/reject", to: "semos_flags#reject", as: :reject_semos_flag
    get "decide", to: finances_v2.("/app/finances/decide"), as: :decide
    get "planned-expenses/new", to: finances_v2.("/app/finances/planned-expenses/new"), as: nil
    get "costs-and-budget", to: finances_v2.("/app/finances/costs-and-budget"), as: :unit_costs
    get "budget", to: "unit_costs#budget", as: :budget, defaults: { format: :csv }
    # « Fiche pour le CA »: the first screen of Chiffres on one page.
    get "board-sheet", to: "board_sheets#show", as: :board_sheet, defaults: { format: :pdf }
    get "methodology", to: finances_v2.("/app/finances/method"), as: :method
  end

  # Administratio — la lentille FINANCES du hub (config = Adminland). Reprise des
  # features de l'ancien Terranova : caisse, transactions (grand livre), dépenses,
  # recettes. Hub-scopé, grant-gated `administratio`. Le shell atterrit sur la caisse.
  namespace :administratio do
    root "home#index"
    resource  :overview, only: [ :show ], controller: "overview"    # vue d'ensemble (KPIs) — inc. 4
    resource  :cash_register, only: [ :show ], controller: "cash", path: "cash"        # la caisse : solde + mouvements
    resource  :reconciliation, only: [ :show ], controller: "reconciliation" # rapprochement (inc. 5)
    resource  :vat, only: [ :show ], controller: "vat", path: "vat" do
      get    :intervat                                       # priorité 5 — fichier XML pour Intervat
      get    :listing                                        # listing clients annuel (écran, .xml)
      post   :declaration, action: :declare                  # inscrire le dépôt (grilles figées)
      patch  :declaration, action: :update_declaration       # date de paiement, notes
      delete :declaration, action: :destroy_declaration      # retirer une inscription erronée
      post   :adjustment, action: :create_adjustment, path: "adjustment"      # 2026-10-22 — régularisation 61/62
      delete "adjustment/:adjustment_id", action: :destroy_adjustment, as: :destroy_adjustment
    end
    # 2026-10-21 — les pièces du trimestre se corrigent depuis la page TVA, un champ à la fois.
    patch "vat/documents/:kind/:id/field", to: "vat_records#field", as: :vat_record_field # kind : expense | revenue
    # Audit comptable (priorité 2) — exercices par structure, clôture et réouverture.
    resources :fiscal_years, only: %i[index show], path: "fiscal-years" do
      member do
        post :close
        post :reopen
        get  :accounts, action: :accounts, path: "accounts"                 # priorité 3 — comptes annuels (PDF)
        get  :annex, action: :annex, path: "annex"     # l'annexe (patrimoine, règles, engagements)
        patch :annex, action: :update_annex, path: "annex"
        patch :approval, action: :update_approval, path: "approval" # priorité 4 — AG, décharge, dépôt
      end
    end
    # Audit comptable (priorité 6) — le budget annuel d'une structure (?structure_id=&year=),
    # voté par l'AG, suivi contre le réalisé.
    resource :budget, only: %i[show create update], controller: "budgets" do
      patch  :approval, action: :approve, path: "approval"
      delete :approval, action: :withdraw_approval, path: "approval"
    end
    resources :budget_lines, only: %i[create update destroy], path: "budget/lines"
    # Priorité 6 (partie 2) — les subsides : tranches (recettes) et dépenses justifiées reliées.
    resources :subsidies, path: "subsidies" do
      member do
        post   :link
        delete :unlink
        patch  :field, action: :field, path: "field"
      end
    end
    # 2026-10-29 — l'échéancier administratif d'une structure, par exercice.
    resources :deadlines, only: %i[index create update destroy], path: "deadlines"
    # Priorité 8 — la liste nominative annuelle des défraiements (barème légal).
    # 2026-11-01 — le détail d'une personne, dans le panneau latéral du tableau
    # (`key` : la clé calculée par YearlyVolunteering, user-12 ou ext-…).
    get "volunteers/person", to: "volunteers#show", as: :volunteer_person
    resources :volunteers, only: %i[index], path: "volunteers"
    resources :volunteer_allowances, only: %i[create destroy], path: "volunteers/allowances"
    # Priorité 7 — l'import des extraits bancaires CODA (aperçu, import, défaire).
    resources :coda_imports, only: %i[index show create destroy], path: "coda-imports"
    resources :structures, only: %i[index create update destroy] # structures juridiques (2026-07-23)
    # 2026-10-22 — le référentiel des catégories de dépenses et recettes, géré
    # depuis Administratif : renommer et supprimer déplacent les pièces.
    resources :finance_categories, only: %i[index create update destroy], path: "categories" do
      patch :move, on: :member
      post  :merge, on: :collection # rattacher un libellé hors liste à une catégorie
    end                # dashboard trimestriel + déclaration TVA
    resources :transactions, only: %i[index show new create edit update destroy] do # grand livre
      patch :field, action: :field, on: :member, path: "field" # 2026-11-01 — édition en ligne d'UN champ depuis le tableau
      member do
        post   :reconcile   # inc. 5 — rapprocher avec une dépense/recette
        delete :reconcile, action: :unreconcile # défaire le rapprochement
        post   :ignore      # écarter du rapprochement (frais bancaires…)
        post   :restore     # remettre dans la file
        get    :reconcile_panel # modale de rapprochement in-situ (page TVA)
        post   :reconcile_km          # payer + rapprocher une note de frais km
        post   :reconcile_registration, action: :reconcile_registration # encaisser + rapprocher un paiement Academy/cotisation
      end
    end
    # #390 — typeahead contact + création à la volée depuis les formulaires finances.
    resources :contact_searches, only: %i[index create]
    # 2026-10-28 — le client d'une facture : résumé de facturation et fiche
    # modifiable dans une modale, sans quitter le formulaire.
    resources :invoice_buyers, only: %i[show edit update]
    # #389 — plusieurs justificatifs par pièce : suppression unitaire d'une pièce.
    # #404 — `show` : fiche de la pièce + ses mouvements rapprochés (modale depuis la
    # liste via turbo-frame `document_modal`, page pleine par URL directe).
    resources :expenses, only: %i[index show new create edit update destroy] do    # dépenses (inc. 2)
      delete "documents/:attachment_id", to: "expenses#remove_document", on: :member, as: :document
      patch :field, action: :field, on: :member, path: "field" # 2026-10-21 — édition en ligne d'UN champ depuis la liste
    end
    resources :revenues, only: %i[index show new create edit update destroy] do    # recettes (inc. 3)
      delete "documents/:attachment_id", to: "revenues#remove_document", on: :member, as: :document
      patch :field, action: :field, on: :member, path: "field" # 2026-10-21 — édition en ligne d'UN champ depuis la liste
    end
    # 2026-11-01 — les colonnes des tableaux Recettes / Dépenses, choisies par personne.
    patch  "table-columns/:table", to: "table_columns#update", as: :table_columns
    delete "table-columns/:table", to: "table_columns#destroy"
    # 2026-10-21 — la page d'un FOURNISSEUR (au sens large : la contrepartie,
    # client compris) : ses dépenses, ses recettes, ses chiffres. `:id` est un
    # contact ; un fournisseur qui n'a qu'un nom tapé passe par `par-nom?nom=`.
    # 2026-11-01 — tableau « façon Airtable » : la ligne s'ouvre dans le panneau
    # (`show` / `by_name` dans la frame), la fiche de facturation s'y modifie
    # (`edit` / `update`) ou depuis sa cellule (`field`).
    resources :suppliers, only: %i[index show edit update], controller: "suppliers", path: "suppliers" do
      get :by_name, on: :collection, path: "by-name"
      patch :field, on: :member, path: "field"
    end
    # 2026-10-27 — les factures de vente émises dans Administratif (Billit →
    # Recommand.eu) : brouillon, puis émission (numéro, PDF, recette).
    resources :sales_invoices, path: "invoices" do
      get :advances, on: :collection # 2026-12-01 : les acomptes déductibles d'un client
      member do
        post :issue
        get  :pdf
        post :deliver
        post :mark_sent   # 2026-11-27 — envoyée hors My Semisto
        post :unmark_sent
        post :refresh_delivery
        post :credit_note
        patch :field, action: :field, path: "field" # 2026-11-01 — édition en ligne d'un brouillon depuis le tableau
      end
    end
    # 2026-10-29 — le message des factures envoyées par e-mail, par structure et par pôle.
    get    "invoice-emails", to: "invoice_email_templates#index", as: :invoice_emails
    get    "invoice-emails/:structure_id(/:pole_id)/edit", to: "invoice_email_templates#edit", as: :edit_invoice_email
    patch  "invoice-emails/:structure_id(/:pole_id)", to: "invoice_email_templates#update", as: :invoice_email
    delete "invoice-emails/:structure_id(/:pole_id)", to: "invoice_email_templates#destroy"
    # 2026-10-21 — les factures d'ACHAT reçues par Peppol à traiter : créer la
    # dépense, la rattacher à une dépense existante, ou l'écarter. « Récupérer »
    # relève la boîte Recommand à la demande. (L'écran des ventes Billit est
    # retiré le 2026-10-29 avec Billit ; leur historique reste dans l'API.)
    resources :peppol_invoices, only: %i[index], path: "peppol-invoices" do
      post :fetch, action: :recover, on: :collection, path: "fetch"
      member do
        post :convert
        post :attach
        post :ignore
        post :restore
      end
    end

    # Epic #355 (P2) — membres de l'ASBL : liste des adhésions (id = MemberEnrollment),
    # changement de type journalisé, ajout manuel, promotion de contacts, compte user.
    resources :members, only: %i[index new create] do
      # La collection AVANT le membre : `get :show, path: ""` attraperait /members/from_contacts.
      collection do
        get  :from_contacts         # contacts du hub non-membres, sélection multiple
        post :promote_contacts      # promotion unitaire ou en masse (+ email de bienvenue)
        post :fee_campaign          # P3 — campagne « demande de cotisation 2026 » (idempotente)
        post :conversion_value_emails # #413 — adhésions offertes, envoi n°1 : email de valeur
        post :conversion_invitations  # #413 — envoi n°2 : invitation volontaire (+ lien de paiement)
      end
      member do
        # La fiche, dans le panneau latéral du tableau. L'id est un nombre : sans cela, `/members/new`
        # (« Ajouter un membre ») était pris pour la fiche d'un membre « new » et répondait 404.
        get   :show, path: "", constraints: { id: /\d+/ } # 2026-11-01
        patch :field, action: :field, path: "field" # 2026-11-01 — une cellule du tableau
        get   :edit_type            # formulaire « changer le type » (adhérent↔effectif, daté)
        patch :change_type
        post  :create_user_account  # promote_to_user! + Membership + PasswordsMailer.reset
        get   :edit_fee             # P3 — « marquer la cotisation payée » (virement reçu), date saisie
        patch :mark_fee_paid
        post  :send_fee_reminder    # rappel de cotisation, membre par membre (jamais en masse)
        get   :edit_registry        # priorité 4 — domicile et sortie (registre des membres)
        patch :update_registry
        # 2026-10-21 — ses adresses secondaires (voir `MemberEmail`).
        get    :edit_emails
        post   :add_email
        delete "emails/:email_id",         action: :remove_email,  as: :remove_email
        post   "emails/:email_id/resend",  action: :resend_email,  as: :resend_email
        patch  "emails/:email_id/primary", action: :primary_email, as: :primary_email
      end
    end
    resources :membership_fee_rates, only: %i[index new create destroy]      # barème des cotisations (P2)
    # #372 — notes de frais kilométriques : décision par un admin du hub, paiement
    # → met à jour l'Expense rapprochable.
    # #749 — la SOUMISSION MANUELLE a disparu (décision Michael du 2026-08-19,
    # « timesheet seulement ») : les kilomètres se saisissent sur le timesheet, et
    # le job du 1er du mois génère la note. `new`/`create` sont donc retirés ;
    # `destroy` reste pour les notes soumises avant la bascule.
    # 2026-10-20 — `edit`/`update` : une note se corrige (admin, ou l'auteur tant
    # qu'elle est à valider).
    resources :mileage_claims, only: %i[index show edit update destroy] do
      member do
        post :approve
        post :reject
        get  :pay   # formulaire « marquer payée » (date de paiement)
        post :pay, action: :mark_paid
        patch :field, action: :field, path: "field"
      end
    end
    # Epic #355 (P6) — demandes « devenir effectif » : décidées à l'AG, depuis
    # la liste Membres (accepter = change_type! daté / décliner).
    resources :full_member_requests, only: [], path: "full-member-requests", controller: "full_member_requests" do
      member do
        patch :accept
        patch :decline
      end
    end
    # Epic #355 (P5) — Assemblées Générales : liste antichrono, prochaine mise en
    # avant, documents attachés. L'AG accepte les nouveaux membres effectifs.
    resources :general_assemblies, only: %i[index new create edit update destroy] do
      member { delete :purge_document }
    end
    # Audit comptable (priorité 4) — gouvernance d'une structure : conseil
    # d'administration, registre UBO, registre des membres (PDF).
    resource :governance, only: :show, path: "governance", controller: "governance" do
      post :confirm_ubo
      get  :registry, action: :register, path: "registry"
    end
    resources :board_mandates, only: %i[new create edit update destroy], path: "mandates"
    resources :products, only: %i[index new create edit update destroy] do   # comptoir — produits (8.3b)
      patch :field, action: :field, path: "field", on: :member
    end
    resources :sales do                                                     # comptoir — ventes (8.3b)
      patch :field, action: :field, path: "field", on: :member
    end
  end
  # Contacto — lentille CRM sur les contacts existants (phase 6.1). Le shell
  # atterrit directement sur la liste (home redirige) ; mêmes modèles/contrats que
  # l'écran Adminland (une seule implémentation partagée via ContactsManageable).
  namespace :contacto do
    root "home#index"
    resources :contacts, only: [ :index, :new, :create, :show, :edit, :update, :destroy ] do
      member do
        post  :comment       # ISC-35 — fil de commentaires sur la fiche contact
        post  :impersonate   # ISC-210.3 — ouvrir My Semisto au nom du contact (admin)
        patch :portal_access # P.0 — toggle admin « Accès My Semisto » (opt-in)
      end
    end
    resources :merges, only: [ :new, :create ] # #29 — Fusion de contacts en double (Merge people)
    resources :duplicates, only: [ :index, :create ], path: "duplicates", controller: "duplicates" # 2026-10-22 — doublons repérés, fusion par groupe
  end
  # Phase 7 — Planto : catalogue botanique GLOBAL. Cœur = trois TABLEURS éditables
  # (Genres / Espèces / Variétés) façon feuille de calcul, avec filtres, tri,
  # recherche et édition inline (Turbo). Lecture ouverte à tout User connecté ;
  # l'édition (cell/batch) exige le grant `planto` (vérifié dans le contrôleur).
  # La fiche riche est un drill-down secondaire (show).
  namespace :planto do
    root "home#index"
    resources :genera, only: %i[index show new create update] do
      get :cell, on: :member          # formulaire d'édition inline d'une cellule
      patch :batch, on: :collection   # édition en lot d'une colonne sur des lignes sélectionnées
    end
    resources :species, only: %i[index show new create update] do
      get :cell, on: :member
      patch :batch, on: :collection
    end
    resources :varieties, only: %i[index show new create update] do
      get :cell, on: :member
      patch :batch, on: :collection
    end
    # Ajout d'un nom vernaculaire à une fiche (polymorphe genre/espèce/variété) —
    # Turbo Stream, sans quitter la fiche. Suppression symétrique.
    resources :common_names, only: %i[create destroy]
    # ISC-803/804 — propositions Nova : demander (create, lance le job), puis
    # accepter/refuser chaque proposition depuis la fiche. Grant planto requis.
    resources :suggestions, only: %i[index create] do
      member do
        post :accept
        post :reject
      end
      # ISC-1501 — accepter d'un geste tout ce que les sources disaient nettement.
      post :accept_confident, on: :collection
      # ISC-805 — Nova en LOT : depuis la barre de sélection du tableur (le form
      # batch est en PATCH, ce chemin l'est donc aussi), une demande par fiche cochée.
      patch :batch, on: :collection
    end
    # ISC-1497/1498 — Nova en LOT depuis l'accueil : un critère muet, un genre.
    resources :documentation_batches, only: %i[create]
  end
  # Conceptio — lentille du pôle design (phase 7b.1). Un design EST un projet
  # `kind: design` ; Conceptio les liste et donne une fiche métier. Aucun nouveau
  # modèle : lentille pure, grant-gated par InterfaceController.
  # ISC-221 — suggestions du catalogue botanique (JSON) pour la saisie de palette.
  # T7a (ISC-501) — page canonique d'un commentaire ancré : redirige vers
  # l'éditeur Conception, fil ouvert (sert de route de retour aux Comments).
  get "annotations/:id", to: "conception/annotations#visit", as: :annotation
  # V1.x T3 (D7) — page canonique d'un devis : redirige vers sa fiche sous son
  # design. Sans elle, un devis n'aurait pas de lien profond (sa route réelle
  # porte deux segments) et sortirait de la recherche et de l'activité.
  resources :quotes, only: [ :show ]
  resources :annotations, only: [] do
    resources :comments, only: [ :create ]
  end

  get "planto/variety_suggestions", to: "planto/variety_suggestions#index", as: :planto_variety_suggestions

  # Le Terranova Builder a été retiré (2026-12-15) : ses anciennes adresses
  # ramènent à l'accueil plutôt que de tomber en 404.
  get "builder(/*rest)", to: redirect("/")

  # Epic #1014 (ISC-848, Phase 4) — LES GESTES DU CANVAS, HORS DE LA LENTILLE.
  #
  # Ils vivaient sous `/conceptio/…`, montés à plat, et recevaient leur design
  # par paramètre. Ils n'ont JAMAIS été des écrans de la lentille : ce sont les
  # écritures de l'outil « Conception » d'un projet design, appelées depuis
  # l'éditeur. Le grant `conceptio` tombait par-dessus une garde de projet qui
  # faisait déjà tout le travail (#1067 l'avait neutralisé module par module ;
  # ici on retire la cause, pas le symptôme).
  #
  # Montés à PLAT et non sous `/projects/:project_id/…` comme l'amont et l'aval,
  # parce que leur identifiant est celui d'un RECORDING, pas d'un projet : le
  # bucket du recording dit déjà de quel chantier il s'agit, et un second
  # segment ne serait qu'une redite à tenir d'accord. La garde est donc
  # « recording + projet » (`Conception::BaseController#design_recording!`) :
  # on résout le recording dans le hub, borné aux projets design que l'on
  # coordonne — un non-membre d'un `invite_only` sans grant et un utilisateur
  # d'un autre hub tombent tous deux en 404.
  namespace :conception do
    # Objets du canvas — id = Recording id ; gardes de visibilité au contrôleur,
    # invariants (même projet, unicité) sur la spine.
    resources :patches, only: [ :show, :create, :update, :destroy ]
    # F2 — un élément de calque se décrit : panneau (frame), libellé + note,
    # retrait à la corbeille.
    resources :canvas_features, only: [ :create, :show, :update, :destroy ]
    # ISC-602/605 — les calques de croquis : création, renommage, autosave des
    # traits (JSON), retrait (corbeille, confirmé).
    resources :sketch_layers, only: [ :create, :update, :destroy ]
    # #752 — l'arpentage GPS : le dépôt d'une trace WGS84, convertie au serveur
    # et composée en calque de croquis de genre `track`.
    resources :surveys, only: [ :create ]
    # T3 — composition : lignes {quantité × specimen} d'un patch, et statut du
    # specimen (id = Recording id partout, retrait = corbeille spine).
    resources :patch_items, only: [ :create, :update, :destroy ]
    # F8 — `variety` : le tiroir « Préciser la variété » d'un specimen déjà en
    # palette (le rattachement botanique se change après coup, cf. les 117
    # cultivars perdus par l'import 7b.3).
    resources :palette_items, only: [ :update, :destroy ] do
      member { get :variety }
    end
    # T8b (ISC-500) — calques WalOnMap : ancrage Lambert 72 + préparation
    # (grille MNT + cache) ; les courbes se recalculent du cache.
    resource :data_layers, only: [ :update ]
    # #1192 (ISC-1212/1215) — CE QUE JE CHOISIS D'AVOIR SOUS LES YEUX, rangé à
    # côté de l'ancrage parce que c'est le même écran — mais ce n'est pas la même
    # chose : `data_layers` écrit LA SCÈNE (un ancrage géographique, donc une
    # écriture de conception), `layer_preferences` n'écrit que MA vue. D'où deux
    # gestes distincts et deux gardes distinctes (cf. le contrôleur).
    resource :layer_preferences, only: [ :update ], controller: "layer_preferences"
    # #1325 (ISC-1373/1375) — les fonds de plan de la scène : ajouter, renommer,
    # ordonner, définir par défaut, poser, supprimer. Ce sont des écritures de
    # CONCEPTION (`ensure_editor!`) ; choisir le fond qu'on REGARDE, lui, passe
    # par `layer_preferences` — ce n'est pas la même chose et pas la même garde.
    resources :backgrounds, only: [ :create, :update, :destroy ]
    # T7c (ISC-504) — versions du plan : timeline (frame), sauvegarde,
    # renommage, restauration (filet auto d'abord).
    resources :versions, only: [ :index, :create, :update ] do
      member { post :restore }
    end
    # #1326 (ISC-1386) — la carte publique du plan. Ressource SINGULIÈRE : il y
    # en a au plus une par design, et c'est exactement ce qui rend son adresse
    # stable. `new` ouvre le panneau de réglages en frame, `create` publie ou
    # republie, `update` ne touche que les réglages, `destroy` retire.
    resource :publication, only: %i[new create update destroy], controller: "publications"
    # T7b (ISC-503) — rôle de session par design : Éditeur / Lecteur.
    resource :role, only: [ :update ]
    # T7a (ISC-501) — annotations ancrées : pose à l'outil, fil (panneau frame),
    # résoudre/rouvrir, liste filtrée.
    resources :annotations, only: [ :index, :show, :create, :update ]
    # T6 — placement précis : génération assistée, drag (JSON), retrait en bloc.
    # F1/F4 — pose d'un sujet isolé (même `create`, parent = la scène), panneau
    # d'un plant (numéro manuel) et retrait à l'unité.
    resources :plant_markers, only: [ :create, :show, :update, :destroy ] do
      collection { delete :destroy_all }
    end
    # #1327 (ISC-1396→1398) — « Détecter les espèces » sur une photo de
    # chantier, puis « Placer sur le plan ». Trois gestes : une photo
    # (`create`, rendu en `turbo_stream` dans la visionneuse), la pose du plant
    # détecté (`place`), et le lot borné (`batch`). Rangés ici et non sous le
    # projet parce que ce sont des ÉCRITURES DU CANVAS : elles composent un
    # `PlantMarker` et son rattachement, exactement comme les autres gestes de
    # cette liste, et elles partagent leur garde (design coordonné + éditeur).
    resources :detections, only: [ :create ] do
      collection do
        post :place
        post :batch
      end
    end
    # T4b — le drawer « Ajouter depuis la pépinière » (recherche catalogue +
    # ajout). Les exports tableur (palette par vue, plantation par patch) ont
    # déménagé sous le projet le 2026-09-11 (epic #1014, Phase 3, ISC-847) :
    # `/projects/:project_id/{palette,planting}_export`.
    get "nursery", to: "nursery#index", as: :nursery
    post "nursery", to: "nursery#create"
    # #1323 (ISC-1358→1361) — CRÉER LA FICHE QUI MANQUE, sans quitter la palette.
    # Ressource SINGULIÈRE : il n'y a rien à lister ni à montrer ici, seulement
    # un formulaire en modale (`new`, chargé en frame) et son écriture (`create`,
    # qui crée l'espèce ou la variété ET l'ajoute à la palette). Le design visé
    # voyage en paramètre, comme pour le tiroir voisin.
    resource :catalogue, only: %i[new create], controller: "catalogue"
  end

  # Conceptio — LENTILLE DE COORDINATION du pôle design, et plus rien d'autre
  # (epic #1014, ISC-849, achevé par la Phase 4 le 2026-09-12). Trois écrans
  # transversaux — Demandes, Projets, Réglages — plus la racine. Tout ce qui est
  # PAR DESIGN vit dans le projet : la page de l'outil (`/concepts/:id`), ses
  # sous-pages (`/projects/:project_id/…`), son éditeur
  # (`/projects/:project_id/conception/editor`) et les gestes de son canvas
  # (`/conception/…`). Aucun contrôleur d'ici ne résout plus un design par
  # paramètre — `conceptio_project_governed_test` tient le cliquet.
  namespace :conceptio do
    root "home#index"
    # Écran « Demandes » — la moitié triage de la lentille : les designs encore
    # en Réception / Offre, avec les gestes de traitement (prochaine étape,
    # devis, passage de phase). L'index des designs garde l'autre moitié — les
    # projets en cours, du pré-design au terminé.
    get "requests", to: "requests#index", as: :requests
    # F5 — les réglages de la lentille (calques WalOnMap disponibles ; prévu
    # pour grandir). Lisible par les porteurs du grant, éditable par les admins.
    resource :settings, only: [ :show, :update ], controller: "settings"
    # Epic #1014 (ISC-849) — la lentille ne porte plus la FICHE d'un design, ni
    # ses sous-écrans, ni son éditeur : la page d'un design est celle de son
    # outil « Conception », dans le projet (`/concepts/:id`). Il ne reste ici que
    # l'index — l'écran « Projets ». Aucune redirection des anciennes URL
    # (décision Michael du 2026-09-01, l'usage était encore confidentiel).
    resources :designs, only: [ :index ]
    # 2026-10-27 (Michael) — les contacts invités à marquer leur intérêt pour un
    # stage, et qui se sont rendus disponibles : liste, carte, coordonnées.
    resources :interns, only: [ :index ]
    # 2026-10-28 (Michael) — l'onglet « Reporting » : l'ex-écran Finances ›
    # Design Lab, déménagé ici.
    resource :reporting, only: [ :show ], controller: "reporting"
  end
  # Academio — lentille de gestion cross-activités du hub (phase 6b.1). Une activité
  # de formation EST un projet `kind: academy` ; Academio les liste et donne accès à
  # leur planning (ScheduleEntry). Aucun nouveau modèle : lentille pure. Le shell
  # atterrit sur la liste (home redirige), comme Contacto/Network.
  namespace :academio do
    root "home#index"
    # ISC-840/841/842 (epic #1013) — LE NAMESPACE `academio` NE PORTE PLUS RIEN DE
    # PER-ACTIVITÉ. La fiche d'activité est devenue l'outil « Formation » du projet
    # (`/participant_lists/:id`) et ses écritures passent par `projects/:id/training`
    # (phase 1) ; les présences, les retours de séance et les packs sont devenus des
    # sous-pages de cet outil (phase 2). Aucune redirection : l'usage était
    # confidentiel, et une redirection perpétuerait la frontière qu'on supprime.
    # Academio ne garde que ce qui est TRANSVERSAL à la saison.
    # Refonte, étape 6 — le CATALOGUE : une activité est un `TrainingType`, sa page
    # liste ses sessions (projets kind: academy) et offre « Organiser une session ».
    # 2026-10-28 — « Ajouter une activité » : le formulaire propre à une session
    # (type, journées, lieu, animateur·rices, prix), plus le formulaire de projet.
    resources :activities, only: %i[index show new create]
    # 2026-10-28 — les tâches de toutes les sessions et du projet du pôle, en un lieu.
    resources :tasks, only: %i[index create] do
      post :lists, on: :collection, action: :create_list
    end
    # 2026-10-28 — la « Saison » (ex-Planning) n'est plus : sa frise ouvre la page
    # Activités, le calendrier global de l'app prend le relais. Les anciens liens y mènent.
    get "planning", to: redirect("/academio/activities"), as: nil
    resource :reporting, only: [ :show ], controller: "reporting" # Phase 6b.2 — reporting non financier agrégé (hub)
    resource :finances, only: [ :show ], controller: "finances" # Feature — bilan financier par activité et par type
    resources :locations, only: %i[index create edit update destroy] # référentiel : lieux de formation du hub (edit = fiche enrichie)
    resources :types, only: %i[index new create edit update destroy] do # référentiel : types d'activité (gabarits) du hub
      # 2026-10-28 — le workflow du type : étapes → tâches, emails, événements.
      resource :workflow, only: :show, controller: "workflows" do
        post :seed
        post :copy
        patch :roles
        patch :lifecycle
      end
      # 2026-11-04 — le MODÈLE DE COÛTS du type, qui pré-remplit le calcul du prix de chaque session.
      resource :cost_model, only: :update, controller: "type_cost_models"
      resources :workflow_steps, path: "workflow/steps", only: %i[new create edit update destroy] do
        patch :move, on: :member
      end
    end
    # 2026-10-28 — les congés sont devenus les « Congés scolaires » du HUB
    # (`/hub_settings/school_holidays`) : ils s'affichent sur le calendrier global.
    # Leur écran est en React (v2) : l'ancienne adresse y mène.
    get "holidays", to: redirect("/app/school-holidays"), as: nil
    resources :promo_codes, only: %i[index create edit update destroy] # 2026-10-07 — codes promo des inscriptions
    # 2026-10-27 — les SONDAGES ont quitté l'Academy pour toute l'équipe
    # (`/team-tools/polls` depuis le 2026-10-28) : les anciens liens y mènent toujours.
    get "sondages(/*rest)", to: redirect { |p, _| [ "/team-tools/polls", p[:rest] ].compact.join("/") }, format: false
    # 2026-10-07 — Semisto Experience : les dates ouvertes aux propositions des
    # formateurs, les formateurs invités (et leur lien), la convention versionnée,
    # et le choix d'une proposition (qui crée la session).
    scope "experience", as: "experience" do
      resources :trainers, path: "trainers", controller: "experience_trainers", only: %i[index create] do
        member do
          post :send_invitation
          post :regenerate_link
        end
      end
      resource :agreement, path: "convention", controller: "experience_agreements", only: %i[show create]
      resources :share_rules, path: "share-rules", controller: "experience_share_rules", only: %i[index create]
      # 2026-10-12 — la coordination lit les fils relais et peut répondre à
      # l'inscrit à la place du formateur.
      resources :conversations, path: "messages", controller: "experience_conversations", only: %i[index show] do
        post :reply, on: :member
      end
      resources :proposals, path: "proposals", controller: "experience_proposals", only: %i[update] do
        member do
          post :select
          post :decline
          post :cancel
        end
      end
    end
    resources :experience_slots, path: "experience", only: %i[index create edit update destroy] do
      post :second_saturdays, on: :collection, path: "second-saturdays"
    end
    # Le CARNET d'idées (ex-« Idées »). `promote` — l'idée devient une activité : c'est le
    # geste qui remplace l'ancien statut « Idée » d'une activité (retiré 2026-07-14, le mot
    # désignait deux choses).
    resources :ideas, only: %i[index create edit update destroy] do
      post :promote, on: :member
    end
    # 2026-10-06 — l'annuaire de l'Academy : les contacts étiquetés « academy »
    # (formateur·rices, lieux, partenaires), et à côté la liste des participants.
    # Pas de suppression ici : c'est un geste du CRM (Contacto).
    resources :contacts, only: %i[index new create show edit update] do
      post :comment, on: :member
      # 2026-10-08 — ranger dans l'annuaire un contact du CRM trouvé par la recherche.
      post :add_to_academy, on: :member
    end
    resources :participants, only: [ :index ]
    # Refonte, étape 6 (2026-10-16) — la rubrique « Personnes » : participant·es,
    # formateur·rices et lieux, chacun avec son historique.
    resources :facilitators, only: [ :index ], path: "people/trainers"
    resources :venues, only: [ :index ], path: "people/venues"
    # 2026-10-08 — les Docs & Files du projet « maison » du pôle Academy, rendus
    # dans la lentille (mêmes recordings ; `?dossier=` pour un sous-dossier).
    resource :documents, only: [ :show ]
  end
  # Nurserio (P.3) — app INTERNE de la pépinière : file de commandes (tri par date de
  # retrait), détail à un-bouton-primaire-par-état, vue Préparation imprimable, mode
  # jour de retrait mobile, gestion des lots. Hub-scopé, grant-gated `nurserio`.
  namespace :nurserio do
    root "orders#index"
    resources :orders, only: %i[index show] do
      member do
        post :process_order # new → processing (réserve le stock, signale les lignes non servables)
        post :ready         # processing → ready
        post :pick_up       # ready → picked_up
        post :cancel        # new/processing → cancelled
      end
    end
    get "preparation", to: "preparation#show", as: :preparation # picking list consolidée imprimable
    get "pickups", to: "pickups#index", as: :pickups           # jour de retrait (mobile)
    resources :lots, only: %i[index new create edit update] do
      patch :status, on: :member # changement de statut du lot
    end
  end
  namespace :network do # superadmin réseau
    root "home#index"
    resources :hubs, only: %i[index show new] # ISC-237/238 : anciennes adresses, redirigées vers /app/network/hubs
    resources :impersonations, only: [ :index, :create ] # #131 — journal + démarrage
    # ISC-621 (#778) — les savoirs GLOBAUX de Nova (`hub_id` NULL), hérités par
    # tous les hubs. L'étage global était câblé au modèle et affiché sur l'écran
    # de hub, mais aucune route de l'application ne permettait d'y écrire : la
    # seule façon de créer une ligne globale était la console. C'est ici que le
    # trou se bouche, dans la zone superadmin — la garde vient d'InterfaceController.
    # v2 : liste, ajout et dépôts dans l'app (`/app/network/nova`) ; l'édition
    # v1 reste pour un corps qui porte une pièce jointe.
    resources :nova_skills, only: %i[index new edit update destroy]
  end

  # ── LE SERVEUR MCP (Claude & co.) ─────────────────────────────────────────
  # `/mcp` rejoue l'API privée au nom de la personne (cf. `McpController`) ; les
  # routes OAuth qui suivent sont ce qui permet à un client comme Claude de s'y
  # connecter seul : découverte, enregistrement, consentement, échange du code.
  post   "mcp", to: "mcp#create"
  get    "mcp", to: "mcp#stream"
  delete "mcp", to: "mcp#destroy"
  get  ".well-known/oauth-protected-resource(/*resource)", to: "oauth/metadata#protected_resource",
       format: false, as: :oauth_protected_resource
  get  ".well-known/oauth-authorization-server(/*issuer)", to: "oauth/metadata#authorization_server",
       format: false, as: :oauth_authorization_server
  post "oauth/register",  to: "oauth/registrations#create", as: :oauth_register
  get  "oauth/authorize", to: "oauth/authorizations#new",   as: :oauth_authorize
  post "oauth/authorize", to: "oauth/authorizations#create"
  post "oauth/token",     to: "oauth/tokens#create",        as: :oauth_token

  # Where Google sends an admin back after connecting a shared mailbox (the Mail
  # space). This exact address is registered in the Google Cloud console.
  get "mailboxes/callback", to: "mailbox_connections#callback", as: :mailbox_callback

  # Private API — token auth + hub scoping; polymorphic over the Recording registry.
  namespace :api do
    namespace :v1 do
      # Parité interface ↔ API (MCP, 2026-10-05) : un fichier par domaine dans
      # `config/routes/`, pour que les surfaces ajoutées ne se marchent pas dessus.
      draw(:api_content)
      draw(:api_projects)
      draw(:api_meetings)
      draw(:api_academy)
      draw(:api_administratio)
      draw(:api_settings)
      get "health", to: "health#show"
      # ISC-378 — l'identité du porteur du jeton, ses hubs, ses grants et les
      # scopes effectifs : la réponse à « qu'est-ce que j'ai le droit de faire ».
      get "me", to: "me#show"
      get "openapi", to: "openapi#show"
      # 2026-10-22 — envoyer un fichier sans multipart (clients JSON, MCP) : réserve
      # l'envoi direct, le `signed_id` se passe ensuite à la pièce (`ApiDirectUpload`).
      resources :direct_uploads, only: :create
      # ISC-440 — les GESTES de la spine, pas seulement ses champs. Ils sont
      # écrits une fois sur `Recording` et hérités par les 34 recordables : les
      # exposer ici encaisse le dividende de « tout est un Recording ».
      resources :recordings, only: [ :index, :show, :create, :update, :destroy ] do
        member do
          post   :comments      # commenter
          post   :boost         # 🚀 booster
          delete :boost, action: :unboost
          post   :subscription, action: :subscribe
          delete :subscription, action: :unsubscribe
          post   :read          # marquer lu
          post   :bookmark      # marque-page (idempotent)
          delete :bookmark, action: :unbookmark
          # #1062 (ISC-963) — mis en avant sur la page du projet. Même patron que
          # le marque-page ; le plafond de 10 et « membres du projet » viennent
          # du MODÈLE, donc cette porte-ci les applique à l'identique.
          post   :spotlight
          delete :spotlight, action: :unspotlight
          post   :archive
          post   :restore
          patch  :assignees
          patch  :column
          patch  :move
          post   :copy
          post   :merge, action: :merge_contact # fusion de contacts (ISC-441/#549)
          # Phase 12 T1 (ISC-818/822) — statut de réunion d'un ScheduleEntry.
          # La garde organisateur vit au MODÈLE : l'API ne la contourne pas.
          post   :meeting_start
          post   :meeting_end
          # T10 — le rattrapage d'une réunion tenue sans qu'on ait cliqué
          # « Démarrer » : pose les deux horodatages d'un coup.
          post   :meeting_held
          # « Cette réunion n'a pas eu lieu » : remet une réunion démarrée ou
          # terminée par erreur à « à venir ». Organisateurs (garde au modèle).
          post   :meeting_reset
          # « Reprendre la réunion » : une réunion terminée trop tôt revient en
          # cours. Organisateurs et admins du hub (garde au modèle).
          post   :meeting_resume
          # T9 (ISC-821/822) — obtenir un lien de visio Google Meet et le poser
          # dans le Lieu. ORGANISATEURS seulement (garde au modèle) ; jamais un
          # second lien sans `force=true`.
          post   :meeting_link
          # G1 Phase 14 (ISC-1088, #1172) — REJOUER la poussée vers Google
          # Agenda. Même style de chemin que les gestes ci-dessus, et la même
          # règle : la garde et les effets vivent au service partagé, l'API ne
          # réimplémente rien.
          post   :google_sync
          # #1160 — LE CYCLE DE VIE D'UN DEVIS. Même style de chemin que les
          # gestes ci-dessus (préfixe plat, pas un second niveau de ressource) :
          # un seul style dans le spec. Les trois appellent les services que
          # l'écran appelle — `QuoteDispatch`, `QuoteAcceptance`, `QuoteVersioning`.
          post   :quote_send
          post   :quote_accept
          post   :quote_new_version
          # ISC-1045 (#1161) — ANNULER un événement sans le supprimer, et le
          # rétablir. Parité de geste avec l'écran : la garde, les refus, la
          # trace et les notifications vivent au MODÈLE, l'API les traduit.
          post   :cancel
          delete :cancel, action: :uncancel
        end
        # ISC-401 — les lignes de chat d'un Campfire : l'annexe s'expose via son
        # recording (patron QuestionParticipant), jamais en ressource parallèle.
        resources :lines, controller: "campfire_lines", only: [ :index, :create, :update, :destroy ]
        # ISC-811/822 — l'ordre du jour d'un ScheduleEntry : l'annexe s'expose
        # via son recording (patron CampfireLines), jamais en ressource
        # parallèle. La garde organisateurs vit AU MODÈLE : l'API ne la
        # contourne pas, elle la traduit (403 organizers_only).
        resources :agenda_items, only: [ :index, :create, :update, :destroy ] do
          collection { patch :reorder }
          # ISC-1063 (#1168) — parité de geste : marquer un point « traité »
          # (PATCH) et le rouvrir (DELETE). Même modèle, mêmes refus nommés —
          # 403 organizers_only, 422 pause_not_coverable.
          member do
            patch  :cover
            delete :cover, action: :uncover
            # Michael, 2026-12-16 — reporter un point non traité à la prochaine réunion.
            post   :postpone
          end
          # ISC-1069 (#1169) — la note du point par l'API, ressource SINGULIÈRE
          # sous le point (il y en a exactement une). GET lit, PUT écrit — même
          # modèle, mêmes refus nommés que l'écran : 422 `pause_has_no_note`,
          # 404 hors du hub, 401 sans jeton, 403 sans scope `projecto`.
          # Le chemin est nesté sous le RECORDING de l'événement comme tout le
          # reste des annexes de réunion (patron CampfireLines) — l'issue
          # écrivait `/agenda_items/{id}/note` à plat, la spine ne monte pas de
          # ressource parallèle.
          resource :note, only: [ :show, :update ], controller: "agenda_notes"
          # Michael, 2026-12-17 : les slides du point, partagées en direct.
          resource :slides, only: [ :show, :update, :destroy ], controller: "agenda_slides" do
            patch  :position
            put    :projection, action: :project
            delete :projection, action: :stop_projecting
          end
        end
# ISC-1584 — les PROPOSITIONS de points par la spine, même patron que
# l'ODJ : lire, déposer, retirer, et les deux gestes d'organisateur.
# Refus nommés au modèle, traduits ici : 403 participants_only /
# organizers_only / author_or_organizers_only, 409 event_cancelled,
# 422 no_next_meeting (avec le message à montrer), 422 not_a_meeting.
resources :agenda_proposals, only: [ :index, :create, :destroy ] do
  member do
    post :accept
    post :postpone
    # Michael, 2026-12-15 : refuser avec une note (modifiable, supprimable
    # par PATCH avec une note vide) et soutenir un point (« 👍 »).
    post :refuse
    patch :refusal_note
    post :support
    delete :support, action: :unsupport
  end
end
        # T3 (ISC-828/822) — le point courant par la spine : PATCH le pose,
        # DELETE le libère. Même régime que le statut : la garde est au modèle,
        # l'API la traduit (403 organizers_only, 409 meeting_wrong_state).
        resource :current_agenda_item, only: [ :update, :destroy ]
        # T4 (ISC-812/822) — les notes de réunion par la spine : lire TOUTES
        # (quiconque voit l'événement), écrire LA SIENNE (POST = création
        # implicite/upsert, PATCH par id). La garde auteur vit AU MODÈLE :
        # l'API ne la contourne pas, elle la traduit (403 author_only).
        # ISC-1050 (#1162) — l'import Word par l'API : multipart (`file`, `mode`),
        # même service et même upsert de MA note que l'écran. C'est aussi la
        # porte par laquelle les anciennes notes Word rentreront en masse.
        resources :meeting_notes, only: [ :index, :create, :update ] do
          collection { post :import }
        end
        # T5 (ISC-813/814/822) — le relevé d'actions d'un ScheduleEntry, via SON
        # recording (patron AgendaItem). Ouvert à quiconque VOIT l'événement
        # (D2) ; la promotion, elle, est bornée AU MODÈLE aux projets du
        # promoteur (403 project_off_limits sinon — l'API ne contourne pas).
        # ISC-1059 (#1167) — `todo` : RANGER la tâche née avec l'action (elle naît
        # to-do depuis le renversement du 2026-09-09). Nesté sous le recording
        # de l'événement comme tout le reste du relevé — l'issue écrivait
        # `/meeting_actions/{id}/todo` à la racine, mais une ressource parallèle
        # hors du recording porteur aurait dû réécrire sa propre garde d'accès.
        # Les décisions consignées en séance (Michael, 2026-12-17) : de
        # l'événement, ouvertes à qui écrit au projet.
        resources :meeting_decisions, only: [ :index, :create, :update, :destroy ]
        resources :meeting_actions, only: [ :index, :create, :update, :destroy ] do
          member do
            post :done_inline
            delete :done_inline, action: :undo_inline
            post :promote
            patch :todo
          end
        end
        # T6 (ISC-810/817/822) — « La dernière fois » : le BILAN de l'édition
        # précédente (essentiel du CR, actions par personne, seules les
        # ouvertes) et la REPRISE d'une action restée ouverte. Le calcul et la
        # borne d'accès sont ceux de l'écran — l'édition précédente est celle
        # que le PORTEUR DU JETON peut voir.
        resource :last_time, only: [ :show ] do
          post "carry/:meeting_action_id", action: :carry, as: :carry
        end
        # T8 (ISC-815/832/822) — le COMPTE RENDU par la spine : POST demande sa
        # rédaction à Nova (job), `share` re-prévient les participants. Les
        # gardes vivent AU MODÈLE : l'API ne les contourne pas, elle les traduit
        # (403 organizers_only, 409 meeting_wrong_state / minutes_by_hand).
        resource :minutes, only: [ :create ], controller: "minutes" do
          post :share
        end
        # T8 (ISC-831/822) — les actions oubliées suggérées par Nova : lire,
        # accepter (naissance d'une vraie action du relevé), écarter. Ouvert à
        # quiconque VOIT l'événement, comme le relevé lui-même (D2).
        resources :meeting_action_suggestions, only: [ :index, :destroy ] do
          member { post :accept }
        end
        # #1140 — POINTER LES HEURES DE TOUS LES PARTICIPANTS d'une réunion, par
        # la spine : un POST, un lot de lignes. Mêmes gardes que l'écran, tenues
        # AU MODÈLE — l'API les TRADUIT (403 not_organizer, 422
        # time_tracking_disabled, 422 meeting_state, 422 invalid).
        resources :timesheets, only: [ :create ]
        # T7 (ISC-816/824/825/822) — le transcript par la spine : le lire, en
        # DÉPOSER un déjà fait (D8), ATTRIBUER ses voix. Le dépôt d'audio n'est
        # pas exposé (un fichier de plusieurs centaines de Mo ne voyage pas en
        # JSON) — l'exclusion est déclarée, pas oubliée.
        resource :transcript, only: [ :show, :create ] do
          patch :voices
        end
      end
      # T10 (ISC-834/822) — les TYPES de réunion du hub, et la page d'un type :
      # ses éditions (bornées à ce que le porteur du jeton peut voir), le taux
      # de complétion des actions par édition, et le registre des décisions.
      # Écriture admins du hub seulement (2026-11-27) : un événement ne fait
      # que choisir un type existant.
      # Les pôles du hub, en lecture — de quoi choisir le `pole_id` d'un projet.
      resources :poles, only: [ :index ]
      resources :meeting_types, only: %i[index show create update destroy] do
        # ISC-1569 — les « Liens utiles » d'un type, en écriture : admins du hub
        # seulement. La lecture voyage avec le type (`links`).
        resources :links, only: %i[create update destroy], controller: "meeting_type_links" do
          member { patch :move }
        end
      end
      # ISC-1302 (#1259) — LA TRANSCRIPTION D'UN FICHIER, par l'API. `:upload_id`
      # est l'identifiant du RECORDING du fichier, comme partout ailleurs dans
      # cette API : un `Upload` s'y lit déjà par `/recordings/{id}`, et exposer
      # une seconde clé primaire pour le même objet serait un second chemin à
      # tenir. `POST` lance (409 si une transcription est en vol, 422 si le
      # fichier n'a pas de son, 403 si le porteur du jeton n'écrit pas dans le
      # projet), `GET` lit l'état et, quand c'est prêt, le document produit.
      resources :uploads, only: [] do
        resource :transcript, only: [ :show, :create ], controller: "uploads/transcripts"
      end
      # ISC-407 — la recherche globale : même index, même portée que l'écran.
      get "activity", to: "activity#index"
      get "everything", to: "activity#everything"
      get "recordings/:recording_id/events", to: "activity#recording_events"
      get "search", to: "search#index"
      # ISC-408 — les notifications du porteur, scopées hub.
      # ISC-438 — l'adhésion ASBL : cotisations, AG, demandes d'effectif (admin du hub).
      scope :asbl, controller: :asbl do
        get "fees", action: :fees
        post "fees/:id/mark_paid", action: :mark_fee_paid
        get "rates", action: :rates
        get "assemblies", action: :assemblies
        get "full_member_requests", action: :full_member_requests, as: :full_member_requests
      end
      # 2026-10-18 — « en ordre de cotisation ? » pour Semisto Terranova (remise
      # membre). POST : l'adresse voyage dans le corps, jamais dans l'URL.
      post "asbl/standing", to: "asbl_standings#show"
      # ISC-436 — Academio : la lentille la plus riche gagne sa surface.
      namespace :academio do
        resources :activities, only: %i[index show] do
          # 2026-10-07 — clôturer le bilan (fige la contribution au pot commun) / rouvrir.
          resource :closing, only: %i[create destroy], controller: "activity_closings"
        end
        resources :attendances, only: %i[index create destroy]
        resources :registration_packs, only: %i[index create destroy]
        # 2026-12-09 : bons-cadeaux : les types (réglages) et les gestes sur un bon.
        resources :gift_voucher_kinds, only: %i[create update destroy]
        resources :gift_vouchers, only: [] do
          member do
            post :deliver
            post :resend
            post :cancel
          end
        end
        # 2026-12-15 : l'offre entreprises : le palier de remise et les gestes sur une commande.
        resource :gift_voucher_settings, only: :update
        resources :gift_voucher_orders, only: [] do
          member do
            post :invoice
            post :cancel
          end
        end
        get "types", to: "referentials#types"
        get "locations", to: "referentials#locations"
      end
      # 2026-10-07 — les pots (pot commun + pot de chaque pôle), scope `financio`.
      namespace :financio do
        get "pots", to: "pots#show"
        get "semos", to: "semos#show" # ISC-1600 — Finances › Semos, en totaux
        # ISC-1610 — ce que le contrôle nocturne a retenu, et sa relecture.
        get "semos/flags", to: "semos_flags#index"
        patch "semos/flags/:id/clear", to: "semos_flags#clear"
        patch "semos/flags/:id/reject", to: "semos_flags#reject"
      end
      # ISC-1600 — les Semos : les règles du hub (lecture), et MON portefeuille.
      resources :semos_policies, path: "semos/policies", only: %i[index show]
      get "my/semos", to: "semos_wallets#show"
      get "my/semos/entries", to: "semos_wallets#entries"
      # v2 : « Mes Semos » comme l'écran My Semisto, portefeuille global (MySemos).
      # v2 : l'accueil de l'Espace Membre, et les deux gestes de son invitation à l'annuaire.
      # v2 : les carnets de l'Espace Membre, la liseuse et le merci aux auteurs.
      get "my/notebooks", to: "my_notebooks#index"
      # Proposer un carnet, les sujets demandés, l'atelier (écrans v2 des carnets).
      post "my/notebooks/proposals", to: "my_notebook_proposals#create"
      patch "my/notebooks/proposals/:id/manuscript", to: "my_notebook_proposals#manuscript", constraints: { id: /\d+/ }
      delete "my/notebooks/proposals/:id", to: "my_notebook_proposals#destroy", constraints: { id: /\d+/ }
      get "my/notebooks/requests", to: "my_notebook_requests#index"
      post "my/notebooks/requests", to: "my_notebook_requests#create"
      delete "my/notebooks/requests/:id", to: "my_notebook_requests#destroy", constraints: { id: /\d+/ }
      post "my/notebooks/requests/:id/vote", to: "my_notebook_requests#vote", constraints: { id: /\d+/ }
      delete "my/notebooks/requests/:id/vote", to: "my_notebook_requests#unvote", constraints: { id: /\d+/ }
      get "my/notebooks/workshop", to: "my_notebook_workshop#index"
      patch "my/notebooks/workshop/:id/:step", to: "my_notebook_workshop#step", constraints: { id: /\d+/, step: /[a-z_]+/ }
      get "my/notebooks/:id", to: "my_notebooks#show", constraints: { id: /\d+/ }
      post "my/notebooks/:id/thank", to: "my_notebooks#thank", constraints: { id: /\d+/ }
      get "my/member_home", to: "my_member_homes#show"
      post "my/member_home/directory_join", to: "my_member_homes#join_directory"
      post "my/member_home/directory_snooze", to: "my_member_homes#snooze_directory_invite"
      # v2 : le Playbook du hub (lecture, et le « J'ai lu » d'une page clé).
      get "my/playbook", to: "my_playbook#index"
      get "my/playbook/chapters/:id", to: "my_playbook#chapter", constraints: { id: /\d+/ }
      get "my/playbook/pages/:id", to: "my_playbook#page", constraints: { id: /\d+/ }
      get "my/playbook/pages/:id/history", to: "my_playbook#history", constraints: { id: /\d+/ }
      post "my/playbook/pages/:id/read", to: "my_playbook#read", constraints: { id: /\d+/ }
      # v2 : écrire le Playbook (chapitres, co-auteurs, pages, ordre, corbeille).
      scope "my/playbook", controller: "my_playbook_edition", constraints: { id: /\d+/ } do
        post "chapters", action: :create_chapter, as: nil
        get "chapters/:id/edit", action: :edit_chapter
        patch "chapters/:id", action: :update_chapter
        patch "chapters/:id/move", action: :move_chapter
        delete "chapters/:id", action: :trash_chapter
        post "chapters/:id/coauthors", action: :add_coauthor
        delete "chapters/:id/coauthors/:user_id", action: :remove_coauthor, constraints: { user_id: /\d+/ }
        get "chapters/:id/pages/new", action: :new_page
        post "chapters/:id/pages", action: :create_page
        get "pages/:id/edit", action: :edit_page
        patch "pages/:id", action: :update_page
        patch "pages/:id/move", action: :move_page
        delete "pages/:id", action: :trash_page
        get "trash", action: :trash, as: nil
        post "trash/:id/restore", action: :restore
      end
      # v2 : les missions des Food Forest Heroes (Espace Membre, lot 5).
      get "my/missions", to: "my_missions#index"
      get "my/missions/journey", to: "my_missions#journey"
      patch "my/missions/week", to: "my_missions#week"
      get "my/missions/proposal", to: "my_missions#proposal_form"
      post "my/missions/proposals", to: "my_missions#propose"
      get "my/missions/positioning", to: "my_missions#positioning"
      patch "my/missions/positioning", to: "my_missions#update_positioning"
      # v2 : voter pour le Hero du mois, pointer la quête du Welcome Day (avant `:id`).
      get "my/missions/hero-month", to: "my_hero_month#show"
      post "my/missions/hero-month", to: "my_hero_month#vote"
      get "my/missions/welcome", to: "my_welcome_day#show"
      post "my/missions/welcome/:member_id/met", to: "my_welcome_day#met", constraints: { member_id: /\d+/ }
      get "my/missions/:id", to: "my_missions#show"
      post "my/missions/:id/interest", to: "my_missions#interest"
      delete "my/missions/:id/interest", to: "my_missions#withdraw_interest"
      post "my/missions/:id/vote", to: "my_missions#vote"
      delete "my/missions/:id/vote", to: "my_missions#unvote"
      # v2 : la vie d'une mission (nouvelles, pause, relais, accomplie) et les mercis.
      post "my/missions/:id/updates", to: "my_mission_life#create_update"
      delete "my/missions/:id/updates/:update_id", to: "my_mission_life#destroy_update"
      post "my/missions/:id/pause", to: "my_mission_life#pause"
      delete "my/missions/:id/pause", to: "my_mission_life#resume"
      post "my/missions/:id/renew", to: "my_mission_life#renew"
      post "my/missions/:id/handover", to: "my_mission_life#handover"
      post "my/missions/:id/assignments/:assignment_id/remove", to: "my_mission_life#remove"
      post "my/missions/:id/complete", to: "my_mission_life#complete"
      post "my/missions/:id/crest", to: "my_mission_life#crest"
      post "my/missions/:id/thanks", to: "my_mission_life#thank"
      # v2 : la coordination d'une mission (admins du hub, référent, Hero) :
      # créer et corriger, accepter ou décliner une idée, l'équipe.
      get "my/missions/new/form", to: "my_mission_admin#new_form"
      post "my/missions", to: "my_mission_admin#create"
      get "my/missions/:id/form", to: "my_mission_admin#edit_form"
      patch "my/missions/:id", to: "my_mission_admin#update"
      post "my/missions/:id/accept", to: "my_mission_admin#accept"
      post "my/missions/:id/decline", to: "my_mission_admin#decline"
      get "my/missions/:id/team", to: "my_mission_team#show"
      post "my/missions/:id/assignments", to: "my_mission_team#assign"
      delete "my/missions/:id/assignments/:assignment_id", to: "my_mission_team#unassign"
      get "my/missions/:id/engagement", to: "my_mission_team#commitment"
      post "my/missions/:id/engagement", to: "my_mission_team#accept_commitment"
      post "my/missions/:id/project", to: "my_mission_team#link_project"
      post "my/missions/:id/flags/:flag_id/clear", to: "my_mission_team#clear_flag"
      patch "my/missions/:id/envelope", to: "my_mission_team#envelope"
      get "my/herbarium", to: "my_herbaria#show"
      # v2 : « Mes activités » (Academy, côté membre).
      get "my/trainer", to: "my_trainer#index"
      get "my/trainer/:id", to: "my_trainer#show", constraints: { id: /\d+/ }
      get "my/experience", to: "my_experience#index"
      get "my/experience/:id", to: "my_experience#show", constraints: { id: /\d+/ }
      post "my/experience/:id/email", to: "my_experience#email", constraints: { id: /\d+/ }
      get "my/experience/:id/messages/:relay_id", to: "my_experience#conversation", constraints: { id: /\d+/, relay_id: /\d+/ }
      post "my/experience/:id/messages/:relay_id", to: "my_experience#write", constraints: { id: /\d+/, relay_id: /\d+/ }
      get "my/experience/:id/attendance", to: "my_experience#attendance", constraints: { id: /\d+/ }
      put "my/experience/:id/attendance", to: "my_experience#save_attendance", constraints: { id: /\d+/ }
      get "my/experience/:id/expenses", to: "my_experience#expenses", constraints: { id: /\d+/ }
      post "my/experience/:id/expenses", to: "my_experience#create_expense", constraints: { id: /\d+/ }
      delete "my/experience/:id/expenses/:expense_id", to: "my_experience#destroy_expense", constraints: { id: /\d+/, expense_id: /\d+/ }
      get "my/activities", to: "my_activities#index"
      get "my/activities/:id", to: "my_activities#show", constraints: { id: /\d+/ }
      post "my/activities/:id/sessions/:session_id/feedback", to: "my_activities#feedback", constraints: { id: /\d+/, session_id: /\d+/ }
      patch "my/activities/:id/carpooling", to: "my_activities#carpooling", constraints: { id: /\d+/ }
      post "my/activities/:id/carpooling/contact", to: "my_activities#carpooling_contact", constraints: { id: /\d+/ }
      post "my/activities/:id/documents", to: "my_activities#create_documents", constraints: { id: /\d+/ }
      delete "my/activities/:id/documents/:document_id", to: "my_activities#destroy_document", constraints: { id: /\d+/, document_id: /\d+/ }
      patch "my/activities/:id/sessions/:session_id/album", to: "my_activities#album", constraints: { id: /\d+/, session_id: /\d+/ }
      get "my/directory", to: "my_directory#index"
      get "my/directory/:id", to: "my_directory#show", constraints: { id: /\d+/ }
      # The « Pépinière » page: the nursery's plant list and a request sent by e-mail.
      get "my/nursery", to: "my_nursery#show"
      post "my/nursery/requests", to: "my_nursery#create_request"
      put "nursery/plant_list", to: "nursery_plant_lists#update"
      # v2 : « Mon profil » et « Ma carte de membre », sur MA fiche membre.
      get "my/profile", to: "my_profile#show"
      patch "my/profile", to: "my_profile#update"
      delete "my/profile/avatar", to: "my_profile#remove_avatar"
      patch "my/profile/visibility", to: "my_profile#visibility"
      patch "my/profile/internship", to: "my_profile#internship"
      patch "my/profile/heroes", to: "my_profile#heroes"
      delete "my/session", to: "my_session#destroy"
      get "my/membership", to: "my_membership#show"
      post "my/membership/full_member_request", to: "my_membership#full_member_request"
      get "my/assemblies/:id", to: "my_assemblies#show"
      get "my/card", to: "my_member_card#show"
      patch "my/card", to: "my_member_card#update"
      get "my/semos/wallet", to: "my_semos#show"
      get "my/semos/wallet/entries", to: "my_semos#entries"
      # v2 : « Envoyer des Semos ». L'envoi est un geste de l'écran (`require_screen!`).
      get "my/semos/transfer", to: "my_semos_transfers#show"
      post "my/semos/transfers", to: "my_semos_transfers#create"
      # v2 : la charte et ses gestes, le guide, un débouché et l'achat. Accepter
      # la charte et acheter sont des gestes de l'écran (`require_screen!`).
      get "my/semos/charter", to: "my_semos_charter#show"
      post "my/semos/activation", to: "my_semos_charter#activate"
      post "my/semos/charter_acceptance", to: "my_semos_charter#accept"
      get "my/semos/guide", to: "my_semos_guide#index"
      get "my/semos/guide/:chapter", to: "my_semos_guide#show"
      get "my/semos/outlets/:id", to: "my_semos_outlets#show"
      post "my/semos/outlets/:id/purchases", to: "my_semos_outlets#buy"
      # v2 : une nouvelle du mois en entier (v1 /my/news/:id).
      get "my/news/:id", to: "my_news#show"
      # v2 : la visite d'accueil d'une nouvelle personne (v1 /welcome/projects et /welcome/tour/:step).
      get "my/welcome", to: "my_welcome#show"
      # ISC-437 — paiements : lister, enregistrer, marquer payé, « qui n'a pas soldé ».
      resources :payments, only: %i[index show create] do
        member { post :mark_paid; post :refund; post :cancel }
        collection { get :outstanding; get :plans }
      end
      # ISC-408 — les pings : MES conversations, poster, répondre, archiver.
      resources :pings, only: %i[index show create] do
        member { post :messages, action: :reply; post :archive }
      end
      # ISC-410 — les vues du matin.
      get "my/timesheets", to: "my#timesheets"
      get "my/bookmarks", to: "my#bookmarks"
      delete "my/bookmarks/:id", to: "my#remove_bookmark", constraints: { id: /\d+/ }
      # v2 — l'accueil unique (agir, semaine, projets, hub, toi), tous hubs.
      get "home", to: "home#show"
      # v2 : « Mes tâches », tous hubs fusionnés (ouvertes, terminées, confiées).
      get "my/tasks", to: "my_tasks#index"
      get "my/tasks/completed", to: "my_tasks#completed"
      get "my/tasks/delegated", to: "my_tasks#delegated"
      # v2 : les gestes de « Mes tâches » de la v1, la création rapide
      # (`QuickTask`), ses choix et ceux de « Déplacer » (`TaskMove`), le déplacement.
      get "my/tasks/choices", to: "my_tasks#choices"
      post "my/tasks", to: "my_tasks#create"
      patch "my/tasks/:id/move", to: "my_tasks#move", constraints: { id: /\d+/ }
      # v2 : « Mes brouillons », tous hubs fusionnés.
      get "my/drafts", to: "my_drafts#index"
      get "agenda", to: "agenda#index"
      # v2 « My Bar »: the bottom personal bar (counts, event pill, days of its Agenda panel).
      get "my/bar", to: "my_bar#show"
      get "agenda/filters", to: "agenda#filters"
      # v2 : la liste des projets, tous hubs (« Mes projets » / « Tous les projets »).
      get "my/projects", to: "my_projects#index"
      # v2 : « Nouveau projet », ce que le formulaire propose dans le hub courant.
      get "my/projects/new", to: "my_projects#new"
      # v2 : « Projets archivés » du hub (désarchiver : PATCH /projects/{id}).
      get "my/project_archives", to: "my_project_archives#index"
      # v2 : les dossiers de projets (la rangée de l'accueil v1, la page d'un dossier).
      get "my/folders", to: "my_folders#index"
      get "my/folders/:id", to: "my_folders#show", constraints: { id: /\d+/ }
      # v2 : l'onglet « Tâches » d'un projet (son todoset), le projet pris dans mes hubs.
      get "my/projects/:project_id/todoset", to: "my_project_todosets#show"
      patch "my/projects/:project_id/todoset", to: "my_project_todosets#update"
      # v2 : le Hill Chart d'un projet (colline, mise à jour, suivi des listes).
      get "my/projects/:project_id/hill_chart", to: "my_project_hill_charts#show"
      post "my/projects/:project_id/hill_chart/updates", to: "my_project_hill_charts#create"
      get "my/projects/:project_id/hill_chart/snapshots/:id", to: "my_project_hill_chart_snapshots#show", constraints: { id: /\d+/ }
      post "my/projects/:project_id/hill_chart/lists/:id/tracking", to: "my_project_hill_charts#track"
      delete "my/projects/:project_id/hill_chart/lists/:id/tracking", to: "my_project_hill_charts#untrack"
      # v2 : « Utiliser un modèle de liste… » dans le todoset d'un projet.
      get "my/projects/:project_id/todolist_templates", to: "my_project_template_copies#index"
      post "my/projects/:project_id/template_copies", to: "my_project_template_copies#create"
      # v2 : l'onglet « Messages » d'un projet, résolu dans le hub du projet.
      get "my/projects/:project_id/messages", to: "my_project_messages#index"
      get "my/projects/:project_id/messages/new", to: "my_project_messages#new"
      post "my/projects/:project_id/messages", to: "my_project_messages#create"
      get "my/projects/:project_id/messages/:id", to: "my_project_messages#show"
      patch "my/projects/:project_id/messages/:id", to: "my_project_messages#update"
      post "my/projects/:project_id/messages/:id/pin", to: "my_project_messages#pin"
      delete "my/projects/:project_id/messages/:id/pin", to: "my_project_messages#unpin"
      # v2: the page of one to-do, and where it can be moved or copied.
      get "my/projects/:project_id/todos/:id", to: "my_project_todos#show"
      get "my/projects/:project_id/retrospectives", to: "my_project_retrospectives#index"
      get "my/projects/:project_id/retrospectives/:id", to: "my_project_retrospectives#show"
      get "my/projects/:project_id/todos/:id/destinations", to: "my_project_todos#destinations"
      # v2: the page of one to-do list.
      get "my/projects/:project_id/todolists/:id", to: "my_project_todolists#show"
      # v2: the card table of a project (v1 card_tables#show, card_columns#show, cards#show).
      get "my/projects/:project_id/card_tables/:id", to: "my_project_card_tables#show"
      get "my/projects/:project_id/card_columns/:id", to: "my_project_card_tables#column"
      post "my/projects/:project_id/card_columns/:id/collapse", to: "my_project_card_tables#collapse"
      get "my/projects/:project_id/cards/:id", to: "my_project_card_tables#card"
      # v2 : Bibliothèque du collectif (hors projet).
      # Tout ce que l'écran fait est ici, et décrit dans l'OpenAPI (OpenapiGenerator::Paths::LibraryAccess) :
      # un agent (MCP) le trouve par `list_operations library`.
      get    "my/library",                              to: "my_library#show"
      get    "my/library/folders",                      to: "my_library#folders"
      post   "my/library/folders",                      to: "my_library#create_folder"
      get    "my/library/folders/:id",                  to: "my_library#folder"
      patch  "my/library/folders/:id",                  to: "my_library#update_folder"
      post   "my/library/folders/:id/archive",          to: "my_library#archive"
      post   "my/library/uploads",                      to: "my_library#create_uploads"
      get    "my/library/uploads/:id",                  to: "my_library#show_upload"
      post   "my/library/uploads/:id/version",          to: "my_library#create_upload_version"
      post   "my/library/uploads/:id/convert_to_pdf",   to: "my_library#convert_upload_to_pdf"
      post   "my/library/cloud_links",                  to: "my_library#create_cloud_link"
      get    "my/library/cloud_links/:id",              to: "my_library#show_cloud_link"
      post   "my/library/documents",                    to: "my_library#create_document"
      get    "my/library/documents/:id",                to: "my_library#show_document"
      patch  "my/library/documents/:id",                to: "my_library#update_document"
      post   "my/library/import",                       to: "my_library#import"
      get    "my/library/search",                       to: "my_library#search"
      get    "my/library/groups",                       to: "my_library#groups"
      patch  "my/library/items/:id",                    to: "my_library#rename_item"
      post   "my/library/move",                         to: "my_library#move"
      post   "my/library/trash",                        to: "my_library#trash"
      get    "my/library/trash",                        to: "my_library#trash_index"
      post   "my/library/restore",                      to: "my_library#restore"
      post   "my/library/purge",                        to: "my_library#purge"
      # v2 : « Tâches » du collectif (hors projet), ouvertes à tous les membres actifs.
      get   "my/hub_tasks/todoset",                  to: "my_hub_tasks#show"
      patch "my/hub_tasks/todoset",                  to: "my_hub_tasks#update"
      get   "my/hub_tasks/academy_activities",       to: "my_hub_tasks#academy_activities"
      get   "my/hub_tasks/todolists/:id",            to: "my_hub_tasks#todolist", constraints: { id: /\d+/ }
      post  "my/hub_tasks/todolists",                to: "my_hub_tasks#create_todolist"
      patch "my/hub_tasks/todolists/:id",            to: "my_hub_tasks#update_todolist", constraints: { id: /\d+/ }
      post  "my/hub_tasks/todolists/:id/files",      to: "my_hub_tasks#add_files", constraints: { id: /\d+/ }
      delete "my/hub_tasks/todolists/:id/files/:file_id", to: "my_hub_tasks#remove_file", constraints: { id: /\d+/, file_id: /\d+/ }
      get   "my/hub_tasks/todos/:id",                to: "my_hub_tasks#todo", constraints: { id: /\d+/ }
      get   "my/hub_tasks/todos/:id/destinations",   to: "my_hub_tasks#destinations", constraints: { id: /\d+/ }
      post  "my/hub_tasks/import",                   to: "my_hub_tasks#import"
      # « Discussions » du collectif, hors projet (voir MyHubMessagesController).
      get    "my/hub_messages",            to: "my_hub_messages#index"
      get    "my/hub_messages/new",        to: "my_hub_messages#new"
      post   "my/hub_messages",            to: "my_hub_messages#create"
      post   "my/hub_messages/import",     to: "my_hub_messages#import"
      get    "my/hub_messages/:id",        to: "my_hub_messages#show", constraints: { id: /\d+/ }
      patch  "my/hub_messages/:id",        to: "my_hub_messages#update", constraints: { id: /\d+/ }
      post   "my/hub_messages/:id/pin",    to: "my_hub_messages#pin", constraints: { id: /\d+/ }
      delete "my/hub_messages/:id/pin",    to: "my_hub_messages#unpin", constraints: { id: /\d+/ }
      # v2: the documents of a project's « Docs & fichiers » vaults.
      get "my/projects/:project_id/documents/new", to: "my_project_documents#new"
      post "my/projects/:project_id/documents", to: "my_project_documents#create"
      get "my/projects/:project_id/documents/:id", to: "my_project_documents#show"
      patch "my/projects/:project_id/documents/:id", to: "my_project_documents#update"
      post "my/projects/:project_id/uploads", to: "my_project_uploads#create"
      get "my/projects/:project_id/uploads/:id", to: "my_project_uploads#show"
      patch "my/projects/:project_id/uploads/:id", to: "my_project_uploads#update"
      post "my/projects/:project_id/uploads/:id/replace", to: "my_project_uploads#replace"
      # v2: the person card (v1 people/:id/card), in the hub of X-Hub-Id.
      get "people/:id/card", to: "person_cards#show"
      # v2: the faces of the current hub (who has an uploaded avatar), read once
      # by the app so every Avatar drawn from a name shows the photo.
      get "people/faces", to: "person_faces#index"
      # v2: a project's « Transferts d'e-mails » and the reader of one forward.
      get "my/projects/:project_id/inboxes/:id", to: "my_project_inboxes#show"
      get "my/projects/:project_id/inbox_forwards/:id", to: "my_project_inboxes#forward"
      # v2: « Ce que X a fait récemment », in the hub of X-Hub-Id.
      get "people/:id/activity", to: "person_activities#show"
      get "my/projects/:project_id/cloud_links/new", to: "my_project_cloud_links#new"
      post "my/projects/:project_id/cloud_links", to: "my_project_cloud_links#create"
      get "my/projects/:project_id/cloud_links/:id", to: "my_project_cloud_links#show"
      patch "my/projects/:project_id/cloud_links/:id", to: "my_project_cloud_links#update"
      post "my/projects/:project_id/folders", to: "my_project_folders#create"
      patch "my/projects/:project_id/folders/:id", to: "my_project_folders#update"
      get "my/projects/:project_id/folders/:id/destinations", to: "my_project_folders#destinations"
      patch "my/projects/:project_id/folders/:id/move", to: "my_project_folders#move"
      # v2 : « Télécharger en zip » sur une sélection du coffre (VaultBulk#download), demande le droit d'écrire (403 read_only_project pour un lecteur).
      post "my/projects/:project_id/vaults/:id/archive", to: "my_project_vault_archives#create"
      # v2 : la page d'accueil d'un projet (en-tête, outils et aperçus, personnes).
      get "my/projects/:project_id/home", to: "my_project_homes#show"
      # v2 : « Les personnes du projet », résolues dans le hub du projet.
      get "my/projects/:project_id/people", to: "my_project_people#show"
      # v2 : la bascule d'accès (invite_only / all_access) de l'écran « Personnes ».
      patch "my/projects/:project_id/people/access", to: "my_project_people#access"
      # v2 : la corbeille et les éléments archivés d'un projet (restaurer : POST /recordings/{id}/restore).
      get "my/projects/:project_id/trash", to: "my_project_trash#trash"
      get "my/projects/:project_id/archived", to: "my_project_trash#archived"
      # v2 : « Réglages du projet », pour ses admins et ceux du hub.
      get "my/projects/:project_id/settings", to: "my_project_settings#show"
      # v2 : l'onglet « Activité » d'un projet, le fil v1 par tranches (curseur).
      get "my/projects/:project_id/activity", to: "my_project_activities#show"
      # v2 : « L'essentiel » d'un projet sur une période (v1 `projects/activity#show`).
      get "my/projects/:project_id/essentials", to: "my_project_essentials#show"
      # v2 : l'onglet « Reporting » d'un projet, en lecture (heures, compta, Academy, temps passé).
      get "my/projects/:project_id/reporting", to: "my_project_reportings#show"
      # v2 : le reporting d'un projet de design (l'argent, puis le temps), en lecture.
      get "my/projects/:project_id/reporting/design", to: "my_project_design_reportings#show"
      get "my/timesheets/report", to: "my_timesheets_reports#show"
      get "my/timesheets/export", to: "my_timesheets_reports#export"
      get "my/timesheets/form", to: "my_timesheets_reports#form"
      get "my/activity", to: "my_activity#show"
      # v2 : le fil d'activité du hub (v1 `activity#feed`), tranches par curseur, filtres projet, personne, texte.
      get "my/hub/activity", to: "my_hub_activities#show"
      # v2 : « L'essentiel » du hub sur une période (v1 `activity#index`).
      get "my/hub/essentials", to: "my_hub_essentials#show"
      # v2 : « Tout », le lanceur de la v1 « La totale » et ses quatre écrans.
      get "my/everything", to: "my_everything#index"
      # Un écran inconnu répond un 404 JSON (le contrôleur), pas la page HTML du routeur.
      get "my/everything/:screen", to: "my_everything#show"
      # v2 : « Mes boosts », ceux qu'on m'a donnés, et l'avis « toutes les 3 h ».
      get "my/boosts", to: "my_boosts#show"
      patch "my/boosts/notifications", to: "my_boosts#notifications"
      # v2 : « Pour toi », les notifications tous hubs.
      get "my/notifications", to: "my_notifications#index"
      # v2 : l'historique des notifications du hub (v1 `/notifications`).
      get "my/notifications/history", to: "my_notifications#history"
      # v2 : la recherche, tous hubs (même portée que l'écran v1, hub par hub).
      get "my/search", to: "my_search#index"
      # v2 : l'écran « Marketplace », tous mes hubs d'adhésion (annonces et « Proposé par Semisto »).
      get "my/marketplace", to: "my_marketplace#index"
      # v2 : une annonce, et publier / corriger / retirer / remettre en ligne la sienne.
      get "my/marketplace/listings/new", to: "my_marketplace_listings#new"
      get "my/marketplace/listings/:id", to: "my_marketplace_listings#show", constraints: { id: /\d+/ }
      get "my/marketplace/listings/:id/edit", to: "my_marketplace_listings#edit", constraints: { id: /\d+/ }
      post "my/marketplace/listings", to: "my_marketplace_listings#create"
      patch "my/marketplace/listings/:id", to: "my_marketplace_listings#update", constraints: { id: /\d+/ }
      patch "my/marketplace/listings/:id/archive", to: "my_marketplace_listings#archive", constraints: { id: /\d+/ }
      patch "my/marketplace/listings/:id/republish", to: "my_marketplace_listings#republish", constraints: { id: /\d+/ }
      # v2 : les échanges (« Je prends », « Mes échanges », accepter, refuser, annuler, « Reçu »).
      # v2 : la modération des annonces (modérateurs et admins du hub).
      get "my/marketplace/review", to: "my_marketplace_review#index"
      patch "my/marketplace/review/:id/approve", to: "my_marketplace_review#approve", constraints: { id: /\d+/ }
      patch "my/marketplace/review/:id/withdraw", to: "my_marketplace_review#withdraw", constraints: { id: /\d+/ }
      get "my/marketplace/exchanges", to: "my_marketplace_orders#index"
      get "my/marketplace/exchanges/:id", to: "my_marketplace_orders#show", constraints: { id: /\d+/ }
      post "my/marketplace/listings/:listing_id/exchanges", to: "my_marketplace_orders#create", constraints: { listing_id: /\d+/ }
      patch "my/marketplace/exchanges/:id/accept", to: "my_marketplace_orders#accept", constraints: { id: /\d+/ }
      patch "my/marketplace/exchanges/:id/refuse", to: "my_marketplace_orders#refuse", constraints: { id: /\d+/ }
      patch "my/marketplace/exchanges/:id/cancel", to: "my_marketplace_orders#cancel", constraints: { id: /\d+/ }
      patch "my/marketplace/exchanges/:id/receive", to: "my_marketplace_orders#receive", constraints: { id: /\d+/ }
      post "my/marketplace/exchanges/:id/pay", to: "my_marketplace_orders#pay", constraints: { id: /\d+/ }
      post "my/notifications/read", to: "my_notifications#read"
      # v2 : les Sondages des Outils d'équipe, la règle de l'écran v1 (tout membre lit ;
      # l'auteur, les admins et la coordination Academy clôturent, rouvrent, suppriment).
      # v2 : la TVA du trimestre d'Administratif (A13), lentille administratio.
      get "my/administration/vat", to: "my_administration_vat#show"
      get "my/administration/vat-registry", to: "my_administration#vat_register" # n° de TVA → VIES + Peppol (fiche client d'une facture)
      get "my/administration/vat/listing", to: "my_administration_vat#listing"
      # v2 : les Volontaires d'Administratif (A19), lentille administratio.
      get "my/administration/volunteers", to: "my_administration_volunteers#index"
      get "my/administration/volunteers/person", to: "my_administration_volunteers#person"
      post "my/administration/volunteers/allowances", to: "my_administration_volunteers#create_flat_rate"
      delete "my/administration/volunteers/allowances/:id", to: "my_administration_volunteers#remove_flat_rate", constraints: { id: /\d+/ }
      # v2 : l'Échéancier d'Administratif (A20), lentille administratio.
      get "my/administration/deadlines", to: "my_administration_schedule#index"
      post "my/administration/deadlines", to: "my_administration_schedule#create"
      patch "my/administration/deadlines/:id", to: "my_administration_schedule#update", constraints: { id: /\d+/ }
      delete "my/administration/deadlines/:id", to: "my_administration_schedule#destroy", constraints: { id: /\d+/ }
      patch "my/administration/vat/records/:kind/:id", to: "my_administration_vat#record", constraints: { kind: /expense|revenue/, id: /\d+/ }
      get "my/tools", to: "my_tools#index"
      get "my/polls", to: "my_polls#index"
      get "my/polls/new", to: "my_polls#new"
      post "my/polls", to: "my_polls#create"
      get "my/polls/:id", to: "my_polls#show", constraints: { id: /\d+/ }
      get "my/polls/:id/edit", to: "my_polls#edit", constraints: { id: /\d+/ }
      patch "my/polls/:id", to: "my_polls#update", constraints: { id: /\d+/ }
      post "my/polls/:id/close", to: "my_polls#close", constraints: { id: /\d+/ }
      post "my/polls/:id/reopen", to: "my_polls#reopen", constraints: { id: /\d+/ }
      delete "my/polls/:id", to: "my_polls#destroy", constraints: { id: /\d+/ }
      # v2 : l'accueil d'Administratif (lentille `administratio`).
      # A24 : les Réglages d'Administratif (structures, catégories, import CODA, journal).
      get "my/administration/structures", to: "my_administration_settings#structures"
      post "my/administration/structures", to: "my_administration_settings#create_structure"
      patch "my/administration/structures/:id", to: "my_administration_settings#edit_structure", constraints: { id: /\d+/ }
      delete "my/administration/structures/:id", to: "my_administration_settings#delete_structure", constraints: { id: /\d+/ }
      get "my/administration/categories", to: "my_administration_settings#categories"
      post "my/administration/categories", to: "my_administration_settings#create_category"
      post "my/administration/categories/attach", to: "my_administration_settings#attach_label"
      patch "my/administration/categories/:id", to: "my_administration_settings#edit_category", constraints: { id: /\d+/ }
      delete "my/administration/categories/:id", to: "my_administration_settings#delete_category", constraints: { id: /\d+/ }
      patch "my/administration/categories/:id/move", to: "my_administration_settings#move_category", constraints: { id: /\d+/ }
      get "my/administration/coda", to: "my_administration_settings#coda"
      post "my/administration/coda", to: "my_administration_settings#run_coda_import"
      post "my/administration/coda/preview", to: "my_administration_settings#coda_preview"
      get "my/administration/coda/:id", to: "my_administration_settings#coda_import", constraints: { id: /\d+/ }
      delete "my/administration/coda/:id", to: "my_administration_settings#coda_undo", constraints: { id: /\d+/ }
      get "my/administration/journal", to: "my_administration_settings#journal"
      get "my/administration/subsidies", to: "my_administration_subsidies#index"
      post "my/administration/subsidies", to: "my_administration_subsidies#create"
      get "my/administration/subsidies/:id", to: "my_administration_subsidies#show", constraints: { id: /\d+/ }
      patch "my/administration/subsidies/:id", to: "my_administration_subsidies#update", constraints: { id: /\d+/ }
      delete "my/administration/subsidies/:id", to: "my_administration_subsidies#destroy", constraints: { id: /\d+/ }
      patch "my/administration/subsidies/:id/field", to: "my_administration_subsidies#field", constraints: { id: /\d+/ }
      post "my/administration/subsidies/:id/records", to: "my_administration_subsidies#link", constraints: { id: /\d+/ }
      delete "my/administration/subsidies/:id/records/:kind/:record_id", to: "my_administration_subsidies#detach",
                                                                       constraints: { id: /\d+/, kind: /installments|expenses/, record_id: /\d+/ }
      get "my/administration/filters/:list", to: "my_administration_filters#show"
      put "my/administration/filters/:list", to: "my_administration_filters#update"
      get "my/administration/home", to: "my_administration#accueil"
      get "my/administration/expenses", to: "my_administration#expenses"
      get "my/administration/expenses/form", to: "my_administration#expense_form"
      post "my/administration/expenses", to: "my_administration#create_expense"
      get "my/administration/expenses/:id", to: "my_administration#expense"
      get "my/administration/mileage", to: "my_administration#mileage"
      get "my/administration/suppliers", to: "my_administration#suppliers"
      get "my/administration/suppliers/by-name", to: "my_administration#supplier_by_name"
      get "my/administration/suppliers/:id", to: "my_administration#supplier", constraints: { id: /\d+/ }
      patch "my/administration/suppliers/:id", to: "my_administration#edit_supplier", constraints: { id: /\d+/ }
      patch "my/administration/expenses/:id", to: "my_administration#edit_expense"
      delete "my/administration/expenses/:id", to: "my_administration#delete_expense"
      patch "my/administration/expenses/:id/field", to: "my_administration#expense_field"
      delete "my/administration/expenses/:id/receipts/:attachment_id", to: "my_administration#remove_receipt"
      # v2 (A11) : les factures d'achat Peppol à traiter.
      get "my/administration/peppol", to: "my_administration_peppol#show"
      post "my/administration/peppol/fetch", to: "my_administration_peppol#record"
      get "my/administration/peppol/:id", to: "my_administration_peppol#record_sheet", constraints: { id: /\d+/ }
      post "my/administration/peppol/:id/create", to: "my_administration_peppol#create", constraints: { id: /\d+/ }
      post "my/administration/peppol/:id/attach", to: "my_administration_peppol#attach", constraints: { id: /\d+/ }
      post "my/administration/peppol/:id/dismiss", to: "my_administration_peppol#dismiss", constraints: { id: /\d+/ }
      post "my/administration/peppol/:id/restore", to: "my_administration_peppol#put_back", constraints: { id: /\d+/ }
      get "my/administration/revenues", to: "my_administration_revenues#index"
      get "my/administration/revenues/form", to: "my_administration_revenues#form"
      post "my/administration/revenues", to: "my_administration_revenues#create"
      get "my/administration/revenues/:id", to: "my_administration_revenues#show"
      patch "my/administration/revenues/:id", to: "my_administration_revenues#update"
      delete "my/administration/revenues/:id", to: "my_administration_revenues#destroy"
      patch "my/administration/revenues/:id/field", to: "my_administration_revenues#field"
      delete "my/administration/revenues/:id/receipts/:attachment_id", to: "my_administration_revenues#remove_receipt"
      get "my/administration/transactions", to: "my_administration_transactions#index"
      get "my/administration/reconciliation", to: "my_administration_reconciliation#show"
      get "my/administration/transactions/:id", to: "my_administration_transactions#show"
      # v2 (A15) : le Comptoir, ses produits et ses ventes.
      get "my/administration/products", to: "my_administration_products#index"
      post "my/administration/products", to: "my_administration_products#create"
      patch "my/administration/products/:id", to: "my_administration_products#update"
      delete "my/administration/products/:id", to: "my_administration_products#destroy"
      patch "my/administration/products/:id/field", to: "my_administration_products#field"
      # v2 : les factures de vente (tableau, fiche, brouillon, gestes d'argent) et le
      # message des factures envoyées par e-mail. Mêmes gestes que l'écran v1.
      get "my/administration/invoices", to: "my_administration_invoices#index"
      get "my/administration/invoices/form", to: "my_administration_invoices#form"
      get "my/administration/invoices/deposits", to: "my_administration_invoices#advances"
      get "my/administration/invoices/buyers/:id", to: "my_administration_invoices#purchaser", constraints: { id: /\d+/ }
      post "my/administration/invoices", to: "my_administration_invoices#create"
      get "my/administration/invoices/:id", to: "my_administration_invoices#show", constraints: { id: /\d+/ }
      patch "my/administration/invoices/:id", to: "my_administration_invoices#update", constraints: { id: /\d+/ }
      delete "my/administration/invoices/:id", to: "my_administration_invoices#destroy", constraints: { id: /\d+/ }
      patch "my/administration/invoices/:id/field", to: "my_administration_invoices#field", constraints: { id: /\d+/ }
      post "my/administration/invoices/:id/issue", to: "my_administration_invoices#issue", constraints: { id: /\d+/ }
      post "my/administration/invoices/:id/send", to: "my_administration_invoices#deliver", constraints: { id: /\d+/ }
      post "my/administration/invoices/:id/mark-sent", to: "my_administration_invoices#mark_sent", constraints: { id: /\d+/ }
      post "my/administration/invoices/:id/unmark-sent", to: "my_administration_invoices#unmark_sent", constraints: { id: /\d+/ }
      post "my/administration/invoices/:id/refresh-delivery", to: "my_administration_invoices#refresh_delivery", constraints: { id: /\d+/ }
      post "my/administration/invoices/:id/credit-note", to: "my_administration_invoices#credit_note", constraints: { id: /\d+/ }
      post "my/administration/invoices/:id/duplicate", to: "my_administration_invoices#duplicate", constraints: { id: /\d+/ }
      get "my/administration/invoice-templates", to: "my_administration_invoice_templates#index"
      get "my/administration/invoice-templates/template", to: "my_administration_invoice_templates#show"
      post "my/administration/invoice-templates/preview", to: "my_administration_invoice_templates#text_preview"
      put "my/administration/invoice-templates", to: "my_administration_invoice_templates#upsert"
      delete "my/administration/invoice-templates", to: "my_administration_invoice_templates#destroy"
      get "my/administration/sales", to: "my_administration_sales#index"
      get "my/administration/sales/form", to: "my_administration_sales#form"
      post "my/administration/sales", to: "my_administration_sales#create"
      get "my/administration/sales/:id", to: "my_administration_sales#show"
      patch "my/administration/sales/:id", to: "my_administration_sales#update"
      delete "my/administration/sales/:id", to: "my_administration_sales#destroy"
      patch "my/administration/sales/:id/field", to: "my_administration_sales#field"
      get "my/administration/members", to: "my_administration_members#index"
      get "my/administration/members/contacts", to: "my_administration_members_bulk#contacts"
      get "my/administration/members/fee-scale", to: "my_administration_members_bulk#fee_scale"
      get "my/administration/members/:id", to: "my_administration_members#show", constraints: { id: /\d+/ }
      patch "my/administration/members/:id/field", to: "my_administration_members#field", constraints: { id: /\d+/ }
      post "my/administration/members/:id/addresses", to: "my_administration_members#add_address", constraints: { id: /\d+/ }
      delete "my/administration/members/:id/addresses/:email_id", to: "my_administration_members#remove_address", constraints: { id: /\d+/, email_id: /\d+/ }
      post "my/administration/members/:id/addresses/:email_id/resend", to: "my_administration_members#resend_address", constraints: { id: /\d+/, email_id: /\d+/ }
      patch "my/administration/members/:id/addresses/:email_id/primary", to: "my_administration_members#main_address", constraints: { id: /\d+/, email_id: /\d+/ }
      # v2 (C5) : les Réglages du hub, Personnes et Groupes (admins du hub).
      get "my/hub/settings/people", to: "my_hub_admin_settings#people"
      get "my/hub/settings/groups", to: "my_hub_admin_settings#groups"
      get "my/hub/settings/poles", to: "my_hub_admin_settings#poles"
      get "my/hub/settings/tools", to: "my_hub_admin_settings#tools"
      get "my/hub/settings/message-categories", to: "my_hub_admin_settings#categories_messages"
      get "my/hub/settings/finance-categories", to: "my_hub_admin_settings#financial_categories"
      get "my/hub/settings/meeting-types", to: "my_hub_admin_settings#meeting_types"
      get "my/hub/settings/projects", to: "my_hub_admin_settings#projects"
      get "my/hub/settings/templates", to: "my_hub_admin_settings#templates"
      get "my/hub/settings/list-templates", to: "my_hub_admin_settings#list_templates"
      get "my/hub/settings/semos-outlets", to: "my_hub_admin_settings#semos_outlets"
      get "my/hub/settings/marketplace", to: "my_hub_admin_settings#marketplace"
      get "my/hub/settings/notebooks", to: "my_hub_admin_settings#notebooks"
      get "my/hub/settings/notebook-team", to: "my_hub_admin_settings#notebook_team"
      get "my/hub/settings/notebook-requests", to: "my_hub_admin_settings#notebook_requests"
      post "my/hub/settings/people/:id/lenses", to: "my_hub_admin_settings#grant_lens", constraints: { id: /\d+/ }
      delete "my/hub/settings/people/:id/lenses/:lens", to: "my_hub_admin_settings#remove_lens", constraints: { id: /\d+/ }
      put "my/hub/settings/people/:id/avatar", to: "my_hub_admin_settings#avatar", constraints: { id: /\d+/ }
      post "my/hub/settings/people/:id/login-link", to: "my_hub_admin_settings#sign_in_link", constraints: { id: /\d+/ }
      # C0 : le modèle d'accès v2 (niveau Projets d'une personne, rôle dans un projet).
      patch "my/hub/settings/people/:id/projects_access", to: "my_hub_admin_settings#update_projects_access", constraints: { id: /\d+/ }
      patch "my/hub/settings/projects/:project_id/members/:user_id/role", to: "my_hub_admin_settings#update_project_role",
                                                                         constraints: { project_id: /\d+/, user_id: /\d+/ }
      # v2 (C7) : les réglages simples et les intégrations du hub (admins du hub).
      get "my/hub/settings/overview", to: "my_hub_settings#overview"
      get "my/hub/settings/simple", to: "my_hub_settings#simple"
      get "my/hub/settings/mailboxes", to: "my_hub_settings#mailboxes"
      get "my/hub/settings/terranova", to: "my_hub_settings#terranova"
      get "my/hub/settings/nova", to: "my_hub_settings#nova"
      get "my/hub/settings/nova_usage", to: "my_hub_settings#nova_usage"
      # v2 : le tableau de bord Adminland (v1 `/adminland`), admins du hub.
      get "my/hub/settings/adminland", to: "my_hub_settings#adminland"
      get "my/hub/settings/api_tokens", to: "my_hub_settings#api_tokens"
      delete "my/hub/settings/api_tokens/:id", to: "my_hub_settings#revoke_api_token", constraints: { id: /\d+/ }
      get "my/hub/settings/reassign", to: "my_hub_settings#reassign"
      post "my/hub/settings/reassign", to: "my_hub_settings#apply_reassignment"
      # v2 (C9) : Réglages du hub › Données (exports, corbeille, journal des e-mails).
      get "my/hub/settings/exports", to: "my_hub_data#exports"
      post "my/hub/settings/exports", to: "my_hub_data#start_export"
      get "my/hub/settings/exports/:id", to: "my_hub_data#show_export", constraints: { id: /\d+/ }
      post "my/hub/settings/exports/:id/download_link", to: "my_hub_data#download_link", constraints: { id: /\d+/ }
      get "my/hub/settings/exports/:id/archive", to: "my_hub_data#archive", constraints: { id: /\d+/ }
      get "my/hub/settings/trash", to: "my_hub_data#trash"
      get "my/hub/settings/emails", to: "my_hub_data#emails"
      get "my/administration/assemblies", to: "my_administration_governance#assemblies"
      get "my/administration/governance", to: "my_administration_governance#governance"
      post "my/administration/governance/ubo", to: "my_administration_governance#confirm_ubo"
      # Les listes cherchées (client, fournisseur, projet) des Dépenses et des Recettes.
      get "my/administration/contacts", to: "my_administration_choices#contacts"
      get "my/administration/budget_lines", to: "my_administration_choices#budget_lines"
      post "my/administration/contacts", to: "my_administration_choices#create_contact"
      get "my/administration/allocation_targets", to: "my_administration_choices#allocation_targets"
      put "my/administration/allocation_targets/:map_id", to: "my_administration_choices#link_map", constraints: { map_id: /\d+/ }
      get "my/administration/projects", to: "my_administration_choices#projects"
      # v2 (A7) : la Caisse d'une structure, son solde et ses mouvements.
      get "my/administration/cash", to: "my_administration#cash_register"
      # v2 (A21) : les exercices d'une structure, leur clôture, leurs comptes annuels.
      get "my/administration/fiscal-years", to: "my_administration_fiscal_years#show"
      get "my/administration/fiscal-years/:id", to: "my_administration_fiscal_years#record_sheet", constraints: { id: /\d+/ }
      post "my/administration/fiscal-years/:id/close", to: "my_administration_fiscal_years#close", constraints: { id: /\d+/ }
      post "my/administration/fiscal-years/:id/reopen", to: "my_administration_fiscal_years#reopen", constraints: { id: /\d+/ }
      patch "my/administration/fiscal-years/:id/annex", to: "my_administration_fiscal_years#annex", constraints: { id: /\d+/ }
      patch "my/administration/fiscal-years/:id/approval", to: "my_administration_fiscal_years#approval", constraints: { id: /\d+/ }
      # v2 (A22) : le budget annuel d'une structure et ses lignes.
      # v2 (F1b) : la lentille Finances en React, en lecture (scope financio).
      get "my/finances/overview", to: "my_finances#overview"
      get "my/finances/treasury", to: "my_finances#treasury"
      get "my/finances/ledger", to: "my_finances#ledger"
      get "my/finances/records", to: "my_finances#records"
      get "my/finances/poles", to: "my_finances#poles"
      get "my/finances/semos", to: "my_finances#semos"
      get "my/finances/decide", to: "my_finances#decide"
      get "my/finances/unit_costs", to: "my_finances#unit_costs"
      get "my/finances/mileage", to: "my_finances#mileage"
      get "my/finances/method", to: "my_finances#method_page"
      get "my/finances/planned_expense_form", to: "my_finances#planned_expense_form"
      get "my/administration/budget", to: "my_administration_budget#show"
      post "my/administration/budget", to: "my_administration_budget#create"
      patch "my/administration/budget/lines/:id", to: "my_administration_budget#edit_row", constraints: { id: /\d+/ }
      delete "my/administration/budget/lines/:id", to: "my_administration_budget#remove_row", constraints: { id: /\d+/ }
      patch "my/administration/budget/:id", to: "my_administration_budget#notes", constraints: { id: /\d+/ }
      patch "my/administration/budget/:id/approval", to: "my_administration_budget#approve", constraints: { id: /\d+/ }
      delete "my/administration/budget/:id/approval", to: "my_administration_budget#remove_approval", constraints: { id: /\d+/ }
      post "my/administration/budget/:id/lines", to: "my_administration_budget#add_row", constraints: { id: /\d+/ }
      patch "my/administration/columns/:table", to: "my_administration#columns"
      delete "my/administration/columns/:table", to: "my_administration#columns"
      # 2026-12-23, the Mail space: the shared mailboxes of the hub (scope `mail`).
      get  "mail", to: "mail#show"
      post "mail/sync", to: "mail#sync"
      post "mail/batch", to: "mail_batches#create"
      post "mail/personal-mailbox/authorization", to: "mail_personal_mailboxes#authorization"
      delete "mail/personal-mailbox", to: "mail_personal_mailboxes#destroy"
      get   "mail/signature", to: "mail_signatures#show"
      patch "mail/signature", to: "mail_signatures#update"
      get  "mail/recipients", to: "mail#recipients"
      get  "mail/senders", to: "mail#senders"
      get  "mail/correspondent", to: "mail_contacts#show"
      get  "mail/messages/:id/contact-draft", to: "mail_contacts#draft"
      post "mail/contacts", to: "mail_contacts#create"
      get  "mail/task-places", to: "mail_tasks#places"
      get  "mail/task-people", to: "mail_tasks#people"
      post "mail/conversations/:id/tasks", to: "mail_tasks#create"
      get  "mail/filing-places", to: "mail_filings#places"
      post "mail/attachments/:id/file", to: "mail_filings#create"
      post "mail/contacts/:id/emails", to: "mail_contacts#add_email"
      get  "mail/mailboxes/:mailbox_id/templates", to: "mail_templates#index"
      post "mail/mailboxes/:mailbox_id/templates", to: "mail_templates#create"
      patch  "mail/templates/:id", to: "mail_templates#update"
      delete "mail/templates/:id", to: "mail_templates#destroy"
      get  "mail/messages/:id", to: "mail_messages#show"
      post "mail/messages/:id/files", to: "mail_messages#files"
      get  "mail/attachments/:id", to: "mail_attachments#show"
      post "mail/invitations/:id/answer", to: "mail_invitations#answer"
      scope "mail" do
        resources :mail_conversations, path: "conversations", only: %i[index show update] do
          member do
            put    :read
            delete :read, action: :unread
            put    :presence
            delete :presence, action: :leave
            post   :comments, to: "mail_comments#create"
            post   :bookmark, to: "mail_bookmarks#create"
            delete :bookmark, to: "mail_bookmarks#destroy"
            post   :transfer, to: "mail_transfers#create"
            post   :bin, to: "mail_bins#create"
            delete :bin, to: "mail_bins#destroy"
            post   "nova-draft", to: "mail_nova_drafts#create"
            delete "nova-draft", to: "mail_nova_drafts#destroy"
            get    :newsletter, to: "mail_newsletters#preview"
            post   :newsletter, to: "mail_newsletters#create"
          end
        end
        resources :mail_newsletters, path: "newsletters", only: %i[index destroy] do
          post :unsubscribe, on: :member
        end
        resources :mail_comments, path: "comments", only: %i[update destroy]
        resources :mail_reviews, path: "reviews", only: %i[show create destroy] do
          member do
            put  :seen
            post :ask, action: :ask_again
            post :approve
            post "take-back", action: :take_back
          end
        end
        resources :mail_drafts, path: "drafts", only: %i[index show create update destroy] do
          post :restore, on: :member
        end
        post "reviews/:review_id/comments", to: "mail_comments#create"
        resources :mail_deliveries, path: "deliveries", only: %i[create destroy] do
          post :retry, on: :member
        end
      end
      # v2 : la liste de la lentille Contacts (lentille `contacto`) et son export CSV.
      get "my/contacts", to: "my_contacts#index"
      get "my/contacts/export", to: "my_contacts#export"
      # C2 : la fiche, le formulaire, créer, modifier, supprimer, commenter.
      get "my/contacts/new", to: "my_contacts#new"
      get "my/contacts/vat", to: "my_contacts#vat"
      post "my/contacts", to: "my_contacts#create"
      get "my/contacts/:id", to: "my_contacts#show", constraints: { id: /\d+/ }
      get "my/contacts/:id/edit", to: "my_contacts#edit", constraints: { id: /\d+/ }
      patch "my/contacts/:id", to: "my_contacts#update", constraints: { id: /\d+/ }
      delete "my/contacts/:id", to: "my_contacts#destroy", constraints: { id: /\d+/ }
      delete "my/contacts/:id/emails/:email_id", to: "my_contacts#remove_email", constraints: { id: /\d+/, email_id: /\d+/ }
      post "my/contacts/:id/comments", to: "my_contacts#comment", constraints: { id: /\d+/ }
      post "my/contacts/:id/logo/search", to: "my_contacts#search_logo", constraints: { id: /\d+/ }
      put "my/contacts/:id/logo", to: "my_contacts#update_logo", constraints: { id: /\d+/ }
      delete "my/contacts/:id/logo", to: "my_contacts#remove_logo", constraints: { id: /\d+/ }
      post "my/contacts/:id/bookmark", to: "my_contacts#bookmark", constraints: { id: /\d+/ }
      delete "my/contacts/:id/bookmark", to: "my_contacts#unbookmark", constraints: { id: /\d+/ }
      # v2 (C3) : les doublons et la fusion de contacts.
      get "my/contacts/suggestions", to: "my_contact_suggestions#index"
      post "my/contacts/suggestions/refresh", to: "my_contact_suggestions#refresh"
      post "my/contacts/suggestions/accept", to: "my_contact_suggestions#accept"
      post "my/contacts/suggestions/dismiss", to: "my_contact_suggestions#dismiss"
      get "my/contacts/duplicates", to: "my_contacts#duplicates"
      get "my/contacts/merge", to: "my_contacts#comparison"
      post "my/contacts/merge", to: "my_contacts#merge_records"
      # v2 (C4) : l'onglet Accès de la fiche (admins du hub, personnes seulement).
      get "my/contact-lists", to: "my_contact_lists#index"
      post "my/contact-lists", to: "my_contact_lists#create"
      get "my/contact-lists/:id", to: "my_contact_lists#show", constraints: { id: /\d+/ }
      patch "my/contact-lists/:id", to: "my_contact_lists#update", constraints: { id: /\d+/ }
      delete "my/contact-lists/:id", to: "my_contact_lists#destroy", constraints: { id: /\d+/ }
      post "my/contact-lists/:id/entries", to: "my_contact_lists#add_entry", constraints: { id: /\d+/ }
      patch "my/contact-lists/:id/entries/:entry_id", to: "my_contact_lists#update_entry", constraints: { id: /\d+/, entry_id: /\d+/ }
      delete "my/contact-lists/:id/entries/:entry_id", to: "my_contact_lists#remove_entry", constraints: { id: /\d+/, entry_id: /\d+/ }
      post "my/contact-requests/:id/propose", to: "my_contact_lists#propose", constraints: { id: /\d+/ }
      get "my/contact-requests", to: "my_contact_requests#index"
      get "my/contact-requests/follow-ups", to: "my_contact_requests#follow_ups"
      get "my/contact-requests/dashboard", to: "my_contact_requests#dashboard"
      post "my/contact-requests", to: "my_contact_requests#create"
      get "my/contact-requests/:id", to: "my_contact_requests#show", constraints: { id: /\d+/ }
      patch "my/contact-requests/:id", to: "my_contact_requests#update", constraints: { id: /\d+/ }
      post "my/contact-requests/:id/interest", to: "my_contact_requests#interest", constraints: { id: /\d+/ }
      post "my/contact-requests/:id/take", to: "my_contact_requests#take", constraints: { id: /\d+/ }
      post "my/contact-requests/:id/follow-up", to: "my_contact_requests#follow_up", constraints: { id: /\d+/ }
      post "my/contact-requests/:id/postpone", to: "my_contact_requests#postpone", constraints: { id: /\d+/ }
      get "my/contacts/:id/relationship", to: "my_contact_relationships#show", constraints: { id: /\d+/ }
      get "my/contacts/:id/nova-summary", to: "my_contact_relationships#nova_summary", constraints: { id: /\d+/ }
      post "my/contacts/:id/nova-summary", to: "my_contact_relationships#ask_nova_summary", constraints: { id: /\d+/ }
      post "my/contacts/:id/interactions", to: "my_contact_relationships#create_interaction", constraints: { id: /\d+/ }
      patch "my/contacts/:id/interactions/:interaction_id", to: "my_contact_relationships#update_interaction", constraints: { id: /\d+/, interaction_id: /\d+/ }
      delete "my/contacts/:id/interactions/:interaction_id", to: "my_contact_relationships#destroy_interaction", constraints: { id: /\d+/, interaction_id: /\d+/ }
      patch "my/contacts/:id/referent", to: "my_contact_relationships#referent", constraints: { id: /\d+/ }
      patch "my/contacts/:id/organisations/:organisation_id", to: "my_contact_relationships#organisation_role", constraints: { id: /\d+/, organisation_id: /\d+/ }
      get "my/contacts/task-places", to: "my_contact_relationships#places"
      get "my/contacts/task-people", to: "my_contact_relationships#people"
      post "my/contacts/:id/tasks", to: "my_contact_relationships#create_task", constraints: { id: /\d+/ }
      post "my/contacts/:id/tasks/:task_id/done", to: "my_contact_relationships#complete_task", constraints: { id: /\d+/, task_id: /\d+/ }
      get "my/contacts/:id/access", to: "my_contact_access#show", constraints: { id: /\d+/ }
      post "my/contacts/:id/access/hub", to: "my_contact_access#enable", constraints: { id: /\d+/ }
      post "my/contacts/:id/access/projects", to: "my_contact_access#add_project", constraints: { id: /\d+/ }
      delete "my/contacts/:id/access/projects/:project_id", to: "my_contact_access#remove_project", constraints: { id: /\d+/, project_id: /\d+/ }
      post "my/contacts/:id/access/impersonation", to: "my_contact_access#impersonation", constraints: { id: /\d+/ }
      # v2 : l'accueil « Activités » de l'Academy (lentille `academio`).
      get "my/academy/activities", to: "my_academy#activities"
      # v2 : « Idées » et « Réglages › Codes promo » de l'Academy (lentille `academio`).
      get "my/academy/ideas", to: "my_academy_ideas#index"
      get "my/academy/ideas/sorting", to: "my_academy_ideas#sorting"
      get "my/academy/ideas/:id", to: "my_academy_ideas#show", constraints: { id: /\d+/ }
      get "my/academy/ideas/:id/interest", to: "my_academy_ideas#interest", constraints: { id: /\d+/ }
      get "my/academy/promo-codes", to: "my_academy_promo_codes#index"
      # 2026-12-09 : v2 : « Bons-cadeaux » de l'Academy (lentille `academio`).
      get "my/academy/gift-vouchers", to: "my_academy_gift_vouchers#index"
      get "my/academy/promo-codes/new", to: "my_academy_promo_codes#new_item"
      get "my/academy/promo-codes/:id", to: "my_academy_promo_codes#show", constraints: { id: /\d+/ }
      # v2 : « Ajouter une activité », le formulaire d'une nouvelle session.
      get "my/academy/sessions/new", to: "my_academy_news_item#show"
      post "my/academy/sessions/new", to: "my_academy_news_item#create"
      # v2 : les « Types d'activité » de l'Academy (catalogue, fiche, workflow), lentille `academio`.
      get "my/academy/types", to: "my_academy_types#index"
      get "my/academy/types/new", to: "my_academy_types#new"
      get "my/academy/types/:id", to: "my_academy_types#show"
      get "my/academy/types/:id/workflow", to: "my_academy_types#workflow"
      get "my/academy/types/:id/sessions", to: "my_academy_types#sessions"
      # v2 : le modèle de coûts d'un type (le calculateur de `academio/types/:id/edit`).
      get "my/academy/types/:id/costs", to: "my_academy_types#costs"
      # v2 : l'onglet « Annuaire » de l'Academy (lentille `academio`) :
      # participant·es, formateur·rices, lieux et Réseau Academy.
      get "my/academy/directory/participants", to: "my_academy_directory#participants"
      get "my/academy/directory/trainers", to: "my_academy_directory#trainers"
      get "my/academy/directory/venues", to: "my_academy_venues#index"
      get "my/academy/directory/venues/new", to: "my_academy_venues#new"
      get "my/academy/directory/venues/geocode", to: "my_academy_venues#geocode"
      get "my/academy/directory/venues/:id", to: "my_academy_venues#show", constraints: { id: /\d+/ }
      get "my/academy/directory/network", to: "my_academy_directory#network"
      post "my/academy/directory/network/:id/add", to: "my_academy_directory#add_to_network"
      # v2 : la fiche d'un contact vue depuis l'Academy, sa création et ses commentaires.
      get "my/academy/contacts/new", to: "my_academy_contacts#new"
      get "my/academy/contacts/vat", to: "my_academy_contacts#vat"
      post "my/academy/contacts", to: "my_academy_contacts#create"
      get "my/academy/contacts/:id", to: "my_academy_contacts#show", constraints: { id: /\d+/ }
      get "my/academy/contacts/:id/edit", to: "my_academy_contacts#edit", constraints: { id: /\d+/ }
      patch "my/academy/contacts/:id", to: "my_academy_contacts#update", constraints: { id: /\d+/ }
      post "my/academy/contacts/:id/comments", to: "my_academy_contacts#comment", constraints: { id: /\d+/ }
      post "my/academy/contacts/:id/bookmark", to: "my_academy_contacts#bookmark", constraints: { id: /\d+/ }
      delete "my/academy/contacts/:id/bookmark", to: "my_academy_contacts#unbookmark", constraints: { id: /\d+/ }
      # v2 : les présences d'une session (la matrice) et son Jour J.
      get "my/academy/sessions/:id/attendance", to: "my_academy_attendances#show"
      get "my/academy/sessions/:id/day-of", to: "my_academy_attendances#day_of"
      get "my/academy/sessions/:id/settings", to: "my_academy_settings#show"
      # v2 : le prix d'une session et ses autres tarifs (section « Prix » des réglages v1).
      get "my/academy/sessions/:id/pricing", to: "my_academy_price#show"
      get "my/academy/sessions/:id/overview", to: "my_academy_sessions#preview"
      get "my/academy/sessions/:id/finances", to: "my_academy_sessions#finances"
      get "my/academy/sessions/:id/budget", to: "my_academy_sessions#budget"
      get "my/academy/sessions/:id/program", to: "my_academy_sessions#program"
      # Weekly Academy 2026-12-16 — le parcours d'inscription (Plausible + inscriptions).
      get "my/academy/sessions/:id/funnel", to: "my_academy_sessions#funnel"
      get "my/academy/sessions/:id/documents", to: "my_academy_session_documents#show"
      post "my/academy/sessions/:id/documents", to: "my_academy_session_documents#create"
      get "my/academy/sessions/:id/answers", to: "my_academy_session_answers#show"
      get "my/academy/sessions/:id/feedbacks", to: "my_academy_session_feedbacks#show"
      post "my/academy/sessions/:id/feedbacks", to: "my_academy_session_feedbacks#create"
      get "my/meetings/:id", to: "my_meetings#show", constraints: { id: /\d+/ }
      get "my/meetings/:id/meet_presence", to: "my_meetings#meet_presence", constraints: { id: /\d+/ }
      get  "my/meetings/:id/contacts", to: "my_meeting_contacts#index", constraints: { id: /\d+/ }
      post "my/meetings/:id/contacts/:contact_id/attach", to: "my_meeting_contacts#attach", constraints: { id: /\d+/, contact_id: /\d+/ }
      # v2 : le menu de la fiche d'événement (v1 `schedule_entries/_menu` et `shared/_recording_management`) :
      # les projets où l'événement peut aller et le déplacement.
      get   "my/meetings/:id/move_targets",    to: "my_meetings#move_targets",    constraints: { id: /\d+/ }
      patch "my/meetings/:id/move",            to: "my_meetings#move",            constraints: { id: /\d+/ }
      # v2 : ce que lit le composer d'événement (`/app/events/new`, `/app/events/:id/edit`).
      get "my/events/new", to: "my_events#new"
      get "my/events/:id/edit", to: "my_events#edit", constraints: { id: /\d+/ }
      # v2 : les inscriptions publiques d'un événement, côté équipe (`/app/events/:id/registrations`).
      get "my/events/:id/registrations", to: "my_event_registrations#show", constraints: { id: /\d+/ }
      get "my/events/:id/registrations/export", to: "my_event_registrations#export", constraints: { id: /\d+/ }
      post "my/events/:id/registrations/thank", to: "my_event_registrations#thank", constraints: { id: /\d+/ }
      patch "my/events/:id/registrations/:registration_id/attendance", to: "my_event_registrations#attendance", constraints: { id: /\d+/, registration_id: /\d+/ }
      delete "my/events/:id/registrations/:registration_id", to: "my_event_registrations#destroy", constraints: { id: /\d+/, registration_id: /\d+/ }
      post "my/events/:id/registration_form", to: "my_event_registrations#open_form", constraints: { id: /\d+/ }
      patch "my/events/:id/registration_form", to: "my_event_registrations#toggle", constraints: { id: /\d+/ }
      # v2 : l'éditeur du formulaire d'inscription publique (`/app/events/:id/registration-form`).
      get "my/events/:id/registration_form/editor", to: "my_event_registration_forms#show", constraints: { id: /\d+/ }
      patch "my/events/:id/registration_form/editor", to: "my_event_registration_forms#update", constraints: { id: /\d+/ }
      get "my/academy/sessions/:id/tasks", to: "my_academy_session_tasks#show"
      post "my/academy/sessions/:id/tasks", to: "my_academy_session_tasks#create"
      post "my/academy/sessions/:id/tasks/seed", to: "my_academy_session_tasks#seed"
      get "my/academy/sessions/:id/registrations/:registration_id", to: "my_academy_sessions#registration", constraints: { registration_id: /\d+/ }
      # v2 : la liste d'un outil Participants posé sur un projet qui n'est pas une session Academy, et la fiche d'une inscription.
      get "my/participant_lists/:id", to: "my_participant_lists#show", constraints: { id: /\d+/ }
      get "my/participant_lists/:id/registrations/:registration_id", to: "my_participant_lists#registration", constraints: { id: /\d+/, registration_id: /\d+/ }
      get "my/academy/sessions/:id/classes/new", to: "my_academy_sessions#new_class_session"
      get "my/academy/sessions/:id/classes/:class_session_id", to: "my_academy_sessions#class_session", constraints: { class_session_id: /\d+/ }
      # v2 : l'onglet « Workflow » d'une session Academy.
      get "my/academy/sessions/:id/workflow", to: "my_academy_workflows#show"
      # v2 : l'onglet « E-mails » d'une session, et un e-mail écrit aux participant·es.
      get "my/academy/sessions/:id/emails", to: "my_academy_emails#show"
      get "my/academy/sessions/:id/messages/new", to: "my_academy_emails#compose"
      get "my/academy/sessions/:id/messages/:message_id", to: "my_academy_emails#message", constraints: { message_id: /\d+/ }
      # v2 : l'onglet Reporting de l'Academy (Finances, Remplissage), en lecture.
      get "my/academy/reporting/finances", to: "my_academy_reporting#finances"
      get "my/academy/reporting/occupancy", to: "my_academy_reporting#filling"
      get "my/academy/reporting/channels", to: "my_academy_reporting#channels"
      get "my/academy/reporting/traffic_sources", to: "my_academy_reporting#traffic_sources"
      # v2 : la page d'une session Academy, onglet « Inscrit·es » (garde de l'outil Formation).
      get "my/academy/sessions/:id", to: "my_academy_sessions#show"
      # v2 : les onglets « Tâches » et « Documents », et Réglages › Lieux, de l'Academy.
      get "my/academy/tasks", to: "my_academy_tasks#index"
      post "my/academy/tasks", to: "my_academy_tasks#create"
      post "my/academy/tasks/lists", to: "my_academy_tasks#create_list"
      get "my/academy/documents", to: "my_academy_documents#show"
      post "my/academy/documents/trainers_folder", to: "my_academy_documents#trainers_folder"
      get "my/academy/settings/locations", to: "my_academy_locations#index"
      get "my/academy/settings/locations/:id", to: "my_academy_locations#show", constraints: { id: /\d+/ }
      # v2 : Semisto Experience de l'Academy (calendrier, page d'une date), lentille `academio`.
      get "my/academy/experience", to: "my_academy_experience#index"
      get "my/academy/experience/trainers", to: "my_academy_experience#trainers"
      get "my/academy/experience/convention", to: "my_academy_experience#agreement"
      get "my/academy/experience/share-rules", to: "my_academy_experience#breakdown"
      get "my/academy/experience/messages", to: "my_academy_experience#messages"
      get "my/academy/experience/messages/:id", to: "my_academy_experience#thread", constraints: { id: /\d+/ }
      post "my/academy/experience/messages/:id/replies", to: "my_academy_experience#answer", constraints: { id: /\d+/ }
      get "my/academy/experience/:id", to: "my_academy_experience#show", constraints: { id: /\d+/ }
      # v2 : la Messagerie (colonne, salons et messages directs du hub courant).
      get "my/messaging", to: "my_messaging#index"
      # The discussions of the hub's maps in Semisto Terranova.
      get "my/messaging/maps", to: "my_messaging_maps#index"
      # Each has two sides: its team's, and « Avec le client ».
      { "my/messaging/maps/:id" => "team", "my/messaging/maps/:id/client" => "client" }.each do |map, side|
        message = { id: /\d+/, message_id: /\d+/ }
        scope defaults: { side: side } do
          get "#{map}/messages", to: "my_messaging_maps#messages", constraints: { id: /\d+/ }
          post "#{map}/messages", to: "my_messaging_maps#write", constraints: { id: /\d+/ }
          patch "#{map}/messages/:message_id", to: "my_messaging_maps#edit", constraints: message
          delete "#{map}/messages/:message_id", to: "my_messaging_maps#destroy", constraints: message
          match "#{map}/messages/:message_id/applause", to: "my_messaging_maps#applaud", via: %i[post delete], constraints: message
          post "#{map}/read", to: "my_messaging_maps#read", constraints: { id: /\d+/ }
          put "#{map}/level", to: "my_messaging_maps#level", constraints: { id: /\d+/ }
          get "#{map}/messages/:message_id/:kind", to: "my_messaging_maps#file", constraints: { **message, kind: /voice|photo|document/ }
        end
      end
      # v2 : « À lire » de l'accueil des projets (pings et salons non lus), dans le hub de X-Hub-Id.
      get "my/reading-queue", to: "my_reading_queue#show"
      get "my/messaging/channels/:id", to: "my_messaging#room"
      post "my/messaging/channels/:id/messages", to: "my_messaging#write_channel"
      post "my/messaging/channels/:id/read", to: "my_messaging#read_channel"
      get "my/messaging/pings/:id", to: "my_messaging#ping"
      post "my/messaging/pings/:id/messages", to: "my_messaging#write_ping"
      post "my/messaging/pings/:id/read", to: "my_messaging#read_ping"
      get "my/messaging/channels/:id/mentionables", to: "my_messaging#channel_mentionables"
      get "my/messaging/channels/:id/members", to: "my_messaging#channel_members"
      get "my/messaging/pings/:id/mentionables", to: "my_messaging#ping_mentionables"
      get "my/messaging/threads", to: "my_messaging#threads"
      get "my/messaging/channels/:id/threads/:thread", to: "my_messaging#channel_thread"
      post "my/messaging/channels/:id/threads/:thread/read", to: "my_messaging#read_channel_thread"
      get "my/messaging/pings/:id/threads/:thread", to: "my_messaging#ping_thread"
      # v2 : gérer ses conversations (PR5) : les personnes à qui écrire, ouvrir un
      # message direct, la sourdine, la présence « en ligne ».
      get "my/messaging/people", to: "my_messaging#people"
      post "my/messaging/pings", to: "my_messaging#open_ping"
      post "my/messaging/channels/:id/mute", to: "my_messaging#mute_channel"
      delete "my/messaging/channels/:id/mute", to: "my_messaging#reactivate_channel"
      post "my/messaging/pings/:id/mute", to: "my_messaging#mute_ping"
      delete "my/messaging/pings/:id/mute", to: "my_messaging#reactivate_ping"
      # 2026-12-23 : mes favoris (canaux et messages directs), en haut de la colonne.
      post "my/messaging/channels/:id/favorite", to: "my_messaging#favorite_channel"
      delete "my/messaging/channels/:id/favorite", to: "my_messaging#remove_channel_favorite"
      post "my/messaging/pings/:id/favorite", to: "my_messaging#favorite_ping"
      delete "my/messaging/pings/:id/favorite", to: "my_messaging#remove_ping_favorite"
      post "my/messaging/presence", to: "my_messaging#presence"
      post "my/messaging/channels/:id/typing", to: "my_messaging#writes_channel"
      post "my/messaging/pings/:id/typing", to: "my_messaging#writes_ping"
      get "my/messaging/channel_projects", to: "my_messaging#projects_for_channel"
      post "my/messaging/channels", to: "my_messaging#create_channel"
      patch "my/messaging/channels/:id/name", to: "my_messaging#rename_channel"
      delete "my/messaging/channels/:id", to: "my_messaging#delete_channel"
      get "my/messaging/channels/:id/search", to: "my_messaging#find_channel"
      get "my/messaging/pings/:id/search", to: "my_messaging#find_ping"
      get "my/messaging/pings/:id/files", to: "my_messaging#ping_files"
      post "my/messaging/pings/:id/threads/:thread/read", to: "my_messaging#read_ping_thread"
      # 2026-10-29 — la marketplace des membres, en lecture : les annonces du
      # hub, et MES échanges. Les gestes restent dans My Semisto.
      resources :marketplace_listings, path: "marketplace/listings", only: %i[index show]
      # 2026-11-03 — les missions des Food Forest Heroes ; 2026-11-04, étape 10
      # (ISC-1611) : les gestes de l'écran, avec les mêmes gardes.
      resources :missions, only: %i[index show create update] do
        member do
          post :interest
          delete :interest, action: :withdraw_interest
          post :updates, action: :create_update
          post :vote
          delete :vote, action: :unvote
          post :thanks, action: :thank
          post :complete
          post :accept
          post :decline
        end
      end
      get "my/heroes", to: "heroes#show"
      patch "my/heroes/positioning", to: "heroes#positioning"
      resources :marketplace_orders, path: "my/marketplace/orders", only: %i[index show]
      # 2026-10-27 — les rappels personnels de « Mes tâches » (le post-it à soi).
      resources :personal_reminders, path: "my/reminders", only: %i[index show create update destroy] do
        # 2026-10-28 — ranger un rappel dans une liste : il y devient une to-do.
        post :move, on: :member
      end
      # 2026-11-04 — « Garder de côté » un message de la Messagerie.
      resources :saved_messages, path: "my/saved_messages", only: %i[index show create update destroy] do
        post :task, on: :member
      end
      resources :notifications, only: [ :index ] do
        member { post :read }
        collection do
          post :read_all
          # ISC-408 — le « Shhh… » global (ISC-197), même bascule que l'écran.
          post :silence
          delete :silence, action: :unsilence
        end
      end
      # ISC-39 — les rapports de travail, miroir des écrans /reports.
      scope :reports, controller: :reports do
        get :overview
        get :timesheets
        get :upcoming
        get :overdue
        get :unassigned
        get :assignments
        get :people
        get :throughput
        get :lineup
        get :finance
        get :hilltop
      end
      # #344 — les projets sont la colonne vertébrale : sans eux, aucun recording ne
      # se compose. Index/show/create seulement (pas d'update/archivage par l'API).
      # L'outillage se posait à la création et jamais après : un projet importé
      # sans To-dos ne pouvait plus en recevoir que par l'écran. Installation
      # seulement — éteindre ou réagencer reste un geste d'écran.
      resources :projects, only: [ :index, :show, :create, :update ] do
        resources :tools, only: [ :create ], module: :projects
        # ISC-395 — qui participe au projet : lister, ajouter, retirer.
        resources :people, only: [ :index, :create, :destroy ]
        # #1021 (ISC-863) — LIER / DÉLIER un groupe du hub (mandat API-first :
        # tout geste de l'app existe à l'API). `:id` = id du GROUPE, comme pour
        # `people` où `:id` est l'id de l'utilisateur.
        resources :groups, only: [ :index, :create, :destroy ], module: :projects
        # #1159 — LES GESTES DU TRIAGE DESIGN. Ils existaient comme contrôleurs
        # Projecto (l. 267-282) sans aucune porte API : poser la prochaine étape
        # ou classer une demande depuis Slack demandait un navigateur. Mêmes
        # formes qu'à l'écran — ressources SINGULIÈRES pour la veille et le
        # classement (un projet a au plus une veille et au plus une issue).
        resources :phase_transitions, only: [ :create ], module: :projects
        resources :holders, only: [ :create, :destroy ], module: :projects
        resource :design_hold, only: [ :create, :destroy ], controller: "projects/design_holds"
        resource :design_outcome, only: [ :create, :destroy ], controller: "projects/design_outcomes"
      end
      resources :interface_grants, only: [ :index, :create, :destroy ] # ISC-202
      resources :members, only: [ :index, :show, :create ] # ISC-207
      resources :member_enrollments, only: [ :index, :create, :destroy ] # ISC-207
      resources :registrations, only: [ :create ]
      resources :checkouts, only: [ :create ]
      post "stripe/webhook", to: "stripe_webhooks#create"
      # Semisto Terranova, server to server: a message on a map of a linked team.
      post "terranova/alerts", to: "terranova_alerts#create"
      # ISC-237/238 — API réseau superadmin : cross-hub, scope `network` requis, hors
      # isolation par hub. CRUD hubs + stats agrégées (jamais le contenu, ISC-241).
      resources :hubs, only: %i[index show create update destroy], module: :network
      # ISC-621 : les savoirs et dépôts GLOBAUX de Nova (`/app/network/nova`),
      # superadmin ; les écritures sont des gestes d'écran.
      scope "network", module: :network, as: :network do
        resources :nova_skills, only: %i[index create update destroy]
        resources :nova_skill_repos, only: %i[create destroy]
      end
      # v2 : « Prendre l'identité d'un utilisateur » dans l'app (v1 /network/impersonations) :
      # le journal, la recherche et le démarrage, superadmin + scope `network`.
      namespace :network do
        resources :impersonations, only: %i[index create] do
          # Espace Membre d'un membre non actif (aucune adhésion d'équipe).
          post :member_portal, on: :collection
        end
        # v2 : « Fusionner des personnes » (v1 /adminland/people_merges), superadmin,
        # geste d'écran, refusé en prise d'identité.
        resources :people_merges, only: %i[index create]
      end
      # La sortie et le repli du bandeau, HORS garde superadmin comme en v1 : la
      # personne impersonée doit pouvoir sortir depuis n'importe quel écran.
      resource :impersonation, only: :destroy
      patch "impersonation/banner", to: "impersonations#banner", as: :impersonation_banner
      # v2 : « Changer de hub » (v1 `POST /hubs/:id/switch`) : le hub de la session, que lisent les écrans d'un hub.
      put "my/current_hub", to: "my_current_hub#update"
      # Phase 7 — catalogue botanique GLOBAL (Planto), lecture ouverte. Hors
      # isolation par hub (donnée globale). `species` est incomptable → chemins
      # /plant/species et /plant/species/:id.
      # Écriture réservée au scope `planto` (ISC-225) ; PAS de destroy — le
      # référentiel global ne se supprime pas par l'API.
      namespace :plant do
        # Annexes d'une fiche (noms communs, photos, liens/sources, notes) : ce sont
        # elles qui rendent le catalogue gérable à distance. `target_kind` et `kind`
        # sont résolus contre des listes closes côté contrôleur.
        get    ":target_kind/:target_id/:kind",     to: "annexes#index",   as: :annexes,
               constraints: { target_kind: /genera|species|varieties/, kind: /common_names|photos|references|notes/ }
        post   ":target_kind/:target_id/:kind",     to: "annexes#create",
               constraints: { target_kind: /genera|species|varieties/, kind: /common_names|photos|references|notes/ }
        patch  "annexes/:kind/:id",                 to: "annexes#update",  as: :annex
        delete "annexes/:kind/:id",                 to: "annexes#destroy"

        resources :genera, only: %i[index show create update destroy]
        resources :species, only: %i[index show create update destroy]
        resources :varieties, only: %i[index show create update destroy]
      end
      # Nurserio (pépinière) — surface dédiée, hub-scopée, scope `nurserio`. Les lots
      # de stock ne sont pas des recordables (registre ISC-224) ; sites et contenants
      # sont des référentiels en lecture seule (rattachement des lots).
      namespace :nurserio do
        resources :stock_batches, only: %i[index show create update]
        # ISC-439 — la commande ferme enfin sa boucle par l'API. Les transitions
        # appellent les méthodes du modèle (légalité + stock), jamais un statut nu.
        resources :orders, only: %i[index show create] do
          member do
            post :process, action: :process_order
            post :ready
            post :pickup
            post :cancel
          end
        end
        resources :sites, only: %i[index]
        resources :containers, only: %i[index]
      end
      # Administratio (finances) — surface dédiée, hub-scopée, scope `administratio`.
      # Les modèles financiers ne sont pas des recordables (registre ISC-224).
      namespace :administratio do
        resources :expenses, only: %i[index show create update]
        # Mandat autonomie (2026-07-22) : recettes + rapprochement à l'API.
        resources :revenues, only: %i[index show create update]
        # 2026-10-27 — factures de vente émises dans Administratif (mêmes gestes que l'écran).
        resources :sales_invoices, only: %i[index show create update destroy] do
          get :advances, on: :collection # 2026-12-02 : acomptes déductibles d'un client
          post :issue, on: :member
          post :deliver, on: :member
          post :mark_sent, on: :member # 2026-11-27 — envoyée hors My Semisto
          post :unmark_sent, on: :member
          post :refresh_delivery, on: :member
          post :credit_note, on: :member
          post :duplicate, on: :member # 2026-11-27 — brouillon neuf pré-rempli
        end
        # 2026-10-29 — le message des factures envoyées par e-mail (structure / pôle).
        get    "invoice_email_templates", to: "invoice_email_templates#index"
        put    "invoice_email_templates", to: "invoice_email_templates#upsert"
        delete "invoice_email_templates", to: "invoice_email_templates#destroy"
        # 2026-10-20 — factures de vente Billit à traiter (mêmes gestes que l'écran).
        resources :billit_invoices, only: %i[index show] do
          member do
            post :convert
            post :attach
            post :ignore
          end
        end
        resources :structures, only: %i[index]
        resources :transactions, only: %i[index show] do
          member do
            post   :reconcile
            delete :reconcile, action: :unreconcile
            post   :ignore
            post   :restore
          end
        end
        # #372 — notes de frais kilométriques : lecture ici ; les gestes (approuver,
        # refuser, payer, retirer) sont dans config/routes/api_administratio.rb.
        resources :mileage_claims, only: %i[index show]
      end
    end
  end

  # Authenticated app home = projects grid (Basecamp-style).
  root "projects#index"

  # Refonte, étape 8 — l'adresse unique (`Adresse`). Les liens de l'ancien site
  # dédié du portail (my.semisto.org/academy, /auth/verify?token=… dans un mail
  # déjà envoyé) mènent à la même page sous « /my », requête comprise. Posée en
  # DERNIER : une vraie route de l'app qui partage un préfixe (le lien public
  # des formateurs /experience/:token) passe toujours avant.
  get "/:former(/*remaining)", format: false,
      constraints: { former: Regexp.union(Address::FORMER_PORTAL_PATHS) },
      to: redirect { |params, request|
        path = [ "/my", params[:former], params[:remaining] ].compact.join("/")
        request.query_string.present? ? "#{path}?#{request.query_string}" : path
      }
end
