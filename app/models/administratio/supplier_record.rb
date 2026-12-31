# v2 : un fournisseur dans le TIROIR du répertoire (v1
# `administratio/suppliers/tiroir`) : ses chiffres sur l'exercice choisi, sa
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
    role = if f.fournisseur? && f.client? then "both" elsif f.client? then "client" else "supplier" end
    {
      contact_id: c&.id,
      nom: f.nom,
      role: { cle: role, libelle: I18n.t("administratio.fournisseurs.role.#{role}") },
      first_record: f.first_record&.iso8601,
      last_record: f.last_record&.iso8601,
      chiffres: {
        expenses_incl_vat: f.expenses_incl_vat, depenses_ht: f.depenses_ht, expenses_count: f.expenses_count,
        revenues_incl_vat: f.revenues_incl_vat, recettes_ht: f.recettes_ht, revenues_count: f.revenues_count,
        # Toutes périodes : ce qui reste dû aujourd'hui (comme la v1).
        a_payer: f.to_pay_cents, to_pay_count: f.a_payer.count, to_collect: f.to_collect_cents,
        sans_justificatif: f.without_receipt_count
      },
      billing: c && billing(c),
      # Les valeurs de la fiche de facturation, pour le formulaire « Modifier ».
      contact: c && { kind: c.kind, **Administratio::SuppliersController::CONTACT_FIELDS.index_with { |k| c.public_send(k) } },
      pieces: pieces,
      records_total: { depenses: f.expenses_count, recettes: f.revenues_count },
      by_period: by_period,
      repartition: { par_pole: par_pole, par_categorie: par_categorie },
      mouvements: { a_rapprocher: mouvements(f.transactions_to_reconcile), rapproches: mouvements(f.reconciled_transactions) },
      annees: f.annees,
      liens: {
        page: (c && Administratio::ReactLinks.contact(c.id)),
        depenses: Administratio::ReactLinks.vers("expenses", q: f.nom, structure_id: f.structure&.id, fiscal_year: f.annee || "all"),
        recettes: Administratio::ReactLinks.vers("revenues", q: f.nom, structure_id: f.structure&.id, fiscal_year: f.annee || "all"),
        # Les indicateurs « Aujourd'hui » portent sur toutes les périodes : leurs listes aussi.
        a_payer: Administratio::ReactLinks.vers("expenses", q: f.nom, structure_id: f.structure&.id, fiscal_year: "all", status: "ready_for_payment"),
        sans_justificatif: Administratio::ReactLinks.vers("expenses", q: f.nom, structure_id: f.structure&.id, fiscal_year: "all", receipt: "missing")
      }
    }
  end

  private

  def billing(c)
    {
      vat_number: c.vat_number.presence,
      email: c.email.presence,
      phone: c.phone.presence,
      adresse: [ c.street, [ c.postal_code, c.city ].compact_blank.join(" "), c.country ].compact_blank.join(", ").presence
    }
  end

  # Par année, ou par trimestre quand un exercice est choisi (la clé de la ligne
  # est alors « T1 »…). La ligne « total » n'existe que s'il y a plusieurs lignes.
  def by_period
    rows = @f.by_period.map do |r|
      { periode: r.annee.to_s, annee: (r.annee if r.annee.is_a?(Integer)),
        depenses_ht: r.depenses_ht, depenses_tva: r.depenses_tva, expenses_incl_vat: r.expenses_incl_vat, expenses_count: r.expenses_count,
        revenues_incl_vat: r.revenues_incl_vat, revenues_count: r.revenues_count }
    end
    { mode: (@f.annee ? "trimestre" : "annee"), annee: @f.annee, lignes: rows,
      total: (rows.size > 1 ? { depenses_ht: @f.depenses_ht, depenses_tva: rows.sum { _1[:depenses_tva] }, expenses_incl_vat: @f.expenses_incl_vat,
                                  revenues_incl_vat: @f.revenues_incl_vat, pieces: @f.expenses_count + @f.revenues_count } : nil) }
  end

  # HTVA ; une pièce sans pôle forme sa propre part (libellé « Sans pôle »).
  def par_pole
    @f.par_pole.map do |pole, cents, nb|
      { pole_id: pole&.id, libelle: pole&.label || I18n.t("administratio.liste.sans_pole"), couleur: DashboardHelper::POLE_HEX[pole&.canonical_key] || "#5b5781",
        cents: cents, nb: nb }
    end
  end

  def par_categorie
    @f.par_categorie.first(CATEGORIES).map do |category, cents, nb|
      { libelle: category.presence || I18n.t("administratio.fournisseurs.page.sans_categorie"), cents: cents, nb: nb }
    end
  end

  # Les mouvements bancaires : le total, les 20 premiers, et pour chacun la pièce
  # d'écran de rapprochement (Rapprochement v2).
  def mouvements(transactions)
    {
      total: transactions.size,
      lignes: transactions.first(TRANSACTIONS).map do |tx|
        { id: tx.id, date: tx.date&.iso8601, contrepartie: tx.counterpart.presence, libelle: tx.memo.presence, compte: tx.cash_account&.name,
          amount_cents: tx.amount_cents, url: Administratio::ReactLinks.rapprochement(record: tx.id, fiscal_year: "all", structure_id: @f.structure&.id) }
      end
    }
  end

  # Les pièces, dépenses et recettes mêlées, la plus récente d'abord.
  # Une dépense et une recette s'ouvrent dans le tiroir de leur liste.
  def pieces
    expenses = @f.depenses.recent.limit(RECORDS).to_a
    revenues = @f.recettes.recent.limit(RECORDS).to_a
    (expenses + revenues)
      .sort_by { |p| p.is_a?(Expense) ? (p.invoice_date || p.created_at.to_date) : (p.date || p.created_at.to_date) }
      .reverse.first(2 * RECORDS).map do |p|
        expense = p.is_a?(Expense)
        {
          type: expense ? "depense" : "recette",
          id: p.id,
          date: (expense ? p.invoice_date : p.date)&.iso8601,
          libelle: p.name.presence,
          amount_cents: p.total_incl_vat_cents.to_i,
          url: expense ? Administratio::ReactLinks.depense(p.id) : Administratio::ReactLinks.recette(p.id)
        }
      end
  end
end
