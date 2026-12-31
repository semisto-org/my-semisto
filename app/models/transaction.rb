# Administratio (finances) — une ligne du GRAND LIVRE : un mouvement signé sur un
# compte de trésorerie. Repris de legacy `bank_transactions` (sans synchro bancaire).
# Hub atteint via le compte (scope_regime :hub, via: :cash_account). Le signe de
# `amount_cents` encode le sens : + entrée (crédit) / − sortie (débit).
class Transaction < ApplicationRecord
  require "bigdecimal"
  require "bigdecimal/util"

  STATUSES = %w[unmatched matched ignored].freeze
  SOURCES  = %w[manual cash_expense cash_revenue].freeze
  DIRECTIONS = %w[in out].freeze # UI : entrée(+) / sortie(−)

  belongs_to :cash_account
  scope_regime :hub, via: :cash_account
  has_one :hub, through: :cash_account
  # Rapprochement : rattachement 1:1 à une pièce comptable (dépense OU recette).
  belongs_to :reconciled_document, polymorphic: true, optional: true
  # Priorité 7 — le mouvement vient d'un extrait CODA ; `bank_ref` est son
  # empreinte bancaire (unique par compte), qui empêche un double import.
  belongs_to :coda_import, optional: true
  # Audit comptable 2026-10-20 (priorité 1) — chaque geste sur un mouvement va au
  # journal des pièces ; un mouvement rapproché ne se supprime pas, un mouvement
  # saisi à la main demande un motif (ceux de la caisse suivent leur pièce).
  include FinanceJournaled
  # Audit comptable (priorité 2) — un mouvement d'un exercice clôturé est figé ;
  # seuls son rapprochement et sa note restent libres.
  include FiscalYearGuarded
  FISCAL_FREE_ATTRIBUTES = %w[status reconciled_document_type reconciled_document_id memo bank_ref coda_import_id].freeze

  # `direction` (in/out) : la saisie UI porte un montant POSITIF + un sens ; le signe
  # de `amount_cents` en découle. En lecture, le sens se dérive du signe stocké (pour
  # que l'édition ré-affiche le bon sens sans le stocker en base).
  attr_writer :direction
  before_validation :apply_direction
  # « 1 234,56 », « 12.345,67 » se lisent ; « 1.234 » ou « abc » ne se lisent
  # pas et refusent le mouvement (`montant_illisible`), jamais un montant arrondi.
  include EnteredAmounts

  def direction
    return @direction if @direction.present?
    return "out" if amount_cents.nil?
    amount_cents.negative? ? "out" : "in"
  end

  validates :amount_cents, numericality: { only_integer: true }
  validates :date, presence: true
  validates :status, inclusion: { in: STATUSES }
  validates :source, inclusion: { in: SOURCES }
  validate :amount_not_zero

  scope :recent,  -> { order(date: :desc, id: :desc) }
  scope :credits, -> { where("amount_cents > 0") }
  scope :debits,  -> { where("amount_cents < 0") }
  # « À rapprocher » : mouvements saisis à la main, en attente (les mouvements de caisse
  # générés par une dépense/recette cash sont déjà réglés ; les ignorés sont écartés).
  scope :to_reconcile, -> { where(source: "manual", status: "unmatched", reconciled_document_id: nil) }
  scope :ignored_manual, -> { where(source: "manual", status: "ignored") } # écartés (frais bancaires…)

  def credit? = amount_cents.to_i.positive?
  def debit?  = amount_cents.to_i.negative?

  def reconciled? = reconciled_document_id.present?

  # ── Journal des pièces (FinanceJournaled) ────────────────────────────────────
  def journal_hub_id = cash_account&.hub_id
  def journal_structure_id = cash_account&.structure_id
  def journal_reconciled? = reconciled?
  # Un mouvement de caisse né d'une pièce payée en espèces suit sa pièce.
  def journal_locked? = cash_generated?
  def deletion_reason_required? = source == "manual"

  # ── Verrou d'exercice (FiscalYearGuarded) ─────────────────────────────────
  def fiscal_date = date
  def fiscal_date_was = date_in_database
  def fiscal_free_attributes = FISCAL_FREE_ATTRIBUTES
  def fiscal_structure_id = cash_account&.structure_id
  def fiscal_structure_id_was
    return fiscal_structure_id unless will_save_change_to_cash_account_id? && cash_account_id_in_database
    CashAccount.where(id: cash_account_id_in_database).pick(:structure_id)
  end
  # Généré automatiquement par une dépense/recette payée en espèces (déjà rapproché).
  def cash_generated? = source != "manual"

  # Pièces candidates au rapprochement : même montant EXACT et bon sens (débit ↔ dépense,
  # crédit ↔ recette), non encore réglées. C'est le cœur de la « facilitation » : la
  # correspondance par montant identique rend la plupart des rapprochements en un clic.
  # Rapprochement « parfait » (2026-10-20) : l'ordre vient du moteur de propositions
  # (`Transaction::ProposalsList` — date, référence, contrepartie, statut), qui dit
  # aussi POURQUOI ; cette méthode n'en garde que les pièces, pour l'API.
  def reconciliation_candidates(limit: 6)
    proposals.select(&:document?).first(limit).map(&:record)
  end

  # Toutes les propositions (pièces, notes km, paiements en attente), notées.
  def proposals = Transaction::ProposalsList.for_record(self)

  # Rapproche ce mouvement avec une pièce, et — facilitation — SOLDE la pièce (le
  # mouvement bancaire prouve que l'argent a bougé) : dépense → payée, recette → encaissée,
  # déclaration TVA → payée (ou remboursée) à la date du mouvement.
  def reconcile_with!(document)
    self.class.transaction do
      update!(reconciled_document: document, status: "matched")
      case document
      when Expense
        document.update!(status: "paid", payment_date: document.payment_date || date) unless document.paid?
      when Revenue
        document.update!(status: "received", received_at: document.received_at || date) unless document.received?
      when VatDeclaration
        document.update!(paid_on: date) unless document.paid?
      end
    end
  end

  # Défaire le rapprochement. Quand plus aucun mouvement ne solde la pièce et
  # que son paiement est celui de ce mouvement (même date), la pièce revient à
  # son état d'avant : dépense à payer, recette confirmée, TVA non payée. Un
  # paiement daté d'un exercice clôturé ne se retire pas (verrou d'exercice) :
  # rien ne bouge, `RecordInvalid` sur la pièce.
  def unreconcile!
    record = reconciled_document
    self.class.transaction do
      update!(reconciled_document: nil, status: "unmatched")
      reopen_record!(record) if record
    end
  end

  def reopen_record!(record)
    return if Transaction.where(reconciled_document: record).exists?
    # Une pièce née d'un geste km ou inscription porte un autre paiement (la
    # note km payée, le Payment encaissé) : la rouvrir seule les désaccorderait
    # (double remboursement). Le mouvement redevient à rapprocher, la pièce reste.
    return if record_of_action?(record)

    change = case record
    when Expense then { status: "ready_for_payment", payment_date: nil } if record.paid? && record.payment_date == date
    when Revenue then { status: "confirmed", received_at: nil } if record.received? && record.received_at&.to_date == date
    when VatDeclaration then { paid_on: nil } if record.paid_on == date
    end
    return unless change

    if (fiscal_year = FiscalYear.closed_covering(record.structure_id, date))
      record.errors.add(:base, :fiscal_year_closed_payment, label: fiscal_year.label, structure: fiscal_year.structure.name)
      raise ActiveRecord::RecordInvalid, record
    end
    record.update!(change)
  end
  def record_of_action?(record)
    case record
    when Expense then MileageClaim.exists?(expense_id: record.id)
    when Revenue then %w[inscription cotisation].include?(record.origine_interne)
    else false
    end
  end
  private :reopen_record!, :record_of_action?

  # Payer une note de frais km APPROUVÉE (sa dépense est générée ou soldée, à la
  # date du mouvement) et rapprocher ce mouvement avec elle. Partagé par l'écran
  # de rapprochement et l'API (parité 2026-10-05).
  def reconcile_with_mileage_claim!(claim)
    claim.mark_paid!(on: date)
    reconcile_with!(claim.expense)
  end

  # Encaisser un paiement en attente (inscription Academy / cotisation) : crée la
  # recette correspondante, marque le paiement payé (le payable est notifié par
  # l'invariant modèle) et rapproche ce mouvement. Renvoie la recette. Partagé par
  # l'écran de rapprochement et l'API (parité 2026-10-05).
  def reconcile_with_payment!(payment)
    revenue = nil
    ActiveRecord::Base.transaction do
      membership_fee = payment.membership?
      revenue = cash_account.hub.revenues.create!(
        name: payment.description,
        category: membership_fee ? "Cotisations" : "Formations",
        **payment.revenue_amounts(cash_account.hub),
        status: "received", date: date, received_at: date,
        payment_method: "bank_transfer",
        contact: payment.participant&.contact,
        project: membership_fee ? nil : payment.participant&.bucket,
        registration_income: !membership_fee,
        origine_interne: membership_fee ? "cotisation" : "inscription",
        # Une cotisation va tout entière au fonctionnement de l'ASBL (Michael, 2026-10-21).
        contribution_cents: membership_fee ? payment.amount_cents : 0
      )
      payment.mark_paid!(payment_method: "transfer")
      reconcile_with!(revenue)
    end
    revenue
  end

  # 2026-12-04 — encaisser un virement reçu pour une INSCRIPTION qui a un solde
  # dû mais aucun paiement en attente de ce montant (virement direct, sans lien
  # de paiement) : le paiement du montant reçu est posé (acompte s'il n'y a rien
  # encore, solde sinon), puis encaissé comme un autre (`reconcile_with_payment!`).
  # Un paiement en attente du même montant est réutilisé plutôt que doublé.
  def reconcile_with_registration!(participant)
    du = participant.expected_cents - participant.paid_cents
    unless credit? && amount_cents.to_i.positive? && amount_cents <= du
      errors.add(:base, I18n.t("administratio.reconciliation.erreur.inscription_montant"))
      raise ActiveRecord::RecordInvalid, self
    end

    ActiveRecord::Base.transaction do
      reconcile_with_payment!(payment_for_registration!(participant, amount_cents))
    end
  end

  # 2026-12-29 (Michael): ONE transfer that pays SEVERAL registrations of the same
  # activity. `shares` is [[participant, cents], ...]: the shares add up to the
  # movement exactly, and none exceeds what the registration still owes. Each
  # registration gets its own paid Payment (its payment plan follows); the books get
  # ONE revenue of the transfer's amount, since a movement settles one piece, and its
  # notes say who paid what.
  #
  # Everything is read again under lock: two clicks, or a payment that came in
  # meanwhile, never cash the same money twice.
  def reconcile_with_registrations!(shares)
    ActiveRecord::Base.transaction do
      lock!
      refuse_shares!(:movement_unavailable) if reconciled? || cash_generated? || !credit?
      # Always in the same order, so that two people reconciling cannot deadlock.
      shares = shares.sort_by { |participant, _| participant.id }.each { |participant, _| participant.lock! }
      check_shares!(shares)

      payments = shares.map { |participant, cents| payment_for_registration!(participant, cents) }
      revenue = registrations_revenue!(shares, payments)
      payments.each { |payment| payment.mark_paid!(payment_method: "transfer") }
      reconcile_with!(revenue)
      revenue
    end
  end

  # Montant en euros, TOUJOURS positif en affichage (le sens est porté par `direction`).
  # Le setter accepte une chaîne FR (« 12,50 ») et stocke une magnitude en cents ; le
  # signe est appliqué par `apply_direction` avant validation.
  def amount_euros = amount_cents ? (amount_cents.abs / 100.0) : nil

  # Lu par `EnteredAmount` (« 1 234,56 », « 12.345,67 ») : une saisie qui ne se
  # lit pas (« 12,345 », « abc ») garde le montant d'avant et se refuse sous
  # `montant_illisible`, jamais arrondie ni mise à zéro en silence.
  def amount_euros=(value)
    cents = read_amount(:amount_euros, value)
    return self.amount_cents = nil if value.blank?
    self.amount_cents = cents.abs if cents
  end

  private

  # The payment this money settles: a pending one of the same amount if there is
  # one (never doubled), a new one otherwise.
  def payment_for_registration!(participant, cents)
    partial = cents < participant.expected_cents - participant.paid_cents
    participant.payments.find_by(status: "pending", amount_cents: cents) ||
      participant.payments.create!(amount_cents: cents, status: "pending",
                                   kind: participant.paid_cents.zero? && partial ? "deposit" : "balance")
  end

  def check_shares!(shares)
    people = shares.map(&:first)
    refuse_shares!(:registrations_missing) if shares.empty? || people.uniq.size != people.size
    refuse_shares!(:registrations_other_session) if people.map { _1.bucket&.id }.uniq.size > 1
    refuse_shares!(:registration_cancelled) if people.any? { !_1.alive? }
    refuse_shares!(:share_not_positive) unless shares.all? { |_, cents| cents.positive? }
    refuse_shares!(:share_above_due) if shares.any? { |person, cents| cents > person.expected_cents - person.paid_cents }
    refuse_shares!(:shares_total) if shares.sum(&:last) != amount_cents
  end

  def refuse_shares!(reason)
    errors.add(:base, reason, message: I18n.t("administratio.reconciliation.erreur.#{reason}"))
    raise ActiveRecord::RecordInvalid, self
  end

  def registrations_revenue!(shares, payments)
    hub = cash_account.hub
    session = shares.first.first.bucket
    names = shares.map { |person, _| person.contact&.civil_name.presence || "Sans nom" }
    hub.revenues.create!(
      name: "#{payments.first.description} (#{names.join(", ")})",
      category: "Formations",
      **payments.first.revenue_amounts(hub, cents: amount_cents),
      status: "received", date: date, received_at: date, payment_method: "bank_transfer",
      contact: payer_among(shares), project: session,
      registration_income: true, origine_interne: "inscription",
      notes: shares.zip(names).map { |(_, cents), name| ERB::Util.h("#{name} : #{format("%.2f", cents / 100.0).tr(".", ",")} €") }.join("<br>")
    )
  end

  # The client of the shared revenue: the registered person the transfer names best
  # (then the one who owes most). Nobody named: no client rather than a wrong one.
  def payer_among(shares)
    return shares.first.first.contact if shares.one?

    words = Transaction::ProposalsList::TextItem.new([ counterpart, memo ].compact.join(" ")).words
    scored = shares.map { |person, cents| [ (Transaction::ProposalsList::TextItem.new(person.contact&.civil_name.to_s).words & words).size, cents, person ] }
    best = scored.max_by { |common, cents, _| [ common, cents ] }
    best.first.positive? ? best.last.contact : nil
  end

  # Applique le sens (in/out) à la magnitude. Cohérent aussi quand le bookkeeper pose
  # un `amount_cents` déjà signé : le sens dérivé du signe le laisse inchangé.
  def apply_direction
    return if amount_cents.nil?
    self.amount_cents = amount_cents.abs * (direction == "out" ? -1 : 1)
  end

  def amount_not_zero
    return if amount_cents.nil? # déjà signalé par numericality
    errors.add(:amount_cents, I18n.t("administratio.transactions.err_zero", default: "ne peut pas être nul")) if amount_cents.zero?
  end
end
