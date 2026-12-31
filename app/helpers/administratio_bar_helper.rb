# Administratif façon Stripe, PR 1 (Michael, 2026-10-20 : « sa propre barre ») —
# LA BARRE PROPRE À ADMINISTRATIF. Dans la section, elle remplace la barre de My
# Semisto (`cadre/_barre`) : un espace de travail à part, comme le Stripe
# Dashboard, avec un lien « Retour à My Semisto ». Les 13 pastilles de
# `administratio/_nav` y deviennent cinq groupes.
module AdministratioBarHelper
  Entry = Data.define(:key, :path, :icon, :controllers, :badge)
  GroupItem = Data.define(:key, :entries)

  # La section est-elle rendue dans sa propre coquille ?
  def administratio_shell?
    Current.interface.to_s == "administratio" && Current.user.present?
  end

  # Le choix de structure voyage d'écran en écran par le lien : aucune
  # persistance, et l'écran qui l'ignore la transmet quand même au suivant.
  def administratio_bar_params
    id = params[:structure_id].presence
    id ? { structure_id: id } : {}
  end

  # v2 : l'accueil est refait en React (`/app/administration`) ; la structure suit.
  def administratio_bar_home
    query = administratio_bar_params.to_query.presence
    bar_entry(:overview, [ "/app/administration", query ].compact.join("?"), "bar-chart", %w[overview home])
  end

  def administratio_bar_groups
    p = administratio_bar_params
    [
      GroupItem.new(:argent, [
        bar_entry(:transactions,   administratio_transactions_path(p),   "layers",  %w[transactions]),
        bar_entry(:reconciliation, administratio_reconciliation_path(p), "link",    %w[reconciliation], administratio_badge(:reconcile)),
        bar_entry(:caisse,         administratio_cash_register_path(p),         "package", %w[cash])
      ]),
      GroupItem.new(:pieces, [
        bar_entry(:expenses,       administratio_expenses_path(p),       "file-text", %w[expenses], administratio_badge(:to_pay)),
        bar_entry(:revenues,       administratio_revenues_path(p),       "arrow-right", %w[revenues]),
        bar_entry(:sales_invoices, administratio_sales_invoices_path,    "send", %w[sales_invoices]),
        bar_entry(:suppliers,      administratio_suppliers_path(p),   "user", %w[suppliers]),
        bar_entry(:peppol_invoices, administratio_peppol_invoices_path,  "inbox", %w[peppol_invoices], administratio_badge(:peppol_a_traiter)),
        bar_entry(:mileage_claims, administratio_mileage_claims_path(p), "map-pin", %w[mileage_claims], administratio_badge(:km_to_validate))
      ]),
      GroupItem.new(:comptoir, [
        bar_entry(:products, administratio_products_path(p), "tag",           %w[products]),
        bar_entry(:sales,    administratio_sales_path(p),    "shopping-cart", %w[sales])
      ]),
      GroupItem.new(:association, [
        bar_entry(:members,            administratio_members_path(p),            "users",   %w[members full_member_requests]),
        bar_entry(:general_assemblies, administratio_general_assemblies_path(p), "id-card", %w[general_assemblies]),
        bar_entry(:governance,         [ "/app/administration/governance", p.to_query.presence ].compact.join("?"), "building", %w[governance board_mandates]),
        bar_entry(:volunteers,         administratio_volunteers_path(p),         "sprout",  %w[volunteers])
      ]),
      GroupItem.new(:rapports, [
        bar_entry(:deadlines, administratio_deadlines_path(p), "check-square", %w[deadlines]),
        bar_entry(:tva, administratio_vat_path(p), "percent", %w[vat]),
        bar_entry(:fiscal_years, administratio_fiscal_years_path(p), "calendar", %w[fiscal_years]),
        bar_entry(:budgets, administratio_budget_path(p), "target", %w[budgets budget_lines]),
        bar_entry(:subsidies, administratio_subsidies_path(p), "droplet", %w[subsidies])
      ])
    ]
  end

  # Réglages : les structures et les barèmes de cotisation. Le test garde la
  # clé `structures` (l'onglet d'où vient l'écran).
  def administratio_bar_settings
    bar_entry(:structures, administratio_structures_path(administratio_bar_params), "settings",
           %w[structures membership_fee_rates])
  end

  # 2026-10-22 — les catégories de dépenses et recettes, à côté des Réglages.
  def administratio_bar_categories
    bar_entry(:finance_categories, administratio_finance_categories_path(administratio_bar_params), "list",
           %w[finance_categories])
  end

  def administratio_bar_active?(entry)
    entry.controllers.include?(controller_name)
  end

  # La structure que l'écran regarde : celle qu'il a choisie (`@filter_structure`,
  # posée par `set_structure_filter`), sinon aucune (« toutes »).
  def administratio_bar_structures
    @administratio_bar_structures ||= current_hub ? current_hub.structures.ordered.to_a : []
  end

  def administratio_bar_structure
    chosen = @filter_structure || (@structure if @structure.is_a?(Structure))
    chosen || administratio_bar_structures.find { |s| s.id.to_s == params[:structure_id].to_s }
  end

  # L'écran lit-il la structure ? Les écrans qui l'ignorent le disent.
  def administratio_bar_structure_filter?
    instance_variable_defined?(:@filter_structures) || @structure.is_a?(Structure)
  end

  # La caisse et la TVA regardent toujours UNE structure : pas de « toutes ».
  def administratio_bar_structure_required?
    %w[cash vat fiscal_years governance budgets subsidies deadlines].include?(controller_name)
  end

  # Le même écran, une autre structure (la page repart de 1).
  def administratio_bar_to_structure(structure)
    url_for(request.query_parameters.except("page", "structure_id")
                   .merge(structure ? { structure_id: structure.id } : {}))
  end

  # 2026-10-22 — le même écran, un autre exercice. Les filtres de période de
  # l'écran (trimestre, mois, année) tombent : ils appartenaient à l'ancien.
  def administratio_bar_to_fiscal_year(year)
    url_for(request.query_parameters.except("page", "exercice", "quarter", "period", "month", "annee", "year", "piece", "tx")
                   .merge(exercice: year || Administratio::FiscalYearScope::ALL))
  end

  private

  def bar_entry(key, path, icon, controllers, badge = nil)
    Entry.new(key, path, icon, controllers, badge)
  end

  # PR 2 — les compteurs des badges, en UNE requête (sous-requêtes scalaires) :
  # mouvements à rapprocher, dépenses à payer, frais km à valider (ceux que la
  # personne voit), factures Peppol (achats) à traiter. À l'échelle du hub, comme les badges de compte de Stripe.
  # 2026-10-22 — bornés à l'exercice de la barre, comme les écrans qu'ils
  # annoncent (la boîte Peppol est une file, sans exercice).
  def administratio_counters
    @administratio_counters ||= begin
      hub = Current.hub
      if hub && Current.user
        period = respond_to?(:fiscal_year_period) ? fiscal_year_period(mark: false) : nil
        km = MileageClaim.visible_to(Current.user, hub).where(status: "submitted")
        km = km.where(created_at: period.first.beginning_of_day..period.last.end_of_day) if period
        queries = {
          reconcile: period ? hub.transactions.to_reconcile.where(date: period) : hub.transactions.to_reconcile,
          to_pay: hub.expenses.where(status: "ready_for_payment").for_period(period),
          km_to_validate: km,
          peppol_a_traiter: hub.billit_invoices.cost.pending
        }
        sql = "SELECT " + queries.map { |key, rel| "(#{rel.unscope(:order).select("COUNT(*)").to_sql}) AS #{key}" }.join(", ")
        ActiveRecord::Base.connection.select_one(sql).to_h.transform_keys(&:to_sym).transform_values(&:to_i)
      else
        {}
      end
    end
  end

  def administratio_badge(key)
    n = administratio_counters[key].to_i
    n.positive? ? n : nil
  end
end
