# v2 : les factures d'achat reçues par Peppol (A11, `/app/administration/peppol`),
# telles que l'écran v1 `administratio/peppol_invoices` les montre : deux vues
# (« À traiter », « Traitées ») avec leurs comptes, la file entière dans un
# tableau (pas de pagination, sous un plafond), et pour une facture (`fiche`)
# ce que la facture dit, les dépenses proposées au rattachement (notées par le
# MÊME moteur, `BillitInvoice::Propositions`), la recherche libre d'une autre
# dépense et les gestes permis.
#
# La boîte Peppol est une file du hub, sans structure ni exercice (comme en
# v1) : seule la direction `cost` (les achats) y entre. Le verrou d'exercice
# est dit d'avance : créer la dépense dans un exercice clôturé, ou rattacher à
# une dépense d'un exercice clôturé, serait refusé par la pièce
# (`FiscalYearGuarded`) ; la fiche le signale et l'écran n'offre pas le geste.
class Administratio::PeppolVue
  VUES = %w[to_process processed].freeze
  PLAFOND = 2_000
  CHEMINS = Rails.application.routes.url_helpers
  H = ApplicationController.helpers

  attr_reader :vue

  def initialize(hub:, user:, vue: nil)
    @hub = hub
    @user = user
    @vue = vue.presence_in(VUES) || "to_process"
  end

  def factures = @hub.billit_invoices.cost

  def as_json(*)
    to_process = factures.pending.count
    processed = factures.processed.count
    scope = if vue == "processed"
      factures.processed.order(processed_at: :desc, id: :desc).includes(:expense, :processed_by)
    else
      factures.pending.recent.with_attached_document
    end
    total = vue == "processed" ? processed : to_process
    rows = scope.limit(PLAFOND).to_a
    {
      vue: vue,
      compteurs: { a_traiter: to_process, traitees: processed },
      colonnes: colonnes,
      lignes: rows.map { |f| vue == "processed" ? ligne_traitee(f) : ligne_a_traiter(f) },
      total: total, plafond: PLAFOND, tronque: total > rows.size,
      totaux: { ttc_cents: scope.unscope(:order, :includes).sum(:total_incl_vat_cents).to_i }
    }
  end

  # La fiche d'une facture du hub : ce qu'elle dit, et selon son état les
  # propositions et la recherche (`q`), ou ce qui en est sorti.
  def fiche(invoice, q: nil)
    q = q.to_s.strip.presence
    body = {
      id: invoice.id,
      nom: invoice.name,
      statut: { cle: invoice.status, libelle: statut(invoice) },
      date: invoice.order_date&.iso8601,
      numero: invoice.order_number.presence,
      objet: invoice.title.presence,
      communication: invoice.payment_reference.presence,
      fournisseur: { nom: invoice.counterparty.presence, tva: invoice.counterparty_vat.presence,
                     email: invoice.counterparty_email.presence, pays: invoice.counterparty_country.presence },
      ht_cents: invoice.amount_excl_vat_cents.to_i, tva_cents: invoice.vat_cents.to_i, ttc_cents: invoice.total_incl_vat_cents.to_i,
      groupes_tva: Array(invoice.vat_groups).map do |g|
        { taux: "#{g["rate"].to_s.tr(".", ",")} %", ht_cents: g["excl_cents"].to_i, tva_cents: g["vat_cents"].to_i }
      end,
      note_de_credit: invoice.credit_note?,
      recue: (if invoice.peppol?
                I18n.t("administratio.peppol_invoices.#{invoice.via_recommand? ? "recue_recommand" : "recue_peppol"}")
              end),
      paiement: paiement(invoice),
      pdf: pdf(invoice),
      traitement: traitement(invoice),
      gestes: { creer: invoice.pending?, rattacher: invoice.pending?, ecarter: invoice.pending?, remettre: invoice.ignored? }
    }
    return body unless invoice.pending?

    body.merge(
      verrou_creation: verrou_creation(invoice),
      propositions: invoice.propositions.each_with_index.map do |p, i|
        proposition(invoice, p, meilleure: i.zero? && !p.faible?)
      end,
      recherche: { q: q, resultats: invoice.search_candidates(q).map { |e| depense(invoice, e) } }
    )
  end

  private

  def colonnes
    table = vue == "processed" ? "peppol_traitees" : "peppol_a_traiter"
    Administratio::DepensesVue.colonnes_json(Administratio::TableColumns.for(@user, table), table)
  end

  def ligne_a_traiter(f)
    {
      id: f.id, date: f.order_date&.iso8601, fournisseur: f.counterparty.presence || f.name,
      tva: f.counterparty_vat.presence, numero: f.order_number.presence, objet: f.title.presence,
      ttc_cents: f.total_incl_vat_cents.to_i, note_de_credit: f.credit_note?,
      paiement: paiement(f), pdf: f.document.attached?
    }
  end

  def ligne_traitee(f)
    {
      id: f.id, date: f.order_date&.iso8601, nom: f.name, fournisseur: f.counterparty.presence,
      numero: f.order_number.presence, statut: { cle: f.status, libelle: statut(f) },
      par: f.processed_by&.full_name, traitee_le: f.processed_at&.to_date&.iso8601,
      ttc_cents: f.total_incl_vat_cents.to_i, note_de_credit: f.credit_note?,
      depense: f.expense && { id: f.expense.id, nom: f.expense.name, url: depense_url(f.expense) },
      remettre: f.ignored?
    }
  end

  def statut(f) = f.pending? ? I18n.t("administratio.peppol_invoices.onglet_a_traiter") : I18n.t("administratio.peppol_invoices.statut.#{f.status}")

  def paiement(f)
    return { payee: false, libelle: I18n.t("administratio.peppol_invoices.a_payer") } unless f.paid?
    label = f.paid_date ? I18n.t("administratio.peppol_invoices.payee_le", date: f.paid_date.strftime("%d/%m/%Y")) : I18n.t("administratio.peppol_invoices.payee")
    { payee: true, libelle: label }
  end

  def pdf(f)
    return nil unless f.document.attached?
    { nom: f.document.filename.to_s, url: CHEMINS.rails_blob_path(f.document, disposition: "inline", only_path: true) }
  end

  def traitement(f)
    return nil if f.pending?
    { par: f.processed_by&.full_name, le: f.processed_at&.to_date&.iso8601,
      depense: f.expense && { id: f.expense.id, nom: f.expense.name, url: depense_url(f.expense) } }
  end

  # La dépense créée depuis la facture naît dans la structure par défaut du
  # hub, datée de la facture : un exercice clôturé l'y refuserait.
  def verrou_creation(f)
    structure = Structure.default_for(@hub)
    year = structure && FiscalYear.closed_covering(structure.id, f.order_date || Date.current)
    year && message_verrou(year)
  end

  def message_verrou(year)
    Expense.new.tap { |e| e.errors.add(:base, :fiscal_year_closed, label: year.label, structure: year.structure.name) }.errors.full_messages.first
  end

  def proposition(invoice, p, meilleure:)
    e = p.record
    depense(invoice, e).merge(
      fournisseur: p.tiers, reference: p.reference, ecart_cents: p.ecart_cents,
      niveau: { cle: p.niveau.to_s, libelle: I18n.t("administratio.reconciliation.niveau.#{p.niveau}") },
      raisons: p.raisons, alertes: p.alertes, meilleure: meilleure
    )
  end

  # Une dépense candidate : ce que la v1 en montre, son lien (le tiroir de la
  # liste v2) et son verrou d'exercice.
  def depense(invoice, e)
    date = e.invoice_date
    year = e.closed_fiscal_year
    {
      id: e.id, nom: e.name.presence || "Sans libellé", date: date&.iso8601,
      ecart: date && H.peppol_ecart(date, invoice.order_date),
      fournisseur: e.supplier_contact&.display_name.presence || e.supplier.presence,
      reference: e.piece_reference.presence,
      statut: { cle: e.status, libelle: H.expense_status_badge(e.status).last },
      ttc_cents: e.total_incl_vat_cents.to_i, ecart_cents: e.total_incl_vat_cents.to_i.abs - invoice.total_incl_vat_cents.to_i.abs,
      justifiee: e.documents.attached?,
      url: depense_url(e),
      verrou: year && message_verrou(year)
    }
  end

  def depense_url(e)
    year = (e.invoice_date || e.created_at&.to_date)&.year
    "/app/administration/expenses?#{{ fiscal_year: year, record: e.id }.compact.to_query}"
  end
end
