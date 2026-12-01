# Semisto Experience (2026-10-07) — UNE PROPOSITION d'un formateur sur une date.
#
# Le formateur la dépose depuis son lien personnel : contenu, maximum de
# participants, frais prévus, mode de rémunération (facture ou volontariat) et
# son accord avec la convention en vigueur (version gardée, horodatée).
# Convention v2 (2026-10-12) : le prix (50 € TVAC) et le minimum de
# participants sont fixés par Semisto, pas par le formateur ; sous le minimum,
# la coordination est alertée et décide d'annuler (Experience::Cancellation).
#
# Plusieurs formateurs peuvent proposer sur la même date ; la coordination
# en RETIENT une (`select!`). Ce geste crée la session (projet kind academy
# sous le type Experience), sa séance à la date et à l'heure du créneau, son
# outil « Formation » au prix proposé, et attribue la date. Les autres
# propositions de la date sont déclinées.
#
# Statuts : submitted (déposée) · selected (retenue) · declined (non retenue) ·
# withdrawn (retirée par le formateur).
class ExperienceProposal < ApplicationRecord
  STATUSES = %w[submitted selected declined withdrawn].freeze
  # Une session Experience se facture à 21 % de TVA (test du 2026-10-12).
  EXPERIENCE_VAT_RATE = 21
  # Le prix fixe d'une place Semisto Experience, TVA comprise (Michael, 2026-10-12).
  FIXED_PRICE_CENTS = 5000
  # Le minimum de participants que Semisto pose d'office ; la coordination l'ajuste.
  DEFAULT_MIN_PARTICIPANTS = 6
  # Facture (indépendant·e, société) ou volontariat (indemnité légale + solde en Semos).
  BILLING_MODES = %w[invoice volunteer].freeze
  # L'alerte « minimum pas atteint » part sept jours avant : le temps de décider
  # et de prévenir les inscrits au plus tard cinq jours avant (convention v2, art. 7).
  MIN_ALERT_DAYS_BEFORE = 7
  # Ce que le formulaire public laisse écrire.
  EDITABLE_ATTRIBUTES = [ :experience_slot_id, :title, :summary, :program, :what_to_bring,
                          :max_participants, :billing_mode, :billing_name, :billing_number,
                          :show_email, :public_phone, { planned_costs: %i[label amount_euros] } ].freeze
  # Ce que la coordination règle sur une proposition.
  COORDINATION_ATTRIBUTES = %i[min_participants].freeze

  belongs_to :hub
  scope_regime :hub # ISC-204
  belongs_to :experience_slot
  belongs_to :experience_trainer
  belongs_to :experience_agreement
  belongs_to :project, optional: true
  belongs_to :decided_by, class_name: "User", optional: true

  scope :live, -> { where(status: %w[submitted selected]) }
  scope :recent_first, -> { order(created_at: :desc) }

  normalizes :title, :billing_name, :billing_number, :public_phone, with: ->(v) { v.to_s.strip }

  validates :title, presence: true, length: { maximum: 120 }
  validates :summary, presence: true
  validates :status, inclusion: { in: STATUSES }
  validates :min_participants, numericality: { only_integer: true, greater_than: 0 }
  validates :max_participants, numericality: { only_integer: true, greater_than: 0 }
  validates :price_cents, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validates :billing_mode, inclusion: { in: BILLING_MODES }
  validates :billing_name, presence: true
  validates :billing_number, presence: true, if: :invoice?
  validates :agreement_accepted_at, presence: true
  validate :max_not_below_min
  before_validation :semisto_terms, on: :create
  validate :slot_accepts_proposals, on: :create
  validate :same_hub

  class NotSelectable < StandardError; end

  def submitted? = status == "submitted"
  def selected? = status == "selected"
  def declined? = status == "declined"
  def invoice? = billing_mode == "invoice"
  def volunteer? = billing_mode == "volunteer"
  def editable_by_trainer? = submitted? && experience_slot.accepting_proposals?

  def price_euros = price_cents.to_i / 100.0
  def price_euros=(value)
    self.price_cents = (value.to_s.tr(",", ".").to_d * 100).round if value.present?
  end

  # Frais prévus : [{ "label", "amount_cents" }]. Le formulaire envoie des euros.
  def planned_costs = Array(self[:planned_costs]).map { |c| c.to_h.stringify_keys }
  def planned_costs=(rows)
    rows = rows.values if rows.respond_to?(:values) && !rows.is_a?(Array)
    self[:planned_costs] = Array(rows).filter_map do |row|
      row = row.to_h.stringify_keys
      label = row["label"].to_s.strip
      cents = row["amount_cents"] || (row["amount_euros"].present? ? (row["amount_euros"].to_s.tr(",", ".").to_d * 100).round : nil)
      next if label.blank? && cents.to_i.zero?

      { "label" => label, "amount_cents" => cents.to_i }
    end
  end

  def planned_costs_cents = planned_costs.sum { |c| c["amount_cents"].to_i }

  # Accepter la convention EN VIGUEUR : on garde la version et l'heure.
  def accept_agreement!(agreement)
    self.experience_agreement = agreement
    self.agreement_accepted_at = Time.current
  end

  def withdraw!
    raise NotSelectable unless submitted?

    update!(status: "withdrawn")
  end

  # Retenir CETTE proposition : crée la session et attribue la date. Refusé si
  # la date est déjà attribuée ou si la proposition n'est plus déposée.
  # L'adhésion à l'ASBL ne bloque plus (Michael, 2026-10-12) : elle se règle
  # par ailleurs ; la fiche affiche seulement « Pas encore membre ».
  # Les sessions retenues, pas annulées, qui ont lieu dans les sept jours et
  # dont la coordination n'a pas encore été alertée (Experience::MinAlert).
  def self.due_for_min_alert(today = Date.current)
    where(status: "selected", cancelled_at: nil, below_min_alerted_at: nil).where.not(project_id: nil)
      .joins(:experience_slot)
      .where(experience_slots: { date: today..(today + MIN_ALERT_DAYS_BEFORE) })
  end

  def cancellable? = selected? && !cancelled? && project.present?

  def cancelled? = cancelled_at.present?
  def registered_count = project ? ExperienceBroadcast.recipients(project).size : 0
  def below_min? = registered_count < min_participants.to_i

  def select!(by:)
    # Une proposition déclinée se retient encore si l'on change d'avis (test
    # du 2026-10-12) ; une retirée ou déjà retenue, non.
    raise NotSelectable, :not_submitted unless submitted? || declined?
    raise NotSelectable, :slot_taken if experience_slot.project_id.present?

    transaction do
      activity = create_session!(by)
      update!(status: "selected", project: activity, decided_at: Time.current, decided_by: by)
      experience_slot.update!(status: "assigned", project: activity)
      experience_slot.experience_proposals.where(status: "submitted").where.not(id: id)
                     .update_all(status: "declined", decided_at: Time.current, decided_by_id: by.id, updated_at: Time.current)
      activity
    end.tap { Experience::MembershipRequest.new(experience_trainer).call }
  end

  private

  def create_session!(by)
    slot = experience_slot
    activity = hub.projects.create!(
      name: title, description: ERB::Util.html_escape(summary).gsub("\n", "<br>"),
      kind: "academy", academy_status: "planned", creator: by, vat_rate: EXPERIENCE_VAT_RATE,
      training_type: slot.training_type, training_location: slot.training_location,
      max_participants: max_participants, facilitator_ids: [ experience_trainer.contact_id ]
    )
    activity.project_memberships.find_or_create_by!(user: by)
    activity.apply_template!(creator: by)
    list = activity.participant_list_root(creator: by)
    # Paiement intégral à l'inscription : pas d'acompte (test du 2026-10-12).
    list.recordable.update_base_price!({ price_euros: price_euros.to_s, deposit_euros: "0" }, creator: by)

    Recording.compose!(bucket: activity, creator: by, parent: activity.schedule_root!(creator: by),
                       recordable: ScheduleEntry.new(starts_at: slot.starts_at, ends_at: slot.ends_at,
                                                     location: slot.training_location&.name, all_day: false,
                                                     facilitator_ids: [ experience_trainer.contact_id ]),
                       title: title)
    activity
  end

  # Les conditions que Semisto fixe (convention v2) : le prix, et le minimum
  # d'office tant que la coordination ne l'a pas réglé.
  def semisto_terms
    self.price_cents = FIXED_PRICE_CENTS
    self.min_participants ||= DEFAULT_MIN_PARTICIPANTS
  end

  def max_not_below_min
    return if min_participants.blank? || max_participants.blank?

    errors.add(:max_participants, :below_min, min: min_participants) if max_participants < min_participants
  end

  def slot_accepts_proposals
    errors.add(:experience_slot, :not_accepting) if experience_slot && !experience_slot.accepting_proposals?
  end

  def same_hub
    [ experience_slot, experience_trainer, experience_agreement ].compact.each do |rec|
      errors.add(:base, :foreign) if rec.hub_id != hub_id
    end
  end
end
