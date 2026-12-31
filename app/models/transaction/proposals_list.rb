# Rapprochement « parfait » (Michael, 2026-10-20 : « les propositions ne sont pas
# claires, on ne sait pas de quand elles datent ») — le MOTEUR DE PROPOSITIONS.
#
# Avant, une pièce était proposée dès que son montant était identique, triée par
# date et rien de plus : un crédit de 49 € du 21/09/2026 recevait six « Vente
# comptoir · 1× Caragana » de 2025, déjà encaissées, sans date ni client pour les
# départager. Le montant exact reste la porte d'entrée ; chaque candidate reçoit
# maintenant un SCORE et les RAISONS qui le composent, lisibles à l'écran :
#
#   montant exact (toujours)                              base
#   écart de date entre la pièce et le mouvement          ++ proche · −− lointain
#   n° de pièce (référence, KM-…) dans la communication   ++
#   même contrepartie (fournisseur, client, demandeur)    ++
#   mots de la pièce retrouvés dans la communication      + (++ dès deux mots)
#   pièce déjà soldée (payée / encaissée) à une autre date −  (alerte)
#   pièce réglée en espèces                               −− (alerte)
#
# Une pièce À RÉGLER d'un AUTRE montant (écart d'au plus 10 %, ou 20 €) est aussi
# proposée quand sa contrepartie ou sa référence la relie au mouvement : paiement
# partiel, frais déduits. Jamais « sûre », jamais rapprochée d'un geste.
#
# Trois niveaux en sortent : « sûr », « probable », « faible ». L'écran met la
# meilleure en avant (Entrée la rapproche), replie les faibles et le groupe
# « prêts en un clic » ne prend que les mouvements dont la meilleure est nette.
#
# Six familles de candidates, mêmes règles : dépense (débit), recette
# (crédit), note de frais km approuvée (débit, payer + rapprocher), paiement en
# attente — inscription Academy, cotisation — (crédit, encaisser + rapprocher),
# déclaration TVA déposée et pas encore payée (débit du solde dû, ou crédit de
# la restitution — 2026-10-22 : payer la TVA règle une dette, pas une dépense),
# et INSCRIPTION AVEC UN SOLDE DÛ (crédit, encaisser + rapprocher).
#
# 2026-12-04 (Michael) — trois virements « <Nom> - Focus mars 2027 »
# (780 €, 780 €, 440 €) ne recevaient AUCUNE proposition : les inscrit·es
# devaient bien 780 € ou 880 €, mais aucun `Payment` en attente de ce montant
# n'existait (un virement direct n'en crée pas ; seul le lien de paiement en
# pose un). Une inscription dont le solde dû couvre le montant est donc proposée
# quand le NOM de la personne est dans la contrepartie ou la communication :
# solde exact → peut être sûre ; tranche plus petite → paiement partiel, jamais
# sûre. Le geste crée le paiement du montant reçu, puis l'encaisse.
#
# Pour une page entière, `new(hub, transactions)` charge les candidates de TOUS
# les montants de la page en quatre requêtes, puis note chaque mouvement en
# mémoire : aucune requête par ligne.
class Transaction::ProposalsList
  SAFE = 80
  PROBABLE = 45
  BASE = 30

  # Mots trop communs pour dire quoi que ce soit d'un rapprochement.
  STOP_WORDS = %w[
    les des une aux par pour sur avec dans sans chez via ref nom
    vente ventes comptoir facture factures fact paiement virement vir sepa
    communication recette depense shop achat commande total montant
    srl sprl asbl scrl bvba vzw the and
  ].to_set.freeze

  ProposalItem = Data.define(:kind, :record, :title, :date, :gap_days, :party, :reference,
                            :status, :amount_cents, :gap_cents, :reasons, :alerts, :score) do
    def level
      if score >= SAFE then :sur
      elsif score >= PROBABLE then :probable
      else :faible
      end
    end

    def on_dark? = level == :sur
    # Montant différent (paiement partiel, frais déduits) : jamais « sûre ».
    def close_match? = !gap_cents.zero?
    def weak? = level == :faible
    def document? = %i[expense revenue vat_declaration].include?(kind)
    def document_type = { expense: "Expense", revenue: "Revenue", vat_declaration: "VatDeclaration" }[kind]
    def key = "#{kind}-#{record.id}"
  end

  def self.for_record(transaction) = new(transaction.cash_account.hub, [ transaction ]).for_record(transaction)

  def initialize(hub, transactions)
    @hub = hub
    debits  = transactions.select(&:debit?).map { _1.amount_cents.abs }.uniq
    credits = transactions.select(&:credit?).map(&:amount_cents).uniq
    @expenses = debits.empty? ? {} : pool(Expense, debits).includes(:supplier_contact).group_by(&:total_incl_vat_cents)
    @revenues = credits.empty? ? {} : pool(Revenue, credits).includes(:contact, :shop_sale).group_by(&:total_incl_vat_cents)
    @claims = debits.empty? ? {} : hub.mileage_claims.with_status("approved").where(amount_cents: debits)
                                      .includes(:user).group_by(&:amount_cents)
    @payments = credits.empty? ? {} : Payment.where(status: "pending", amount_cents: credits)
                                             .includes(:participant, :payable).to_a
                                             .select { _1.hub_id_for_reconciliation == hub.id }
                                             .group_by(&:amount_cents)
    # Déclarations TVA à solder : une poignée par an, chargées d'un coup.
    @declarations = hub.vat_declarations.where(paid_on: nil).where.not(balance_cents: 0)
                       .where.not(id: Transaction.where(reconciled_document_type: "VatDeclaration").select(:reconciled_document_id))
                       .to_a
    # Pièces À RÉGLER d'un autre montant : proposées seulement si la contrepartie ou
    # la référence les relie au mouvement (paiement partiel, frais déduits).
    @to_settle_expenses = debits.empty? ? [] : pool(Expense).where.not(status: "paid").where("total_incl_vat_cents > 0")
                                                          .includes(:supplier_contact).to_a
    @to_settle_revenues = credits.empty? ? [] : pool(Revenue).where.not(status: "received").where("total_incl_vat_cents > 0")
                                                            .includes(:contact, :shop_sale).to_a
    @registrations = credits.empty? ? [] : registrations_to_settle
  end

  # Les propositions d'un mouvement, de la plus probable à la moins probable.
  def for_record(tx)
    return [] if tx.amount_cents.to_i.zero?

    @memo ||= {}
    @memo[tx.id] ||= begin
      text = TextItem.new([ tx.counterpart, tx.memo ].compact.join(" "))
      amount = tx.amount_cents.abs
      near = ->(records) { records.select { (_1.total_incl_vat_cents - amount).abs.between?(1, tolerance(amount)) } }
      candidates = if tx.debit?
        (@expenses[amount] || []).map { expense(_1, tx, text) } +
          (@claims[amount] || []).map { note_km(_1, tx, text) } +
          @declarations.select { _1.balance_cents == amount }.map { declaration(_1, tx, text) } +
          near.(@to_settle_expenses).map { expense(_1, tx, text) }
      else
        (@revenues[amount] || []).map { revenue(_1, tx, text) } +
          (@payments[amount] || []).map { payment(_1, tx, text) } +
          @declarations.select { -_1.balance_cents == amount }.map { declaration(_1, tx, text) } +
          near.(@to_settle_revenues).map { revenue(_1, tx, text) } +
          @registrations.filter_map { |participant, du| registration(participant, du, tx, text) }
      end
      candidates.compact.sort_by { [ -_1.score, _1.gap_days || 99_999, -_1.record.id ] }
    end
  end

  # La proposition à rapprocher d'un geste (Entrée, « prêts en un clic ») : la
  # meilleure si elle est sûre, ou si elle est probable et SEULE à l'être.
  def obvious_match(tx)
    best, following = for_record(tx).reject(&:close_match?).first(2)
    return nil unless best && !best.weak?
    return best if best.on_dark? && (following.nil? || !following.on_dark?)
    best if following.nil? || following.weak?
  end

  private

  def pool(klass, amounts = nil)
    taken = Transaction.where(reconciled_document_type: klass.name).where.not(reconciled_document_id: nil)
                       .select(:reconciled_document_id)
    scope = klass.where(hub_id: @hub.id, cash_transaction_id: nil).where.not(id: taken)
    amounts ? scope.where(total_incl_vat_cents: amounts) : scope
  end

  # Les inscriptions vivantes du hub (deux ans d'historique) qui doivent encore
  # quelque chose, avec leur solde dû — chargées d'un coup pour toute la page.
  REGISTRATIONS_SINCE = 2.years
  def registrations_to_settle
    Participant.joins(:recording).where(recordings: { bucket_id: @hub.projects.select(:id) })
               .where.not(status: "cancelled").where(created_at: REGISTRATIONS_SINCE.ago..)
               .includes(:payments, :participant_category, :registration_packs, :contact, recording: :bucket)
               .filter_map do |participant|
                 du = participant.expected_cents - participant.payments.select(&:paid?).sum(&:amount_cents)
                 [ participant, du ] if du.positive?
               end
  end

  # L'écart de montant qu'une pièce approchante peut avoir : 10 %, au moins 20 €.
  # (jamais plus de la moitié du mouvement : 7,50 € de frais ne cherchent pas 27 €).
  def tolerance(amount) = [ [ amount / 10, 2_000 ].max, amount / 2 ].min

  def expense(e, tx, text)
    record_note(:expense, e, tx, text,
          title: e.name.presence || "–", amount: e.total_incl_vat_cents,
          date: e.invoice_date || e.created_at.to_date,
          party: e.supplier_contact&.display_name.presence || e.supplier.presence,
          reference: e.external_ref.presence,
          words: e.name,
          balance: e.paid? ? (e.payment_date || e.updated_at.to_date) : nil,
          species: e.cash?,
          status: I18n.t("administratio.reconciliation.statut.expense.#{e.status}", default: e.status))
  end

  def revenue(r, tx, text)
    record_note(:revenue, r, tx, text,
          title: r.name.presence || "–", amount: r.total_incl_vat_cents,
          date: r.date || r.created_at.to_date,
          party: r.contact&.display_name.presence || r.shop_sale&.customer_label.presence,
          reference: r.external_ref.presence,
          words: [ r.name, r.shop_sale&.note ].compact.join(" "),
          balance: r.received? ? (r.received_at || r.date) : nil,
          species: r.cash?,
          status: I18n.t("administratio.reconciliation.statut.revenue.#{r.status}", default: r.status))
  end

  def note_km(claim, tx, text)
    record_note(:km, claim, tx, text,
          title: "#{claim.reference} · #{claim.period}",
          date: (claim.decided_at || claim.created_at).to_date,
          party: claim.requester_name.presence,
          reference: claim.reference,
          words: claim.journey.to_s,
          status: I18n.t("administratio.reconciliation.statut.km"),
          bonus: [ 10, I18n.t("administratio.reconciliation.raison.km") ])
  end

  def payment(payment, tx, text)
    record_note(:payment, payment, tx, text,
          title: payment.description,
          date: payment.created_at.to_date,
          party: payment.payer_name.presence,
          reference: payment.reference.presence,
          words: payment.description,
          status: I18n.t("administratio.reconciliation.statut.payment"),
          bonus: [ 10, I18n.t("administratio.reconciliation.raison.payment") ])
  end

  # Une inscription qui doit au moins le montant reçu, reliée par le NOM de la
  # personne. Un paiement en attente du même montant la représente déjà (famille
  # « paiement ») : pas de doublon.
  def registration(participant, du, tx, text)
    amount = tx.amount_cents
    return nil if amount > du
    return nil if participant.payments.any? { _1.status == "pending" && _1.amount_cents == amount }

    partial = amount < du
    session = participant.bucket&.name.to_s
    name = participant.contact&.civil_name.presence
    # Prénom ET nom retrouvés : sinon (un seul mot commun, un nom mal orthographié),
    # la piste reste « probable » : deux inscrit·es peuvent partager un prénom.
    full_name = (TextItem.new(name.to_s).words - text.words).empty?
    record_note(:inscription, participant, tx, text,
          title: session.presence || "Sans session",
          date: nil,
          party: name,
          reference: nil,
          words: session,
          status: I18n.t("administratio.reconciliation.statut.inscription", du: eur(du)),
          bonus: [ 10, I18n.t("administratio.reconciliation.raison.#{partial ? :inscription_partielle : :inscription_solde}",
                              remaining: eur(du - amount)) ],
          requires_third_party: true,
          cap: partial || !full_name ? SAFE - 1 : nil)
  end

  def eur(cents) = ActiveSupport::NumberHelper.number_to_currency(cents / 100.0, unit: "€", separator: ",", delimiter: " ", format: "%n %u")

  # Le paiement d'une déclaration tombe autour de son échéance (le 25 du mois qui
  # suit le trimestre) ; la communication de l'État porte rarement plus que « TVA ».
  def declaration(d, tx, text)
    record_note(:vat_declaration, d, tx, text,
          title: d.piece_reference,
          date: d.due_on,
          party: nil,
          reference: nil,
          words: "TVA #{d.period.label}",
          status: I18n.t("administratio.reconciliation.statut.vat_declaration.#{d.to_pay? ? :a_payer : :a_rembourser}"),
          bonus: [ 10, I18n.t("administratio.reconciliation.raison.vat_declaration") ])
  end

  def record_note(kind, record, tx, text, title:, date:, party:, reference:, words:, status:, amount: nil,
            balance: nil, species: false, bonus: nil, requires_third_party: false, cap: nil)
    t = ->(key, **vars) { I18n.t("administratio.reconciliation.raison.#{key}", **vars) }
    amount ||= tx.amount_cents.abs
    gap_cents = amount - tx.amount_cents.abs
    score = gap_cents.zero? ? BASE : 10
    reasons = [ gap_cents.zero? ? t.(:montant) : t.(:montant_proche) ]
    alerts = []

    gap = date ? (tx.date - date).to_i.abs : nil
    if gap
      # L'écart se lit déjà à côté de la date de la pièce : il pèse dans le score
      # sans répéter une pastille.
      score += case gap
      when 0..3 then 30
      when 4..10 then 22
      when 11..31 then 12
      when 32..92 then 0
      when 93..365 then -20
      else -35
      end
    end

    reference_read = reference && text.contains_reference?(reference)
    if reference_read
      score += 45
      reasons << t.(:reference, reference: reference)
    end

    word_third_party = TextItem.new(party.to_s).words
    same_third_party = word_third_party.any? && text.sharing?(word_third_party)
    if same_third_party
      score += 30
      reasons << t.(:tiers)
    end
    # Un autre montant ne se propose que si quelque chose RELIE la pièce au mouvement.
    return nil unless gap_cents.zero? || reference_read || same_third_party
    return nil if requires_third_party && !same_third_party

    shared = (TextItem.new(words.to_s).words - word_third_party) & text.words
    if shared.any?
      score += shared.size >= 2 ? 25 : 15
      reasons << t.(:mots, words: shared.first(2).join(", "))
    end

    if bonus
      score += bonus.first
      reasons << bonus.last
    end

    if balance
      if (tx.date - balance).to_i.abs <= 7
        score += 5
      else
        score -= 20
        alerts << I18n.t("administratio.reconciliation.alerte.#{kind == :expense ? :deja_payee : :deja_encaissee}",
                          date: balance.strftime("%d/%m/%Y"))
      end
    end

    if species
      score -= 35
      alerts << I18n.t("administratio.reconciliation.alerte.especes")
    end

    score = [ score, SAFE - 1 ].min unless gap_cents.zero?
    score = [ score, cap ].min if cap
    ProposalItem.new(kind:, record:, title:, date:, gap_days: gap, party:, reference:, status:,
                    amount_cents: amount, gap_cents: gap_cents, reasons: reasons, alerts: alerts, score:)
  end

  # Un texte réduit à ce qui compte pour comparer : minuscules, sans accents,
  # découpé en mots d'au moins trois lettres (ou quatre chiffres), mots vides ôtés.
  class TextItem
    attr_reader :words

    def initialize(raw)
      @flat = I18n.transliterate(raw.to_s).downcase
      @compact = @flat.gsub(/[^a-z0-9]/, "")
      @words = @flat.scan(/[a-z0-9]+/).select { |m| m.match?(/\A\d+\z/) ? m.size >= 4 : m.size >= 3 }
                   .reject { STOP_WORDS.include?(_1) }.uniq
    end

    # Un mot du tiers (au moins quatre lettres, ou deux mots plus courts) retrouvé.
    def sharing?(other)
      shared = other & @words
      shared.any? { _1.size >= 4 } || shared.size >= 2
    end

    # La référence, débarrassée de sa ponctuation, apparaît dans la communication.
    # Une référence purement numérique doit compter au moins quatre chiffres.
    def contains_reference?(reference)
      ref = I18n.transliterate(reference.to_s).downcase.gsub(/[^a-z0-9]/, "")
      return false if ref.size < 3 || (ref.match?(/\A\d+\z/) && ref.size < 4)
      @compact.include?(ref)
    end
  end
end
