# Parité interface ↔ API — domaine « academy ». Tiré dans `namespace :api / :v1`
# par `draw(:api_academy)` (config/routes.rb).
#
# Deux portes, deux gardes — celles de l'écran :
#   • les RÉFÉRENTIELS du hub (types, lieux, congés, carnet d'idées) vivent dans
#     la lentille Academio : scope `academio`, comme `::Academio::*Controller` ;
#   • les gestes de l'OUTIL « Formation » d'un projet (tarifs, inscriptions,
#     paiements, packs, présences, documents, réglages) vivent dans Projecto,
#     sans grant (ISC-838) : scope `projecto` + appartenance au projet.
# Ce qui existait déjà n'est pas rouvert : `/recordings` (corbeille, retours de
# séance), `/payments` (créer, marquer payé, rembourser),
# `/academio/registration_packs` (sélection d'un pack).

namespace :academio do
  resources :types, only: %i[create update destroy] do
    # 2026-10-28 — le workflow du type : étapes → tâches, emails, événements.
    get "workflow", to: "workflows#show"
    post "workflow/seed", to: "workflows#seed"
    post "workflow/copy", to: "workflows#copy"
    post "workflow/steps", to: "workflows#create_step"
    patch "workflow/steps/:id", to: "workflows#update_step"
    delete "workflow/steps/:id", to: "workflows#destroy_step"
    # 2026-12-02 — v2 : monter ou descendre une étape dans sa phase, et qui tient
    # chaque rôle par défaut (jumeaux de WorkflowStepsController#move et
    # WorkflowsController#roles).
    patch "workflow/steps/:id/move", to: "workflows#move_step"
    patch "workflow/roles", to: "workflows#roles"
    # 2026-11-04 — le modèle de coûts du type (calcul du prix des sessions).
    get "cost_model", to: "cost_models#show"
    patch "cost_model", to: "cost_models#update"
  end
  resources :locations, only: %i[create update destroy] do
    post :photos, on: :member, action: :add_photo
  end
  # Des PÉRIODES, comme l'écran : POST pose une plage, DELETE retire la période
  # entière dont ce jour fait partie.
  resources :holidays, only: %i[index create destroy]
  # 2026-10-07 — les codes promo des inscriptions publiques.
  resources :promo_codes, only: %i[index create update destroy]
  # 2026-10-07 — Semisto Experience : les créneaux ouverts aux formateurs.
  resources :experience_slots, only: %i[index create update destroy] do
    post :second_saturdays, on: :collection
  end
  resources :experience_trainers, only: %i[index create] do
    member do
      post :send_invitation
      post :regenerate_link
    end
  end
  resources :experience_agreements, only: %i[index create]
  resources :experience_share_rules, only: %i[index create]
  resources :experience_proposals, only: %i[index update] do
    member do
      post :select
      post :decline
      post :cancel
    end
  end
  resources :ideas, only: %i[index create update destroy] do
    member do
      post :promote
      # The card of an idea: put it in progress, gather its duplicates, create a session.
      post :start
      post :merge
      post :sessions, action: :create_session
      # « Ça te tenterait ? »: open, correct, close or reopen the public question.
      put :interest_test, action: :write_interest_test
    end
  end
  # 2026-10-22 — les sondages (dates ou réponses libres) et leurs réponses.
  resources :polls, only: %i[index show create update destroy] do
    member do
      post :close
      post :reopen
    end
  end
end

# `:participant_list_id` et `:id` sont des ids de RECORDING.
resources :participant_lists, only: [] do
  resources :participant_categories, only: %i[create], controller: "participant_lists/participant_categories"
  resources :participants, only: %i[create], controller: "participant_lists/participants"
  resources :training_packs, only: %i[create update destroy], controller: "participant_lists/training_packs" do
    # 2026-12-02, v2 : la sélection d'un pack par un participant (jumeau de l'écran).
    post :selections, on: :member, action: :add_selection
    delete "selections/:registration_pack_id", on: :member, action: :remove_selection
  end
  resources :documents, only: %i[update], controller: "participant_lists/documents"
  # 2026-10-24 — les emails écrits aux participant·es (depuis formations@).
  resources :messages, only: %i[index show create], controller: "participant_lists/messages" do
    post :retry, on: :member
  end
  # v2 : clôturer le bilan de la formation (fige la contribution) ou le rouvrir.
  resource :finance_closing, only: %i[create destroy], controller: "participant_lists/finance_closings"
  resource :attendance, only: [], controller: "participant_lists/attendances" do
    post :toggle
  end
  # 2026-10-28 — le workflow de la session : échéances datées, lancer, publier,
  # rôles, gestes sur une échéance.
  resource :workflow, only: %i[show], controller: "participant_lists/workflows" do
    post :start
    post :publish
    patch :roles
    post "runs/:run_id/deliver", action: :deliver
    post "runs/:run_id/skip", action: :skip
    post "runs/:run_id/restore", action: :restore
    patch "runs/:run_id/shift", action: :shift
  end
end

# 2026-12-02, v2 : supprimer un autre tarif, avec la raison du refus (jumeau de l'écran).
resources :participant_categories, only: %i[update destroy]

resources :participants, only: %i[update] do
  resource :contact, only: %i[update], controller: "participants/contact"
  resource :payment_plan, only: %i[create destroy], controller: "participants/payment_plans" do
    post :deliver
    resources :installments, only: [], controller: "participants/payment_installments" do
      member do
        post :mark_paid
        post :unmark_paid
      end
    end
  end
  member do
    post :create_payment
    post :send_payment_link
    post :remind_deposit
    post :resend_confirmation
    post :refund_payment # v2 : rembourser un paiement encaissé, depuis la fiche (Payment#refund!)
    post :catch_up_messages # 2026-10-24 — rattrapage des emails écrits aux participant·es
  end
end

resources :projects, only: [] do
  resource :training, only: %i[update], controller: "projects/trainings" do
    post :apply_template
    # « Supprimer la session » : admins du hub, sans inscrit·e (jumeau de l'écran).
    patch :trash
    # 2026-11-04 — le calcul du prix de la session (jumeau de l'écran).
    resource :price_estimate, only: %i[show update destroy], controller: "projects/price_estimates" do
      post :apply
    end
  end
  # 2026-12-24 : the planned costs of a session, from its « Budget » tab.
  resources :budget_lines, only: %i[create update destroy], controller: "projects/budget_lines"
  # 2026-12-30 : the programme of a session, from its « Déroulement » tab.
  resources :program_items, only: %i[create update destroy], controller: "projects/program_items"
  patch "program", to: "projects/program_items#share"
  post "program/move_day", to: "projects/program_items#move_day"
end
