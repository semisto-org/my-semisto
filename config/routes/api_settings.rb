# Parité interface ↔ API — domaine « reglages ». Tiré dans `namespace :api / :v1`
# par `draw(:api_settings)` (config/routes.rb).
#
# Les Paramètres du hub, Mon compte, Planto (relecture de Nova) et la relance
# d'une transcription : chaque route appelle la MÊME
# méthode de modèle que l'écran correspondant, derrière la même garde (admins du
# hub pour `/hub_settings`, grant `planto` pour Planto).

# ── Paramètres du hub — admins du hub, scope `projecto` ───────────────────────
#
# Ce qui n'est PAS ici, et pourquoi : le lien de connexion d'une personne et les
# jetons API (des portes d'authentification), l'avatar d'un membre (envoi de
# fichier), la mise à la corbeille d'un modèle de projet (la corbeille d'un
# PROJET reste un geste d'écran — cf. `Api::V1::ProjectsController`), les
# exports du hub (leur seul produit est une archive à télécharger), et les
# grants d'interface, déjà couverts par `/interface_grants`.
#
# 2026-12 (C5) : l'écran v2 des Réglages du hub ajoute, sous `my/hub/settings`
# (config/routes.rb), l'avatar posé par un admin, les lentilles par adhésion et
# le lien de connexion, ce dernier réservé à la session de l'écran.
namespace :hub_settings do
  get    "/",                   to: "settings#show", as: :root
  patch  "locale",              to: "settings#locale"
  patch  "finances",            to: "settings#finances"
  patch  "fiscality",           to: "settings#fiscality"
  patch  "google_calendar",     to: "settings#google_calendar"
  patch  "welcome_screen",      to: "settings#welcome_screen"
  put    "message_categories",  to: "settings#message_categories"
  delete "message_categories",  to: "settings#reset_message_categories"

  get   "tools",              to: "tools#index"
  patch "tools/:kind",        to: "tools#update", as: :tool
  patch "tools/:kind/toggle", to: "tools#toggle", as: :toggle_tool

  # 2026-12-23, the Mail space: the shared mailboxes (screen only).
  post "mailboxes/authorization", to: "mailboxes#authorization"
  resources :mailboxes, only: %i[update destroy] do
    member do
      post :confirm
      post :disconnect
    end
  end

  # Its team in Semisto Terranova (screen only).
  resource :terranova_link, only: %i[create destroy]

  resources :people, only: %i[index create destroy] do
    member do
      patch  :role
      delete :avatar, action: :remove_avatar
    end
  end
  resources :invitation_assignments, only: %i[create]
  get  "reassignments/preview", to: "reassignments#preview"
  post "reassignments",         to: "reassignments#create"

  resources :groups, only: %i[index create update destroy] do
    member do
      post   "members",          action: :add_members
      delete "members/:user_id", action: :remove_member
    end
  end
  resources :poles, only: %i[create update] do
    # 2026-10-07 — la règle de contribution du pôle au pot commun.
    resources :contribution_rules, only: %i[create destroy], controller: "pole_contribution_rules"
  end
  resources :finance_categories, only: %i[index create update]
  # Semos, phase 7 (ISC-1607) — les débouchés des pôles et leurs bons. L'achat
  # reste dans My Semisto (session du membre, confirmation explicite).
  resources :semos_outlets, only: %i[index create update] do
    collection { post :seed_ratified }
  end
  resources :semos_redemptions, only: %i[index] do
    member do
      patch :honor
      patch :cancel
    end
  end
  # C8: the members' marketplace: moderators and the monthly reward cap.
  resource :marketplace, only: %i[show update], controller: "marketplace"

  # C6 (partie B) : les gestes de « Projets du hub » (v1 /hub_settings/projects).
  resources :projects, only: %i[update] do
    member do
      post :archive
      post :unarchive
    end
  end
  resources :templates, only: %i[index show create update destroy] do
    member do
      post :duplicate
      post :archive
      post :restore
    end
  end
  resources :todolist_templates, only: %i[index create update destroy]
  # v2 : les Congés scolaires du hub, en périodes (comme `/hub_settings/school_holidays`).
  resources :school_holidays, only: %i[index create destroy]

  get  "email_deliveries",           to: "email_deliveries#index"
  get  "trash/projects",             to: "trash#projects"
  post "trash/projects/:id/restore", to: "trash#restore_project", as: :restore_trashed_project

  resources :nova_skills, only: %i[index create update destroy] do
    member do
      patch :toggle
      patch :approve
    end
  end
  resources :nova_skill_repos, only: %i[index create destroy]
  # 2026-10-23 — les carnets (PDF des membres), lus dans My Semisto. Le PDF
  # arrive par `/direct_uploads` (son `signed_id`).
  resources :notebooks, only: %i[index show create update destroy], path: "notebooks" do
    member do
      patch :publish
      patch :unpublish
      patch :decline
      patch :step
    end
  end
  # L'équipe éditoriale des carnets (relecteurs, graphiste).
  resource :notebook_team, only: %i[show update], controller: "notebook_team", path: "notebook_team"
  # Phase 2 — les sujets demandés par les membres, et leurs votes.
  resources :notebook_requests, only: %i[index show destroy], path: "notebook_requests" do
    member do
      patch :fulfill
      patch :close
      patch :reopen
    end
  end
end

# ── Mon compte — la personne du jeton, et elle seule ─────────────────────────
#
# Ni mot de passe, ni jetons, ni adresse e-mail : changer l'adresse d'un compte
# par jeton suffirait à en prendre la main (le lien de réinitialisation part à
# la nouvelle adresse). L'avatar ne se DÉPOSE pas ici (fichier) ; il se retire.
scope "account", controller: "account", as: :account do
  get    "/",                  action: :show
  patch  "/",                  action: :update
  patch  "language",           action: :language
  patch  "preferences",        action: :preferences
  patch  "notifications",      action: :notifications
  patch  "daily_digest",       action: :daily_digest
  patch  "weekly_tasks_email", action: :weekly_tasks_email
  patch  "away",               action: :away
  delete "away",               action: :clear_away
  patch  "background_tint",    action: :background_tint
  delete "avatar",             action: :remove_avatar
end

# « Mon compte » v2 : les notifications push de CE navigateur (écran seulement).
scope "account", controller: "push_devices", as: :account_push do
  get    "push",                       action: :show
  post   "push_subscriptions",         action: :create
  delete "push_subscriptions",         action: :destroy
  post   "push_subscriptions/test",    action: :test
end

# « Mon compte » v2 : les portes d'accès au compte, à l'écran seulement et
# jamais sous impersonation (voir `AccountSecurityController`).
scope "account", controller: "account_security", as: :account_security do
  patch  "password",            action: :password
  patch  "email",               action: :email
  post   "avatar",              action: :avatar
  post   "emails",              action: :add_email
  delete "emails/:id",          action: :remove_email,  as: :secondary_email
  post   "emails/:id/resend",   action: :resend_email,  as: :resend_secondary_email
  post   "emails/:id/primary",  action: :primary_email, as: :primary_secondary_email
  get    "api_tokens",          action: :api_tokens
  post   "api_tokens",          action: :create_api_token
  delete "api_tokens/:id",      action: :revoke_api_token, as: :api_token
end

# ── Planto — la relecture de Nova (grant `planto` pour écrire) ───────────────
namespace :plant do
  get  "suggestions",                  to: "suggestions#index"
  post "suggestions/accept_confident", to: "suggestions#accept_confident"
  post "suggestions/:id/accept",       to: "suggestions#accept", as: :accept_suggestion
  post "suggestions/:id/reject",       to: "suggestions#reject", as: :reject_suggestion
  post "documentations",               to: "documentations#create"
  post "documentation_batches",        to: "documentation_batches#create"
end

# ── Relancer la transcription d'un fichier (ISC-1299) ─────────────────────────
post "uploads/:upload_id/transcript/retry", to: "uploads/transcripts#follow_up", as: :relance_upload_transcript
