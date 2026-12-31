# L'ÉCHÉANCIER D'UNE INSCRIPTION (ISC-437, repris le 2026-10-20).
#
# La coordination accepte qu'une personne paie en plusieurs fois — « 120 € tout
# de suite, 400 € le 5 décembre, 200 € le 5 février, 180 € le 5 mars ». Le plan
# porte ces échéances, et chacune est SUIVIE sans travail de saisie :
#
#   • chaque échéance encore due reçoit un Payment EN ATTENTE de son montant. Il
#     a son lien de paiement (`/pay/:token`), et le Rapprochement bancaire le
#     propose tout seul quand le virement du même montant arrive ;
#   • la coordination peut aussi la cocher « payée » d'un clic (`mark_paid!`) ;
#   • un paiement encodé à part (« Encoder un paiement reçu ») n'est pas perdu :
#     ce qui a été encaissé HORS des échéances les couvre dans l'ordre
#     (`covered_cents`), et leurs Payments en attente devenus inutiles se
#     retirent (`resync_pending_payments!`).
#
# Les rappels (J-7 avant l'échéance, J+3 après si rien n'est arrivé) partent du
# job quotidien `AcademyLifecycleEmailsJob`, copie à formations@semisto.org.
class PaymentPlan < ApplicationRecord
  belongs_to :participant
  has_many :payment_installments, -> { order(:position, :id) }, dependent: :destroy, inverse_of: :payment_plan

  class Invalid < StandardError; end

  def total_cents = payment_installments.sum(&:amount_cents)

  # ── PAYER EN PLUSIEURS FOIS, EN SELF-SERVICE (2026-12-16) ─────────────────
  #
  # Quand la session l'autorise (`Project#installments_allowed`), la personne
  # choisit elle-même, au formulaire d'inscription, de payer en mensualités :
  # 2 à 6, jamais moins de 50 € chacune, la première tout de suite (c'est elle
  # qui réserve la place), les suivantes le même jour des mois suivants,
  # prélevées automatiquement sur la carte ou le compte enregistré au premier
  # paiement (`Academio::InstallmentDebits`). Règles décidées par Michael le
  # 2026-12-16 : 6 mois au plus quoi qu'il arrive, et une mensualité qui ne
  # passe pas reste due (relances, alerte à la coordination, la place n'est
  # jamais retirée).
  SELF_SERVICE_MAX_COUNT = 6
  SELF_SERVICE_MIN_CENTS = 50_00

  # Combien de mensualités un montant permet : 6 au plus, 50 € chacune au moins.
  # Moins de 2 = pas d'étalement possible.
  def self.self_service_max_count(total_cents)
    [ SELF_SERVICE_MAX_COUNT, total_cents.to_i / SELF_SERVICE_MIN_CENTS ].min
  end

  # Le calendrier qu'affiche le formulaire et que pose l'inscription : des
  # mensualités égales en euros ronds, l'écart d'arrondi sur la première, le même
  # jour du mois (un 31 tombe le dernier jour d'un mois plus court). Le
  # formulaire refait ce calcul en JavaScript (`registration_form_controller`).
  def self.self_service_rows(total_cents, count, start: Date.current)
    total = total_cents.to_i
    count = count.to_i
    base = (total / count / 100) * 100
    Array.new(count) do |i|
      { label: I18n.t("echeancier.labels.monthly", n: i + 1, count: count),
        amount_cents: i.zero? ? total - base * (count - 1) : base,
        due_on: start >> i }
    end
  end

  # Pose l'échéancier né du formulaire. `already_paid_cents` : ce qui est déjà
  # réglé à l'inscription (un bon cadeau) entre comme une première ligne sans
  # date, couverte d'office, pour que les mensualités ne couvrent que le reste.
  def self.define_self_service!(participant, count:, amount_cents:, already_paid_cents: 0, start: Date.current)
    max = self_service_max_count(amount_cents)
    raise Invalid, I18n.t("echeancier.errors.self_service_count", max: max) unless max >= 2 && count.to_i.between?(2, max)

    rows = self_service_rows(amount_cents, count, start: start)
    if already_paid_cents.to_i.positive?
      rows.unshift({ label: I18n.t("echeancier.labels.already_paid"), amount_cents: already_paid_cents.to_i, due_on: nil })
    end
    plan = define!(participant, rows)
    plan.update!(self_service: true, commitment_accepted_at: Time.current)
    plan
  end

  # Prélèvement automatique en place : un moyen de paiement enregistré chez Stripe.
  def auto_debit? = self_service? && stripe_payment_method_id.present? && stripe_customer_id.present?

  # La première mensualité encore due (celle que le formulaire fait payer).
  def first_due_installment = payment_installments.find { |i| i.due_on.present? && !i.paid? }

  def outstanding_cents = total_cents - participant.paid_cents

  # Ce qui couvre chaque échéance, en cents — { installment_id => cents }.
  #
  # Une échéance dont le Payment est encaissé est couverte en entier. L'argent
  # encaissé AUTREMENT (un acompte payé au formulaire, un virement encodé à la
  # main) se verse ensuite sur les échéances restantes, dans l'ordre : c'est ce
  # qu'on attend d'un échéancier, la plus ancienne d'abord.
  def covered_cents
    @covered_cents ||= begin
      installments = payment_installments.to_a
      linked = installments.select { |i| i.payment&.paid? }
      pool = participant.paid_cents - linked.sum { |i| i.payment.amount_cents.to_i }
      installments.to_h do |i|
        if i.payment&.paid?
          [ i.id, i.amount_cents ]
        else
          take = pool.clamp(0, i.amount_cents)
          pool -= take
          [ i.id, take ]
        end
      end
    end
  end

  def reset_coverage! = @covered_cents = nil

  # La prochaine échéance qui attend de l'argent (la plus ancienne non soldée).
  def next_due_installment = payment_installments.find { |i| !i.paid? }

  def overdue?(today = Date.current) = payment_installments.any? { |i| i.overdue?(today) }

  # Pose (ou remplace) l'échéancier : une liste d'échéances { label, amount_cents,
  # due_on } dans l'ordre où elles tombent. Partagé par l'écran
  # (`PaymentPlansController`) et l'API. Rend le plan.
  #
  # Remplacer, c'est repartir de ce qu'on vient de dire : les Payments EN ATTENTE
  # de l'inscription sont retirés (ceux de l'ancien plan comme l'acompte réclamé
  # par le formulaire — le nouveau plan les remplace), sauf ceux qu'un paiement
  # Stripe est peut-être en train de régler. Ce qui est déjà ENCAISSÉ ne bouge
  # pas : il couvre les nouvelles échéances dans l'ordre.
  def self.define!(participant, rows)
    rows = Array(rows).map(&:to_h).map(&:symbolize_keys).select { |r| r[:amount_cents].to_i.positive? }
    raise Invalid, I18n.t("echeancier.errors.empty") if rows.empty?

    transaction do
      plan = participant.payment_plan || create!(participant: participant)
      participant.payments.where(status: "pending", stripe_checkout_session_id: nil).destroy_all
      plan.payment_installments.destroy_all
      rows.each_with_index do |row, index|
        plan.payment_installments.create!(
          position: index, amount_cents: row[:amount_cents].to_i, due_on: row[:due_on].presence,
          label: row[:label].presence || default_label(index, rows.size)
        )
      end
      plan.reload
      plan.open_pending_payments!
      plan
    end
  end

  # Ancienne forme (acompte + solde), gardée pour l'API publiée.
  def self.replace_for!(participant, deposit_euros:, deposit_due_on:, balance_euros:, balance_due_on:)
    define!(participant, [
      { label: I18n.t("echeancier.labels.deposit"), amount_cents: euros_to_cents(deposit_euros), due_on: deposit_due_on },
      { label: I18n.t("echeancier.labels.balance"), amount_cents: euros_to_cents(balance_euros), due_on: balance_due_on }
    ])
  end

  # « Acompte », « Échéance 2 », …, « Solde » — ce qu'une personne lit dans
  # l'e-mail quand la coordination n'a rien précisé.
  def self.default_label(index, count)
    return I18n.t("echeancier.labels.deposit") if index.zero? && count > 1
    return I18n.t("echeancier.labels.balance") if index == count - 1 && count > 1

    I18n.t("echeancier.labels.nth", n: index + 1)
  end

  # A typed amount in euros, read by the shared `EnteredAmount`: « 1.234 » is
  # not 1,23 € and « abc » is not 0. Unreadable gives nil, for the caller to
  # refuse.
  def self.euros_to_cents(value) = EnteredAmount.cents(value)

  INT4_MAX = 2_147_483_647

  # The rows a person typed (v1 form or API), read once for both. Each row is
  # `{ amount_euros | amount_cents, due_on, label }`. A row left entirely
  # blank is skipped (the v1 editor starts with two). Anything else that does
  # not read is refused with the row and the field named, never dropped:
  # `RowInvalid#row` is the 0-based index, `#field` is :amount or :due_on.
  class RowInvalid < Invalid
    attr_reader :row, :field

    def initialize(message, row:, field:)
      super(message)
      @row = row
      @field = field
    end
  end

  def self.read_rows(list)
    list.each_with_index.filter_map do |raw, index|
      row = raw.to_h.symbolize_keys
      given = ->(key) { !row[key].to_s.strip.empty? }
      next nil unless given.(:amount_cents) || given.(:amount_euros) || given.(:due_on) || given.(:label)

      n = index + 1
      refuse = ->(key, field) { raise RowInvalid.new(I18n.t("echeancier.errors.#{key}", n: n), row: index, field: field) }
      cents =
        if given.(:amount_cents)
          value = row[:amount_cents]
          value.is_a?(Integer) || value.to_s.strip.match?(/\A\d+\z/) ? value.to_s.strip.to_i : refuse.(:amount_unreadable, :amount)
        elsif given.(:amount_euros)
          euros_to_cents(row[:amount_euros]) || refuse.(:amount_unreadable, :amount)
        else
          refuse.(:amount_missing, :amount)
        end
      refuse.(:amount_not_positive, :amount) unless cents.positive?
      refuse.(:amount_too_big, :amount) if cents > INT4_MAX

      due_on = given.(:due_on) ? (Date.iso8601(row[:due_on].to_s.strip) rescue refuse.(:date_unreadable, :due_on)) : nil

      { label: row[:label].to_s.strip.presence, amount_cents: cents, due_on: due_on }
    end
  end

  # Chaque échéance encore due reçoit son Payment en attente, du montant qui
  # reste à couvrir — c'est lui que le lien de paiement et le Rapprochement
  # bancaire encaisseront.
  def open_pending_payments!
    reset_coverage!
    payment_installments.each do |i|
      next if i.paid? || i.payment&.status == "pending"

      kind = i.position.zero? && payment_installments.size > 1 ? "deposit" : "balance"
      i.update!(payment: participant.payments.create!(amount_cents: i.remaining_cents, status: "pending", kind: kind))
    end
  end

  # La forme API du plan — servie par la lecture (`GET /payments/plans`) et par
  # chaque geste d'écriture.
  def api_payload(today = Date.current)
    {
      id: id, participant_id: participant_id,
      total_cents: total_cents, outstanding_cents: outstanding_cents,
      self_service: self_service, auto_debit: auto_debit?, payment_method_label: payment_method_label,
      commitment_accepted_at: commitment_accepted_at,
      installments: payment_installments.map { |i|
        { id: i.id, position: i.position, label: i.label, due_on: i.due_on, amount_cents: i.amount_cents,
          covered_cents: i.covered_cents, remaining_cents: i.remaining_cents, state: i.state(today).to_s,
          payment_id: i.payment_id, marked_paid_at: i.marked_paid_at,
          debit_status: i.debit_status, debit_attempts: i.debit_attempts, debit_failure_reason: i.debit_failure_reason }
      }
    }
  end

  # Envoie l'échéancier à la personne, avec une ligne MANUELLE au journal — la
  # trace d'abord, l'envoi ensuite (#1170). false sans e-mail.
  def deliver_to_participant!
    return false if participant.contact&.email.blank? || participant.status == "cancelled"

    AcademyEmailDelivery.record_manual!(participant: participant, kind: "payment_plan")
    AcademyMailer.payment_plan(self).deliver_later
    true
  end

  # Retire l'échéancier : ses paiements en attente partent avec lui (sauf un
  # paiement Stripe en cours) ; ce qui est encaissé reste encaissé.
  def remove!
    transaction do
      payment_installments.each do |i|
        i.payment.destroy! if i.payment&.status == "pending" && i.payment.stripe_checkout_session_id.blank?
      end
      destroy!
    end
  end

  # Un paiement vient d'être encaissé : les Payments en attente des échéances
  # désormais couvertes ne réclament plus rien, et ceux d'une échéance couverte
  # en partie ne réclament plus que le reste. Ceux qu'un paiement Stripe est
  # peut-être en train de régler ne sont jamais touchés.
  def resync_pending_payments!
    reset_coverage!
    payment_installments.each do |i|
      pay = i.payment
      next unless pay&.status == "pending" && pay.stripe_checkout_session_id.blank?
      # Un prélèvement SEPA en cours porte son PaymentIntent : il peut encore aboutir.
      next if i.debit_status == "processing"

      if i.paid?
        i.update!(payment: nil)
        pay.destroy!
      elsif pay.amount_cents != i.remaining_cents
        pay.update!(amount_cents: i.remaining_cents)
      end
    end
    reset_coverage!
  end
end
