# Les DÉPENSES auxquelles rattacher une facture d'achat Peppol (2026-10-21).
#
# Même esprit que les propositions du Rapprochement (`Transaction::Propositions`) :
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
class BillitInvoice::Propositions
  Proposition = Transaction::Propositions::Proposition
  Texte = Transaction::Propositions::Texte
  SUR = Transaction::Propositions::SUR
  BASE = Transaction::Propositions::BASE
  FENETRE = 365 # jours

  def initialize(invoice)
    @invoice = invoice
    @hub = invoice.hub
  end

  def liste
    @liste ||= pool.filter_map { noter(_1) }.sort_by { [ -_1.score, _1.ecart_jours || 99_999, -_1.record.id ] }
  end

  private

  attr_reader :invoice

  def montant = invoice.total_incl_vat_cents.to_i.abs

  def pool
    scope = @hub.expenses.where(billit_order_id: nil).includes(:supplier_contact).with_attached_documents
    if invoice.order_date
      fenetre = (invoice.order_date - FENETRE)..(invoice.order_date + FENETRE)
      scope = scope.where(invoice_date: fenetre)
    end
    tol = tolerance
    scope.where("ABS(expenses.total_incl_vat_cents) BETWEEN ? AND ?", montant - tol, montant + tol).limit(200).to_a
  end

  # L'écart de montant toléré pour une dépense « approchante » : 10 %, au moins
  # 20 €, jamais plus de la moitié de la facture.
  def tolerance = [ [ montant / 10, 2_000 ].max, montant / 2 ].min

  def noter(expense)
    t = ->(cle, **vars) { I18n.t("administratio.peppol_invoices.raison.#{cle}", **vars) }
    ecart_cents = expense.total_incl_vat_cents.to_i.abs - montant
    exact = ecart_cents.zero?
    score = exact ? BASE : 10
    raisons = [ exact ? t.(:montant) : t.(:montant_proche) ]
    alertes = []

    date = expense.invoice_date || expense.created_at.to_date
    ecart = invoice.order_date ? (date - invoice.order_date).to_i.abs : nil
    if ecart
      score += case ecart
      when 0..3 then 30
      when 4..10 then 22
      when 11..31 then 12
      when 32..92 then 0
      when 93..365 then -20
      else -35
      end
    end

    numero = cite_le_numero?(expense)
    if numero
      score += 45
      raisons << t.(:numero, numero: invoice.order_number)
    end

    tiers = expense.supplier_contact&.display_name.presence || expense.supplier.presence
    fournisseur = meme_fournisseur?(tiers, expense.name)
    if fournisseur
      score += 30
      raisons << t.(:fournisseur)
    end
    return nil unless exact || numero || fournisseur

    if expense.documents.attached?
      score -= 15
      alertes << t.(:deja_justifiee)
    else
      score += 10
      raisons << t.(:sans_justificatif)
    end

    score = [ score, SUR - 1 ].min unless exact
    Proposition.new(kind: :expense, record: expense, titre: expense.name.presence || "—", date:, ecart_jours: ecart,
                    tiers:, reference: expense.piece_reference.presence, statut: expense.status,
                    montant_cents: expense.total_incl_vat_cents, ecart_cents:, raisons:, alertes:, score:)
  end

  # La dépense cite-t-elle le numéro de la facture (référence externe ou nom) ?
  def cite_le_numero?(expense)
    numero = invoice.order_number.to_s
    return false if numero.blank?

    texte = Texte.new([ expense.external_ref, expense.name, expense.notes ].compact.join(" "))
    texte.contient_reference?(numero)
  end

  # Un mot du fournisseur de la facture retrouvé dans celui de la dépense (ou dans
  # son nom : « Abonnement mobile UNDO »).
  def meme_fournisseur?(tiers, nom)
    mots = Texte.new(invoice.counterparty.to_s).mots
    return false if mots.empty?

    Texte.new([ tiers, nom ].compact.join(" ")).partage?(mots)
  end
end
