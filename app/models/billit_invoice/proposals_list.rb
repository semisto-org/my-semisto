# Les DÉPENSES auxquelles rattacher une facture d'achat Peppol (2026-10-21).
#
# Même esprit que les propositions du Rapprochement (`Transaction::ProposalsList`) :
# chaque candidate reçoit un SCORE et les RAISONS qui le composent, lisibles à
# l'écran, et la meilleure est mise en avant. Le cas typique : la dépense est née
# du relevé bancaire (« Abonnement mobile UNDO — 09/2026 », « à compléter avec la
# facture PDF ») et attend son justificatif ; la facture Peppol arrive ensuite.
#
#   montant TTC exact                                        base
#   écart entre la date de la dépense et celle de la facture ++ proche · −− lointain
#   n° de la facture cité par la dépense (référence, nom)    ++
#   même fournisseur                                         ++
#   la dépense attend son justificatif                       +
#   la dépense a déjà un justificatif                        −  (alerte)
#
# Une dépense d'un AUTRE montant (écart d'au plus 10 %, ou 20 €) n'est proposée
# que si son fournisseur ou le numéro la relie à la facture : frais de port,
# arrondi. Jamais « sûre ».
#
# Ne sont jamais proposées : les dépenses qui portent déjà une facture Billit, et
# celles datées à plus d'un an de la facture.
class BillitInvoice::ProposalsList
  ProposalItem = Transaction::ProposalsList::ProposalItem
  TextItem = Transaction::ProposalsList::TextItem
  SAFE = Transaction::ProposalsList::SAFE
  BASE = Transaction::ProposalsList::BASE
  WINDOW = 365 # jours

  def initialize(invoice)
    @invoice = invoice
    @hub = invoice.hub
  end

  def liste
    @selected_list ||= pool.filter_map { record_note(_1) }.sort_by { [ -_1.score, _1.ecart_jours || 99_999, -_1.record.id ] }
  end

  private

  attr_reader :invoice

  def montant = invoice.total_incl_vat_cents.to_i.abs

  def pool
    scope = @hub.expenses.where(billit_order_id: nil).includes(:supplier_contact).with_attached_documents
    if invoice.order_date
      pane = (invoice.order_date - WINDOW)..(invoice.order_date + WINDOW)
      scope = scope.where(invoice_date: pane)
    end
    tol = tolerance
    scope.where("ABS(expenses.total_incl_vat_cents) BETWEEN ? AND ?", montant - tol, montant + tol).limit(200).to_a
  end

  # L'écart de montant toléré pour une dépense « approchante » : 10 %, au moins
  # 20 €, jamais plus de la moitié de la facture.
  def tolerance = [ [ montant / 10, 2_000 ].max, montant / 2 ].min

  def record_note(expense)
    t = ->(key, **vars) { I18n.t("administratio.peppol_invoices.raison.#{key}", **vars) }
    gap_cents = expense.total_incl_vat_cents.to_i.abs - montant
    exact = gap_cents.zero?
    score = exact ? BASE : 10
    reasons = [ exact ? t.(:montant) : t.(:montant_proche) ]
    alerts = []

    date = expense.invoice_date || expense.created_at.to_date
    gap = invoice.order_date ? (date - invoice.order_date).to_i.abs : nil
    if gap
      score += case gap
      when 0..3 then 30
      when 4..10 then 22
      when 11..31 then 12
      when 32..92 then 0
      when 93..365 then -20
      else -35
      end
    end

    number = quotes_number?(expense)
    if number
      score += 45
      reasons << t.(:numero, numero: invoice.order_number)
    end

    third_party = expense.supplier_contact&.display_name.presence || expense.supplier.presence
    supplier = same_supplier?(third_party, expense.name)
    if supplier
      score += 30
      reasons << t.(:fournisseur)
    end
    return nil unless exact || number || supplier

    if expense.documents.attached?
      score -= 15
      alerts << t.(:deja_justifiee)
    else
      score += 10
      reasons << t.(:sans_justificatif)
    end

    score = [ score, SAFE - 1 ].min unless exact
    ProposalItem.new(kind: :expense, record: expense, titre: expense.name.presence || "–", date:, ecart_jours: gap,
                    tiers: third_party, reference: expense.piece_reference.presence, statut: expense.status,
                    montant_cents: expense.total_incl_vat_cents, ecart_cents: gap_cents, raisons: reasons, alertes: alerts, score:)
  end

  # La dépense cite-t-elle le numéro de la facture (référence externe ou nom) ?
  def quotes_number?(expense)
    number = invoice.order_number.to_s
    return false if number.blank?

    text = TextItem.new([ expense.external_ref, expense.name, expense.notes ].compact.join(" "))
    text.contains_reference?(number)
  end

  # Un mot du fournisseur de la facture retrouvé dans celui de la dépense (ou dans
  # son nom : « Abonnement mobile UNDO »).
  def same_supplier?(third_party, name)
    words = TextItem.new(invoice.counterparty.to_s).mots
    return false if words.empty?

    TextItem.new([ third_party, name ].compact.join(" ")).sharing?(words)
  end
end
