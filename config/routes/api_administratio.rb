# Parité interface ↔ API — domaine « administratio ». Tiré dans `namespace :api / :v1`
# par `draw(:api_administratio)` (config/routes.rb).
#
# Ce fichier est tiré AVANT la surface Administratio historique (plus bas dans
# config/routes.rb) : les ressources déclarées des deux côtés s'additionnent
# (index/show/create/update là-bas, le reste ici), le routeur ne voit qu'une API.

# Administratio (finances) — mêmes gestes que les écrans, scope `administratio`.
namespace :administratio do
  # Pièces : suppression + retrait d'UN justificatif (#389).
  resources :expenses, only: %i[destroy] do
    delete "documents/:attachment_id", action: :remove_document, on: :member, as: :document
  end
  resources :revenues, only: %i[destroy] do
    delete "documents/:attachment_id", action: :remove_document, on: :member, as: :document
  end
  # Administratif › Caisse (A7) : la caisse d'une structure, son solde et les
  # mouvements de l'exercice. La saisie passe par `transactions`.
  resource :cash_register, only: %i[show], controller: "cash", path: "cash"
  # Administratif › Fournisseurs (A8) : le répertoire sans pagination, la fiche
  # du panneau (un contact, ou un nom tapé) et l'édition en ligne d'un champ.
  resources :suppliers, only: %i[index show] do
    get :by_name, on: :collection, path: "by-name"
    patch :field, on: :member
  end
  # Administratif › Rapprochement (A6) : la file et ses propositions notées,
  # les vues écartés et rapprochés, la recherche d'une autre pièce. Les
  # gestes restent sous transactions/:id/…
  resource :reconciliation, only: %i[show], controller: "reconciliation" do
    get :search
    get :registrations
  end
  # Audit comptable 2026-10-20 — le journal des pièces, en lecture seule.
  resources :finance_audit_events, only: %i[index show], path: "journal"
  # Audit comptable 2026-10-20 (priorités 2 et 3) — exercices, clôture et
  # réouverture ; l'annexe (PATCH) et les comptes annuels en PDF.
  resources :fiscal_years, only: %i[index show update], path: "fiscal-years" do
    member do
      post :close
      post :reopen
      get  :comptes, action: :accounts, path: "accounts"
    end
  end
  # Grand livre : saisie manuelle + payer/encaisser et rapprocher en un geste.
  resources :transactions, only: %i[create update destroy] do
    member do
      post :reconcile_km
      post :reconcile_registration, action: :reconcile_registration
      post :reconcile_registrations
      # A5 — une cellule du tableau des Mouvements (édition en ligne v1).
      patch :field
      # Rapprochement « parfait » (2026-10-20) : les propositions notées de l'écran.
      get :propositions, action: :proposals, path: "proposals"
    end
  end
  resources :structures, only: %i[create update destroy]
  # Audit comptable (priorité 6) — le budget annuel par structure et ses lignes.
  resources :budgets, only: %i[index show create update destroy] do
    member do
      post :prefill
      post :approve
      post :withdraw_approval
    end
    resources :lines, controller: "budget_lines", only: %i[create]
  end
  resources :budget_lines, only: %i[index update destroy]
  # Priorité 6 (partie 2) — les subsides et leurs pièces reliées.
  resources :subsidies, only: %i[index show create update destroy], path: "subsidies" do
    member do
      post :link
      post :unlink
    end
  end
  # 2026-10-29 — l'échéancier administratif (à faire / fait / sans objet).
  resources :deadlines, only: %i[index create update destroy]
  # Priorité 8 — la liste nominative annuelle des défraiements (barème légal).
  resources :volunteers, only: %i[index]
  resources :volunteer_allowances, only: %i[index show create destroy]
  # Priorité 7 — l'import des extraits CODA (dry_run = aperçu ; DELETE = défaire).
  resources :coda_imports, only: %i[index show create destroy]
  # 2026-10-22 — catégories de dépenses et recettes (renommer/supprimer déplacent les pièces).
  resources :finance_categories, only: %i[index create update destroy], path: "categories" do
    patch :move, on: :member
    post  :merge, on: :collection
  end
  # Gouvernance (priorité 4) — mandats au CA, registre des membres en PDF.
  resources :board_mandates, only: %i[index create update destroy], path: "mandates"
  get "governance/registry", to: "governance#register", as: :governance_registre
  # TVA (priorité 5) — la déclaration du trimestre, son fichier Intervat, les
  # dépôts inscrits.
  get "vat", to: "vat#show", as: :vat
  get "vat/intervat", to: "vat#intervat", as: :vat_intervat
  get "vat/listing", to: "vat#listing", as: :vat_listing
  get "vat/listing/xml", to: "vat#listing_xml", as: :vat_listing_xml
  resources :vat_declarations, only: %i[index create update destroy], path: "vat-declarations"
  resources :vat_adjustments, only: %i[index create destroy], path: "vat-adjustments" # 2026-10-22 — grilles 61/62
  # #372 — décision (admin du hub, sauf sa propre note) et paiement (admin) ;
  # retrait par l'auteur tant que la note est à valider.
  resources :mileage_claims, only: %i[update destroy] do
    member do
      post :approve
      post :reject
      post :mark_paid
      # A12 — UNE cellule du tableau v1 (période, trajet, kilomètres).
      patch :field
    end
  end
  # Epic #355 — membres de l'ASBL (`:id` = adhésion) et envois en masse.
  resources :members, only: %i[create] do
    member do
      patch :change_type
      post  :create_user_account
      patch :mark_fee_paid
      post  :send_fee_reminder
      patch :update_registry
    end
    collection do
      post :promote_contacts
      post :fee_campaign
      post :conversion_value_emails
      post :conversion_invitations
    end
  end
  resources :membership_fee_rates, only: %i[create destroy]
  resources :general_assemblies, only: %i[create update destroy] do
    delete "documents/:document_id", action: :purge_document, on: :member, as: :document
  end
  resources :full_member_requests, only: [], path: "full-member-requests", controller: "full_member_requests" do
    member do
      patch :accept
      patch :decline
    end
  end
  # Comptoir (8.3b).
  resources :products, only: %i[index create update destroy]
  resources :sales, only: %i[index show create update destroy]
end

# Financio — « signaler une dépense prévue » (ISC-1546), scope `financio`.
namespace :financio do
  resources :planned_expenses, only: %i[create destroy]
end

# Adminland — « Merge people » (#549), admin du hub.
namespace :adminland do
  resources :people_merges, only: %i[index create]
end
