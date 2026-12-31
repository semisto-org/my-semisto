# v2 : un fournisseur dans le TIROIR du répertoire (v1
# `administratio/suppliers/drawer`) : ses chiffres sur l'exercice choisi, sa
# fiche de facturation (ce que lit une facture), ses dernières pièces et le
# lien vers sa page complète. Lecture pure, quelques requêtes en tout.
#
# 2026-12-10 : le tiroir reçoit aussi tout ce que montrait la page v1 d'un
# fournisseur (`suppliers#show`, désormais redirigée) : la ventilation par année
# (ou par trimestre quand un exercice est choisi), par pôle et par catégorie, ses
# mouvements bancaires (à rapprocher, rapprochés) et la liste de ses pièces (100
# de chaque sorte, comme la page, avec le total et le lien vers la liste).
class Administratio::SupplierRecord
  RECORDS = Administratio::BaseController::PER_PAGE_RECORDS
  # Comme la page v1 : 6 catégories, 20 mouvements par colonne.
  CATEGORIES = 6
  TRANSACTIONS = 20
  PATHS = Rails.application.routes.url_helpers
  EXPENSES_V2 = "/app/administration/expenses".freeze
  REVENUES_V2 = "/app/administration/revenues".freeze

  def initialize(supplier)
    @f = supplier
  end

  def as_json(*)
    f = @f
    c = f.contact
    role = if f.supplier? && f.client? then "both" elsif f.client? then "client" else "supplier" end
    {
      contact_id: c&.id,
      name: f.name,
      role: { key: role, label: I18n.t("administratio.fournisseurs.role.#{role}") },
      first_record: f.first_record&.iso8601,
      last_record: f.last_record&.iso8601,
      figures: {
        expenses_incl_vat: f.expenses_incl_vat, expenses_excl_vat: f.expenses_excl_vat, expenses_count: f.expenses_count,
        revenues_incl_vat: f.revenues_incl_vat, revenues_excl_vat: f.revenues_excl_vat, revenues_count: f.revenues_count,
        # Toutes périodes : ce qui reste dû aujourd'hui (comme la v1).
        to_pay: f.to_pay_cents, to_pay_count: f.to_pay.count, to_collect: f.to_collect_cents,
        without_receipt: f.without_receipt_count
      },
      billing: c && billing(c),
      # Les valeurs de la fiche de facturation, pour le formulaire « Modifier ».
      contact: c && { kind: c.kind, **Administratio::SuppliersController::CONTACT_FIELDS.index_with { |k| c.public_send(k) } },
      records: records,
      records_total: { expenses: f.expenses_count, revenues: f.revenues_count },
      by_period: by_period,
      breakdown: { by_pole: by_pole, by_category: by_category },
      transactions: { to_reconcile: transactions(f.transactions_to_reconcile), reconciled: transactions(f.reconciled_transactions) },
      years: f.years,
      links: {
        page: (c && Administratio::ReactLinks.contact(c.id)),
        expenses: Administratio::ReactLinks.to("expenses", q: f.name, structure_id: f.structure&.id, fiscal_year: f.year || "all"),
        revenues: Administratio::ReactLinks.to("revenues", q: f.name, structure_id: f.structure&.id, fiscal_year: f.year || "all"),
        # Les indicateurs « Aujourd'hui » portent sur toutes les périodes : leurs listes aussi.
        to_pay: Administratio::ReactLinks.to("expenses", q: f.name, structure_id: f.structure&.id, fiscal_year: "all", status: "ready_for_payment"),
        without_receipt: Administratio::ReactLinks.to("expenses", q: f.name, structure_id: f.structure&.id, fiscal_year: "all", receipt: "missing")
      }
    }
  end

  private

  def billing(c)
    {
      vat_number: c.vat_number.presence,
      email: c.email.presence,
      phone: c.phone.presence,
      address: [ c.street, [ c.postal_code, c.city ].compact_blank.join(" "), c.country ].compact_blank.join(", ").presence
    }
  end

  # Par année, ou par trimestre quand un exercice est choisi (la clé de la ligne
  # est alors « T1 »…). La ligne « total » n'existe que s'il y a plusieurs lignes.
  def by_period
    rows = @f.by_period.map do |r|
      { period: r.year.to_s, year: (r.year if r.year.is_a?(Integer)),
        expenses_excl_vat: r.expenses_excl_vat, expenses_vat: r.expenses_vat, expenses_incl_vat: r.expenses_incl_vat, expenses_count: r.expenses_count,
        revenues_incl_vat: r.revenues_incl_vat, revenues_count: r.revenues_count }
    end
    { mode: (@f.year ? "trimestre" : "annee"), year: @f.year, rows: rows,
      total: (rows.size > 1 ? { expenses_excl_vat: @f.expenses_excl_vat, expenses_vat: rows.sum { _1[:expenses_vat] }, expenses_incl_vat: @f.expenses_incl_vat,
                                  revenues_incl_vat: @f.revenues_incl_vat, records: @f.expenses_count + @f.revenues_count } : nil) }
  end

  # HTVA ; une pièce sans pôle forme sa propre part (libellé « Sans pôle »).
  def by_pole
    @f.by_pole.map do |pole, cents, nb|
      { pole_id: pole&.id, label: pole&.label || I18n.t("administratio.liste.sans_pole"), color: DashboardHelper::POLE_HEX[pole&.canonical_key] || "#5b5781",
        cents: cents, nb: nb }
    end
  end

  def by_category
    @f.by_category.first(CATEGORIES).map do |category, cents, nb|
      { label: category.presence || I18n.t("administratio.fournisseurs.page.sans_categorie"), cents: cents, nb: nb }
    end
  end

  # Les mouvements bancaires : le total, les 20 premiers, et pour chacun la pièce
  # d'écran de rapprochement (Rapprochement v2).
  def transactions(transactions)
    {
      total: transactions.size,
      rows: transactions.first(TRANSACTIONS).map do |tx|
        { id: tx.id, date: tx.date&.iso8601, counterpart: tx.counterpart.presence, label: tx.memo.presence, account: tx.cash_account&.name,
          amount_cents: tx.amount_cents, url: Administratio::ReactLinks.rapprochement(record: tx.id, fiscal_year: "all", structure_id: @f.structure&.id) }
      end
    }
  end

  # Les pièces, dépenses et recettes mêlées, la plus récente d'abord.
  # Une dépense et une recette s'ouvrent dans le tiroir de leur liste.
  def records
    expenses = @f.expenses.recent.limit(RECORDS).to_a
    revenues = @f.revenues.recent.limit(RECORDS).to_a
    (expenses + revenues)
      .sort_by { |p| p.is_a?(Expense) ? (p.invoice_date || p.created_at.to_date) : (p.date || p.created_at.to_date) }
      .reverse.first(2 * RECORDS).map do |p|
        expense = p.is_a?(Expense)
        {
          type: expense ? "depense" : "recette",
          id: p.id,
          date: (expense ? p.invoice_date : p.date)&.iso8601,
          label: p.name.presence,
          amount_cents: p.total_incl_vat_cents.to_i,
          url: expense ? Administratio::ReactLinks.expense(p.id) : Administratio::ReactLinks.revenue(p.id)
        }
      end
  end
end
