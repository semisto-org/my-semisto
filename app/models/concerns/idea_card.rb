# The card of an idea (Michael, 2027-01-02): seven questions, each answered when
# it comes, until the idea is ready to become an activity. An idea waits in
# `reserve`, is worked on `in_progress` (three at a time at most, with someone who
# carries it), is `launched` once a session was created from it, or `set_aside`
# when it is not an activity. Nothing is deleted by changing stage.
module IdeaCard
  extend ActiveSupport::Concern

  STAGES = %w[reserve in_progress launched set_aside].freeze
  MAX_IN_PROGRESS = 3
  THEMES = %w[skills visits families professionals gatherings].freeze
  # In the order they are asked.
  QUESTIONS = %w[venue period audience takeaways program facilitators price].freeze
  MAX_MOMENTS = 100

  # What the screen and the API may write, besides IdeaNote::EDITABLE_ATTRIBUTES.
  CARD_ATTRIBUTES = %i[stage theme period audience takeaways facilitators_note duration_days max_participants
                       owner_id training_type_id training_location_id].freeze

  included do
    belongs_to :owner, class_name: "User", optional: true
    belongs_to :training_type, optional: true
    belongs_to :training_location, optional: true
    has_many :projects, dependent: :nullify
    has_one :interest_test, dependent: :destroy

    has_rich_text :audience
    has_rich_text :takeaways

    normalizes :period, :facilitators_note, with: ->(v) { v.squish }
    normalizes :theme, with: ->(v) { v.presence }

    validates :stage, inclusion: { in: STAGES }
    validates :theme, inclusion: { in: THEMES }, allow_nil: true
    validates :period, :facilitators_note, length: { maximum: 250 }
    validates :duration_days, numericality: { only_integer: true, in: 1..Academio::NewSession::MAX_DAYS }
    validates :max_participants, numericality: { only_integer: true, greater_than_or_equal_to: 0 }, allow_nil: true
    validate :room_in_progress, if: -> { will_save_change_to_stage? && in_progress? }
    validate :references_of_the_hub
    validate :program_is_readable, if: :will_save_change_to_program?

    scope :kept, -> { where.not(stage: "set_aside") }
  end

  def in_progress? = stage == "in_progress"

  def facilitator_ids = Array(self[:facilitator_ids]).map(&:to_i)
  def facilitator_ids=(value)
    self[:facilitator_ids] = Array(value).compact_blank.map(&:to_i).uniq
  end

  # The moments of the programme: [{ day (1 for the first), starts, ends, title, note }].
  def program=(rows)
    self[:program] = Array(rows).first(MAX_MOMENTS + 1).filter_map do |row|
      r = (row.respond_to?(:to_unsafe_h) ? row.to_unsafe_h : row.to_h).stringify_keys
      moment = { "day" => [ r["day"].to_i, 1 ].max, "starts" => r["starts"].to_s.strip.presence, "ends" => r["ends"].to_s.strip.presence,
                 "title" => r["title"].to_s.squish, "note" => r["note"].to_s.squish.presence }
      moment if moment.values_at("starts", "ends", "title", "note").any?(&:present?)
    end.sort_by.with_index { |m, i| [ m["day"], m["starts"].to_s, i ] }
  end

  # ── The seven questions ────────────────────────────────────────────────────
  def answered?(question)
    case question.to_s
    when "venue" then training_location_id.present?
    when "period" then period.present?
    when "audience" then audience.present?
    when "takeaways" then takeaways.present?
    when "program" then program.any?
    when "facilitators" then facilitator_ids.any? || facilitators_note.present?
    when "price" then own_price?
    end
  end

  def answered = QUESTIONS.select { |q| answered?(q) }
  def missing = QUESTIONS - answered

  def price = PriceEstimate.for_idea(self)
  def own_price? = price_estimate.present? && price.selected_price_incl_vat_cents.present?

  # ── Gestures ───────────────────────────────────────────────────────────────
  # Work on this idea now. With three already in progress, another one goes back
  # to the reserve: the person says which.
  def start!(by:, instead_of: nil)
    hub.with_lock do
      hub.idea_notes.find(instead_of).update!(stage: "reserve") if instead_of.present? && instead_of.to_i != id
      update!(stage: "in_progress", owner: owner || by)
    end
  end

  # The activity created from this idea whose registrations are open to everyone.
  def announced_activity = projects.where(kind: "academy").order(starts_on: :desc).detect(&:announced?)

  # The same idea written several times: this card keeps everything the others say
  # and that it does not, then they leave.
  def absorb!(others)
    others = others.reject { |o| o.id == id }
    transaction do
      said = [ self, *others ].map(&:notes_html).compact_blank.uniq
      self.notes = said.join if said.any?
      self.content = ""
      others.each { |other| take_answers_of(other) }
      self.tags = [ self, *others ].flat_map(&:tags).uniq
      save!
      others.each { |other| take_interest_test_of(other) }
      Project.where(idea_note_id: others.map(&:id)).update_all(idea_note_id: id)
      others.each { |o| o.reload.destroy! }
    end
    self
  end

  class_methods do
    # The ideas whose titles say the same thing, whatever the accents, the case
    # and the punctuation: [[idea, idea], …], the most complete first in each group.
    def duplicate_groups(ideas)
      ideas.group_by { |i| title_key(i.title) }.values.select(&:many?)
           .map { |group| group.sort_by { |i| [ -i.answered.size, i.notes_text.present? ? 0 : 1, i.id ] } }
    end

    # The ideas of the reserve without a theme, one line per idea: what is written
    # several times is gathered first.
    def awaiting_theme(ideas)
      written_once = ideas - duplicate_groups(ideas.reject { |i| i.stage == "set_aside" }).flatten
      written_once.select { |i| i.stage == "reserve" && i.theme.nil? }
    end

    def title_key(title) = I18n.transliterate(title.to_s).downcase.gsub(/[^a-z0-9]+/, " ").strip
  end

  private

  def take_answers_of(other)
    %i[theme training_type_id training_location_id owner_id max_participants price_estimate].each do |field|
      self[field] = other[field] if self[field].blank?
    end
    self.category = other.category if category.blank?
    %i[period facilitators_note].each { |field| self[field] = other[field] if self[field].blank? }
    %i[audience takeaways].each { |field| public_send("#{field}=", other.public_send(field).body.to_html) if public_send(field).blank? && other.public_send(field).present? }
    self.facilitator_ids = other.facilitator_ids if facilitator_ids.empty?
    if program.empty? && other.program.any?
      self.program = other.program
      self.duration_days = other.duration_days
    end
  end

  # The public link that was shared keeps working when this idea has none of its own.
  def take_interest_test_of(other)
    test = other.interest_test
    return if test.nil?

    interest_test ? interest_test.absorb!(test) : test.update_columns(idea_note_id: id)
    other.association(:interest_test).reset
    association(:interest_test).reset
  end

  def room_in_progress
    return if hub.nil? || hub.idea_notes.where(stage: "in_progress").where.not(id: id).count < MAX_IN_PROGRESS

    errors.add(:base, I18n.t("idea_card.errors.too_many_in_progress", max: MAX_IN_PROGRESS))
  end

  # Isolation: only what belongs to this hub, and only what was just chosen (a
  # contact deleted since blocks nothing).
  def references_of_the_hub
    return if hub.nil?

    wrong = []
    wrong << "owner" if will_save_change_to_owner_id? && owner_id && !hub.users.exists?(id: owner_id)
    wrong << "training_type" if will_save_change_to_training_type_id? && training_type_id && !hub.training_types.exists?(id: training_type_id)
    wrong << "training_location" if will_save_change_to_training_location_id? && training_location_id && !hub.training_locations.exists?(id: training_location_id)
    if will_save_change_to_facilitator_ids?
      added = facilitator_ids - Array(attribute_in_database(:facilitator_ids)).map(&:to_i)
      wrong << "facilitators" if added.any? && hub.contacts.where(id: added).count != added.size
    end
    wrong.each { |key| errors.add(:base, I18n.t("idea_card.errors.#{key}")) }
  end

  def program_is_readable
    time = SessionProgramItem::TIME
    return errors.add(:base, I18n.t("idea_card.errors.too_many_moments", max: MAX_MOMENTS)) if program.size > MAX_MOMENTS

    errors.add(:base, I18n.t("idea_card.errors.moment_title")) if program.any? { |m| m["title"].blank? }
    errors.add(:base, I18n.t("idea_card.errors.moment_title_long")) if program.any? { |m| m["title"].to_s.length > 160 }
    errors.add(:base, I18n.t("idea_card.errors.moment_time")) if program.any? { |m| m.values_at("starts", "ends").compact.any? { |t| !t.match?(time) } }
    errors.add(:base, I18n.t("idea_card.errors.moment_order")) if program.any? { |m| m["ends"] && (m["starts"].nil? || m["ends"] <= m["starts"]) }
    errors.add(:base, I18n.t("idea_card.errors.moment_day")) if program.any? { |m| m["day"] > Academio::NewSession::MAX_DAYS }
  end
end
