# Administratif façon Stripe, PR 1 (Michael, 2026-10-20 : « sa propre barre ») —
# LA BARRE PROPRE À ADMINISTRATIF. Dans la section, elle remplace la barre de My
# Semisto (`cadre/_barre`) : un espace de travail à part, comme le Stripe
# Dashboard, avec un lien « Retour à My Semisto ». Les 13 pastilles de
# `administratio/_nav` y deviennent cinq groupes.
module AdministratioBarreHelper
  Entree = Data.define(:key, :chemin, :icone, :controleurs, :badge)
  Groupe = Data.define(:key, :entrees)

  # La section est-elle rendue dans sa propre coquille ?
  def administratio_coquille?
    Current.interface.to_s == "administratio" && Current.user.present?
  end

  # Le choix de structure voyage d'écran en écran par le lien : aucune
  # persistance, et l'écran qui l'ignore la transmet quand même au suivant.
  def administratio_barre_params
    id = params[:structure_id].presence
    id ? { structure_id: id } : {}
  end

  # v2 : l'accueil est refait en React (`/app/administration`) ; la structure suit.
  def administratio_barre_accueil
    query = administratio_barre_params.to_query.presence
    entree(:overview, [ "/app/administration", query ].compact.join("?"), "bar-chart", %w[overview home])
  end

  def administratio_barre_groupes
    p = administratio_barre_params
    [
      Groupe.new(:argent, [
        entree(:transactions,   administratio_transactions_path(p),   "layers",  %w[transactions]),
        entree(:reconciliation, administratio_reconciliation_path(p), "link",    %w[reconciliation], administratio_badge(:rapprocher)),
        entree(:caisse,         administratio_caisse_path(p),         "package", %w[caisse])
      ]),
      Groupe.new(:pieces, [
        entree(:expenses,       administratio_expenses_path(p),       "file-text", %w[expenses], administratio_badge(:a_payer)),
        entree(:revenues,       administratio_revenues_path(p),       "arrow-right", %w[revenues]),
        entree(:sales_invoices, administratio_sales_invoices_path,    "send", %w[sales_invoices]),
        entree(:suppliers,      administratio_fournisseurs_path(p),   "user", %w[suppliers]),
        entree(:peppol_invoices, administratio_peppol_invoices_path,  "inbox", %w[peppol_invoices], administratio_badge(:peppol_a_traiter)),
        entree(:mileage_claims, administratio_mileage_claims_path(p), "map-pin", %w[mileage_claims], administratio_badge(:km_a_valider))
      ]),
      Groupe.new(:comptoir, [
        entree(:products, administratio_products_path(p), "tag",           %w[products]),
        entree(:sales,    administratio_sales_path(p),    "shopping-cart", %w[sales])
      ]),
      Groupe.new(:association, [
        entree(:members,            administratio_members_path(p),            "users",   %w[members effectif_requests]),
        entree(:general_assemblies, administratio_general_assemblies_path(p), "id-card", %w[general_assemblies]),
        entree(:governance,         [ "/app/administration/governance", p.to_query.presence ].compact.join("?"), "building", %w[governance board_mandates]),
        entree(:volunteers,         administratio_volunteers_path(p),         "sprout",  %w[volunteers])
      ]),
      Groupe.new(:rapports, [
        entree(:deadlines, administratio_deadlines_path(p), "check-square", %w[deadlines]),
        entree(:tva, administratio_tva_path(p), "percent", %w[tva]),
        entree(:fiscal_years, administratio_fiscal_years_path(p), "calendar", %w[fiscal_years]),
        entree(:budgets, administratio_budget_path(p), "target", %w[budgets budget_lines]),
        entree(:subsidies, administratio_subsidies_path(p), "droplet", %w[subsidies])
      ])
    ]
  end

  # Réglages : les structures et les barèmes de cotisation. Le test garde la
  # clé `structures` (l'onglet d'où vient l'écran).
  def administratio_barre_reglages
    entree(:structures, administratio_structures_path(administratio_barre_params), "settings",
           %w[structures membership_fee_rates])
  end

  # 2026-10-22 — les catégories de dépenses et recettes, à côté des Réglages.
  def administratio_barre_categories
    entree(:finance_categories, administratio_finance_categories_path(administratio_barre_params), "list",
           %w[finance_categories])
  end

  def administratio_barre_active?(entree)
    entree.controleurs.include?(controller_name)
  end

  # La structure que l'écran regarde : celle qu'il a choisie (`@filter_structure`,
  # posée par `set_structure_filter`), sinon aucune (« toutes »).
  def administratio_barre_structures
    @administratio_barre_structures ||= current_hub ? current_hub.structures.ordered.to_a : []
  end

  def administratio_barre_structure
    choisie = @filter_structure || (@structure if @structure.is_a?(Structure))
    choisie || administratio_barre_structures.find { |s| s.id.to_s == params[:structure_id].to_s }
  end

  # L'écran lit-il la structure ? Les écrans qui l'ignorent le disent.
  def administratio_barre_filtre_structure?
    instance_variable_defined?(:@filter_structures) || @structure.is_a?(Structure)
  end

  # La caisse et la TVA regardent toujours UNE structure : pas de « toutes ».
  def administratio_barre_structure_requise?
    %w[caisse tva fiscal_years governance budgets subsidies deadlines].include?(controller_name)
  end

  # Le même écran, une autre structure (la page repart de 1).
  def administratio_barre_vers_structure(structure)
    url_for(request.query_parameters.except("page", "structure_id")
                   .merge(structure ? { structure_id: structure.id } : {}))
  end

  # 2026-10-22 — le même écran, un autre exercice. Les filtres de période de
  # l'écran (trimestre, mois, année) tombent : ils appartenaient à l'ancien.
  def administratio_barre_vers_exercice(annee)
    url_for(request.query_parameters.except("page", "exercice", "quarter", "period", "month", "annee", "year", "piece", "tx")
                   .merge(exercice: annee || Administratio::Exercice::TOUS))
  end

  private

  def entree(key, chemin, icone, controleurs, badge = nil)
    Entree.new(key, chemin, icone, controleurs, badge)
  end

  # PR 2 — les compteurs des badges, en UNE requête (sous-requêtes scalaires) :
  # mouvements à rapprocher, dépenses à payer, frais km à valider (ceux que la
  # personne voit), factures Peppol (achats) à traiter. À l'échelle du hub, comme les badges de compte de Stripe.
  # 2026-10-22 — bornés à l'exercice de la barre, comme les écrans qu'ils
  # annoncent (la boîte Peppol est une file, sans exercice).
  def administratio_compteurs
    @administratio_compteurs ||= begin
      hub = Current.hub
      if hub && Current.user
        periode = respond_to?(:exercice_periode) ? exercice_periode(marquer: false) : nil
        km = MileageClaim.visible_to(Current.user, hub).where(status: "submitted")
        km = km.where(created_at: periode.first.beginning_of_day..periode.last.end_of_day) if periode
        requetes = {
          rapprocher: periode ? hub.transactions.to_reconcile.where(date: periode) : hub.transactions.to_reconcile,
          a_payer: hub.expenses.where(status: "ready_for_payment").for_period(periode),
          km_a_valider: km,
          peppol_a_traiter: hub.billit_invoices.cost.pending
        }
        sql = "SELECT " + requetes.map { |cle, rel| "(#{rel.unscope(:order).select("COUNT(*)").to_sql}) AS #{cle}" }.join(", ")
        ActiveRecord::Base.connection.select_one(sql).to_h.transform_keys(&:to_sym).transform_values(&:to_i)
      else
        {}
      end
    end
  end

  def administratio_badge(cle)
    n = administratio_compteurs[cle].to_i
    n.positive? ? n : nil
  end
end
