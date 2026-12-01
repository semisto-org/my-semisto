# Academy (2026-10-22) — UN SONDAGE de la coordination Academy.
#
# Deux sortes (`kind`) :
#   • dates     — des créneaux (`PollItem` daté) ; chacun répond oui, peut-être
#                 (si nécessaire) ou non sur chaque créneau, comme sur Doodle ;
#   • questions — une ou plusieurs questions ouvertes, réponses en texte libre.
#
# Réglage hub-scopé (patron PromoCode/ExperienceSlot, ISC-204), PAS un
# recordable : un sondage n'appartient à aucun projet (Michael, 2026-10-21 :
# « les sondages vivent à part, dans leur onglet Academy »).
#
# N'IMPORTE QUI RÉPOND par le lien ouvert `/poll/:token`, en donnant son nom
# seul (pas d'email, Michael 2026-10-21). Un membre connecté est reconnu sans
# rien taper. Les membres INVITÉS (`PollInvitation`, choisis par la
# coordination) voient un rappel dans My Semisto tant qu'ils n'ont pas répondu.
# Le tableau des réponses est visible de tous les répondants (Doodle).
#
# Clôture : à la main (`close!`), ou d'elle-même le lendemain de `closes_on`.
class Poll < ApplicationRecord
  KINDS = %w[dates questions].freeze
  STATUSES = %w[open closed].freeze
  EDITABLE_ATTRIBUTES = %i[kind title description closes_on].freeze

  belongs_to :hub
  scope_regime :hub # ISC-204
  belongs_to :created_by, class_name: "User", optional: true

  has_many :items, -> { order(:position, :id) }, class_name: "PollItem", inverse_of: :poll, dependent: :destroy
  has_many :responses, -> { order(:created_at, :id) }, class_name: "PollResponse", inverse_of: :poll, dependent: :destroy, validate: false
  has_many :invitations, class_name: "PollInvitation", inverse_of: :poll, dependent: :delete_all
  has_many :invited_members, through: :invitations, source: :member

  normalizes :title, with: ->(t) { t.to_s.strip }

  before_validation :ensure_token, on: :create

  validates :title, presence: true, length: { maximum: 200 }
  validates :kind, inclusion: { in: KINDS }
  validates :status, inclusion: { in: STATUSES }
  validates :token, presence: true
  validate :kind_frozen_once_answered

  scope :recent_first, -> { order(created_at: :desc, id: :desc) }
  # Ouvert = pas clôturé à la main ET pas passé sa date limite.
  scope :open_now, -> { where(status: "open").where("closes_on IS NULL OR closes_on >= ?", Date.current) }

  def dates? = kind == "dates"
  def questions? = kind == "questions"

  # La date limite passée ferme le sondage sans geste : on le lit à côté du statut.
  def open?(today = Date.current) = status == "open" && (closes_on.nil? || closes_on >= today)
  def closed? = !open?

  def close!
    update!(status: "closed", closed_at: Time.current)
  end

  # Rouvrir efface une date limite passée : sinon le sondage resterait fermé.
  def reopen!
    attrs = { status: "open", closed_at: nil }
    attrs[:closes_on] = nil if closes_on && closes_on < Date.current
    update!(attrs)
  end

  # Enregistre le sondage, ses créneaux ou questions et ses invités en une fois
  # — l'écran et l'API passent tous deux par ici. `rows` : des hashes (id, date,
  # start_time, end_time, label) dans l'ordre voulu ; une ligne vide est
  # ignorée, une ligne absente est retirée (avec ses réponses). `member_ids` nil
  # laisse les invités tels quels. Rend true, ou false avec les erreurs posées.
  def apply(attributes = {}, rows: nil, member_ids: nil)
    assign_attributes(attributes)
    transaction do
      save!
      sync_items!(rows) unless rows.nil?
      sync_invitations!(member_ids) unless member_ids.nil?
      if items.reload.none?
        errors.add(:base, dates? ? :no_dates : :no_questions)
        raise ActiveRecord::Rollback
      end
    end
    errors.empty?
  rescue ActiveRecord::RecordInvalid => e
    e.record.errors.full_messages.each { |m| errors.add(:base, m) } unless e.record == self
    false
  end

  def to_param = id.to_s

  # Les sondages ouverts où ce membre est invité et n'a pas encore répondu.
  def self.awaiting(member)
    return none unless member

    open_now.where(id: PollInvitation.where(member_id: member.id).select(:poll_id))
            .where.not(id: PollResponse.where(member_id: member.id).select(:poll_id))
            .order(:closes_on, :created_at)
  end

  # Les membres candidats à l'invitation : ceux rattachés au hub.
  def self.invitable_members(hub)
    Member.where(id: hub.member_enrollments.select(:member_id)).order(Arel.sql("lower(coalesce(name, email))"))
  end

  # Le décompte d'un créneau : { "yes" => n, "maybe" => n, "no" => n }.
  def tally
    counts = PollAnswer.joins(:poll_response).where(poll_responses: { poll_id: id })
                       .where.not(choice: nil).group(:poll_item_id, :choice).count
    items.to_h do |item|
      [ item.id, PollAnswer::CHOICES.to_h { |c| [ c, counts[[ item.id, c ]].to_i ] } ]
    end
  end

  # Les créneaux en tête : le plus de « oui », puis le plus de « peut-être ».
  # Vide tant que personne n'a dit oui ni peut-être.
  def best_item_ids(counts = tally)
    scored = counts.transform_values { |c| [ c["yes"], c["maybe"] ] }
    top = scored.values.max
    return [] if top.nil? || top == [ 0, 0 ]

    scored.select { |_, score| score == top }.keys
  end

  private

  def sync_items!(rows)
    kept = []
    Array(rows).each_with_index do |row, index|
      row = row.to_h.symbolize_keys
      next if dates? ? row[:date].blank? : row[:label].to_s.strip.blank?

      item = (row[:id].present? && PollItem.find_by(id: row[:id], poll_id: id)) || PollItem.new(poll: self)
      item.update!(position: index, date: (dates? ? row[:date] : nil), start_time: row[:start_time].to_s,
                   end_time: row[:end_time].to_s, label: row[:label].to_s)
      kept << item.id
    end
    PollItem.where(poll_id: id).where.not(id: kept).destroy_all
  end

  def sync_invitations!(member_ids)
    wanted = self.class.invitable_members(hub).where(id: Array(member_ids).compact_blank).pluck(:id)
    invitations.where.not(member_id: wanted).delete_all
    (wanted - invitations.pluck(:member_id)).each { |member_id| invitations.create!(member_id: member_id) }
  end

  def ensure_token
    self.token ||= SecureRandom.alphanumeric(12)
  end

  def kind_frozen_once_answered
    return unless persisted? && will_save_change_to_kind? && responses.exists?

    errors.add(:kind, :frozen_once_answered)
  end
end
