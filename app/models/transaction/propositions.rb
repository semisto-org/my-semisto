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
class Transaction::Propositions
  SUR = 80
  PROBABLE = 45
  BASE = 30

  # Mots trop communs pour dire quoi que ce soit d'un rapprochement.
  MOTS_VIDES = %w[
    les des une aux par pour sur avec dans sans chez via ref nom
    vente ventes comptoir facture factures fact paiement virement vir sepa
    communication recette depense shop achat commande total montant
    srl sprl asbl scrl bvba vzw the and
  ].to_set.freeze

  Proposition = Data.define(:kind, :record, :titre, :date, :ecart_jours, :tiers, :reference,
                            :statut, :montant_cents, :ecart_cents, :raisons, :alertes, :score) do
    def niveau
      if score >= SUR then :sur
      elsif score >= PROBABLE then :probable
      else :faible
      end
    end

    def sur? = niveau == :sur
    # Montant différent (paiement partiel, frais déduits) : jamais « sûre ».
    def approchante? = !ecart_cents.zero?
    def faible? = niveau == :faible
    def document? = %i[expense revenue vat_declaration].include?(kind)
    def document_type = { expense: "Expense", revenue: "Revenue", vat_declaration: "VatDeclaration" }[kind]
    def cle = "#{kind}-#{record.id}"
  end

  def self.pour(transaction) = new(transaction.cash_account.hub, [ transaction ]).pour(transaction)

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
    @a_regler_depenses = debits.empty? ? [] : pool(Expense).where.not(status: "paid").where("total_incl_vat_cents > 0")
                                                          .includes(:supplier_contact).to_a
    @a_regler_recettes = credits.empty? ? [] : pool(Revenue).where.not(status: "received").where("total_incl_vat_cents > 0")
                                                            .includes(:contact, :shop_sale).to_a
    @inscriptions = credits.empty? ? [] : inscriptions_a_solder
  end

  # Les propositions d'un mouvement, de la plus probable à la moins probable.
  def pour(tx)
    return [] if tx.amount_cents.to_i.zero?

    @memo ||= {}
    @memo[tx.id] ||= begin
      texte = Texte.new([ tx.counterpart, tx.memo ].compact.join(" "))
      montant = tx.amount_cents.abs
      proches = ->(pieces) { pieces.select { (_1.total_incl_vat_cents - montant).abs.between?(1, tolerance(montant)) } }
      candidates = if tx.debit?
        (@expenses[montant] || []).map { depense(_1, tx, texte) } +
          (@claims[montant] || []).map { note_km(_1, tx, texte) } +
          @declarations.select { _1.balance_cents == montant }.map { declaration(_1, tx, texte) } +
          proches.(@a_regler_depenses).map { depense(_1, tx, texte) }
      else
        (@revenues[montant] || []).map { recette(_1, tx, texte) } +
          (@payments[montant] || []).map { paiement(_1, tx, texte) } +
          @declarations.select { -_1.balance_cents == montant }.map { declaration(_1, tx, texte) } +
          proches.(@a_regler_recettes).map { recette(_1, tx, texte) } +
          @inscriptions.filter_map { |participant, du| inscription(participant, du, tx, texte) }
      end
      candidates.compact.sort_by { [ -_1.score, _1.ecart_jours || 99_999, -_1.record.id ] }
    end
  end

  # La proposition à rapprocher d'un geste (Entrée, « prêts en un clic ») : la
  # meilleure si elle est sûre, ou si elle est probable et SEULE à l'être.
  def evidente(tx)
    meilleure, suivante = pour(tx).reject(&:approchante?).first(2)
    return nil unless meilleure && !meilleure.faible?
    return meilleure if meilleure.sur? && (suivante.nil? || !suivante.sur?)
    meilleure if suivante.nil? || suivante.faible?
  end

  private

  def pool(klass, montants = nil)
    taken = Transaction.where(reconciled_document_type: klass.name).where.not(reconciled_document_id: nil)
                       .select(:reconciled_document_id)
    scope = klass.where(hub_id: @hub.id, cash_transaction_id: nil).where.not(id: taken)
    montants ? scope.where(total_incl_vat_cents: montants) : scope
  end

  # Les inscriptions vivantes du hub (deux ans d'historique) qui doivent encore
  # quelque chose, avec leur solde dû — chargées d'un coup pour toute la page.
  INSCRIPTIONS_DEPUIS = 2.years
  def inscriptions_a_solder
    Participant.joins(:recording).where(recordings: { bucket_id: @hub.projects.select(:id) })
               .where.not(status: "cancelled").where(created_at: INSCRIPTIONS_DEPUIS.ago..)
               .includes(:payments, :participant_category, :registration_packs, :contact, recording: :bucket)
               .filter_map do |participant|
                 du = participant.expected_cents - participant.payments.select(&:paid?).sum(&:amount_cents)
                 [ participant, du ] if du.positive?
               end
  end

  # L'écart de montant qu'une pièce approchante peut avoir : 10 %, au moins 20 €.
  # (jamais plus de la moitié du mouvement : 7,50 € de frais ne cherchent pas 27 €).
  def tolerance(montant) = [ [ montant / 10, 2_000 ].max, montant / 2 ].min

  def depense(e, tx, texte)
    noter(:expense, e, tx, texte,
          titre: e.name.presence || "–", montant: e.total_incl_vat_cents,
          date: e.invoice_date || e.created_at.to_date,
          tiers: e.supplier_contact&.display_name.presence || e.supplier.presence,
          reference: e.external_ref.presence,
          mots: e.name,
          solde: e.paid? ? (e.payment_date || e.updated_at.to_date) : nil,
          especes: e.cash?,
          statut: I18n.t("administratio.reconciliation.statut.expense.#{e.status}", default: e.status))
  end

  def recette(r, tx, texte)
    noter(:revenue, r, tx, texte,
          titre: r.name.presence || "–", montant: r.total_incl_vat_cents,
          date: r.date || r.created_at.to_date,
          tiers: r.contact&.display_name.presence || r.shop_sale&.customer_label.presence,
          reference: r.external_ref.presence,
          mots: [ r.name, r.shop_sale&.note ].compact.join(" "),
          solde: r.received? ? (r.received_at || r.date) : nil,
          especes: r.cash?,
          statut: I18n.t("administratio.reconciliation.statut.revenue.#{r.status}", default: r.status))
  end

  def note_km(claim, tx, texte)
    noter(:km, claim, tx, texte,
          titre: "#{claim.reference} · #{claim.period}",
          date: (claim.decided_at || claim.created_at).to_date,
          tiers: claim.requester_name.presence,
          reference: claim.reference,
          mots: claim.journey.to_s,
          statut: I18n.t("administratio.reconciliation.statut.km"),
          bonus: [ 10, I18n.t("administratio.reconciliation.raison.km") ])
  end

  def paiement(payment, tx, texte)
    noter(:payment, payment, tx, texte,
          titre: payment.description,
          date: payment.created_at.to_date,
          tiers: payment.payer_name.presence,
          reference: payment.reference.presence,
          mots: payment.description,
          statut: I18n.t("administratio.reconciliation.statut.payment"),
          bonus: [ 10, I18n.t("administratio.reconciliation.raison.payment") ])
  end

  # Une inscription qui doit au moins le montant reçu, reliée par le NOM de la
  # personne. Un paiement en attente du même montant la représente déjà (famille
  # « paiement ») : pas de doublon.
  def inscription(participant, du, tx, texte)
    montant = tx.amount_cents
    return nil if montant > du
    return nil if participant.payments.any? { _1.status == "pending" && _1.amount_cents == montant }

    partiel = montant < du
    session = participant.bucket&.name.to_s
    nom = participant.contact&.nom_civil.presence
    # Prénom ET nom retrouvés : sinon (un seul mot commun, un nom mal orthographié),
    # la piste reste « probable » : deux inscrit·es peuvent partager un prénom.
    nom_complet = (Texte.new(nom.to_s).mots - texte.mots).empty?
    noter(:inscription, participant, tx, texte,
          titre: session.presence || "Sans session",
          date: nil,
          tiers: nom,
          reference: nil,
          mots: session,
          statut: I18n.t("administratio.reconciliation.statut.inscription", du: eur(du)),
          bonus: [ 10, I18n.t("administratio.reconciliation.raison.#{partiel ? :inscription_partielle : :inscription_solde}",
                              reste: eur(du - montant)) ],
          exige_tiers: true,
          plafond: partiel || !nom_complet ? SUR - 1 : nil)
  end

  def eur(cents) = ActiveSupport::NumberHelper.number_to_currency(cents / 100.0, unit: "€", separator: ",", delimiter: " ", format: "%n %u")

  # Le paiement d'une déclaration tombe autour de son échéance (le 25 du mois qui
  # suit le trimestre) ; la communication de l'État porte rarement plus que « TVA ».
  def declaration(d, tx, texte)
    noter(:vat_declaration, d, tx, texte,
          titre: d.piece_reference,
          date: d.due_on,
          tiers: nil,
          reference: nil,
          mots: "TVA #{d.period.label}",
          statut: I18n.t("administratio.reconciliation.statut.vat_declaration.#{d.to_pay? ? :a_payer : :a_rembourser}"),
          bonus: [ 10, I18n.t("administratio.reconciliation.raison.vat_declaration") ])
  end

  def noter(kind, record, tx, texte, titre:, date:, tiers:, reference:, mots:, statut:, montant: nil,
            solde: nil, especes: false, bonus: nil, exige_tiers: false, plafond: nil)
    t = ->(cle, **vars) { I18n.t("administratio.reconciliation.raison.#{cle}", **vars) }
    montant ||= tx.amount_cents.abs
    ecart_cents = montant - tx.amount_cents.abs
    score = ecart_cents.zero? ? BASE : 10
    raisons = [ ecart_cents.zero? ? t.(:montant) : t.(:montant_proche) ]
    alertes = []

    ecart = date ? (tx.date - date).to_i.abs : nil
    if ecart
      # L'écart se lit déjà à côté de la date de la pièce : il pèse dans le score
      # sans répéter une pastille.
      score += case ecart
      when 0..3 then 30
      when 4..10 then 22
      when 11..31 then 12
      when 32..92 then 0
      when 93..365 then -20
      else -35
      end
    end

    reference_lue = reference && texte.contient_reference?(reference)
    if reference_lue
      score += 45
      raisons << t.(:reference, reference: reference)
    end

    tiers_mots = Texte.new(tiers.to_s).mots
    meme_tiers = tiers_mots.any? && texte.partage?(tiers_mots)
    if meme_tiers
      score += 30
      raisons << t.(:tiers)
    end
    # Un autre montant ne se propose que si quelque chose RELIE la pièce au mouvement.
    return nil unless ecart_cents.zero? || reference_lue || meme_tiers
    return nil if exige_tiers && !meme_tiers

    communs = (Texte.new(mots.to_s).mots - tiers_mots) & texte.mots
    if communs.any?
      score += communs.size >= 2 ? 25 : 15
      raisons << t.(:mots, mots: communs.first(2).join(", "))
    end

    if bonus
      score += bonus.first
      raisons << bonus.last
    end

    if solde
      if (tx.date - solde).to_i.abs <= 7
        score += 5
      else
        score -= 20
        alertes << I18n.t("administratio.reconciliation.alerte.#{kind == :expense ? :deja_payee : :deja_encaissee}",
                          date: solde.strftime("%d/%m/%Y"))
      end
    end

    if especes
      score -= 35
      alertes << I18n.t("administratio.reconciliation.alerte.especes")
    end

    score = [ score, SUR - 1 ].min unless ecart_cents.zero?
    score = [ score, plafond ].min if plafond
    Proposition.new(kind:, record:, titre:, date:, ecart_jours: ecart, tiers:, reference:, statut:,
                    montant_cents: montant, ecart_cents:, raisons:, alertes:, score:)
  end

  # Un texte réduit à ce qui compte pour comparer : minuscules, sans accents,
  # découpé en mots d'au moins trois lettres (ou quatre chiffres), mots vides ôtés.
  class Texte
    attr_reader :mots

    def initialize(brut)
      @plat = I18n.transliterate(brut.to_s).downcase
      @compact = @plat.gsub(/[^a-z0-9]/, "")
      @mots = @plat.scan(/[a-z0-9]+/).select { |m| m.match?(/\A\d+\z/) ? m.size >= 4 : m.size >= 3 }
                   .reject { MOTS_VIDES.include?(_1) }.uniq
    end

    # Un mot du tiers (au moins quatre lettres, ou deux mots plus courts) retrouvé.
    def partage?(autres)
      communs = autres & @mots
      communs.any? { _1.size >= 4 } || communs.size >= 2
    end

    # La référence, débarrassée de sa ponctuation, apparaît dans la communication.
    # Une référence purement numérique doit compter au moins quatre chiffres.
    def contient_reference?(reference)
      ref = I18n.transliterate(reference.to_s).downcase.gsub(/[^a-z0-9]/, "")
      return false if ref.size < 3 || (ref.match?(/\A\d+\z/) && ref.size < 4)
      @compact.include?(ref)
    end
  end
end
