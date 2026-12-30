# One moment of an Academy session's programme (« Déroulement » tab): a day, a time
# of day (« HH:MM », local, optional: a theme for the whole day has none), a title,
# a note and who leads it (contacts of the hub, like a séance's facilitators).
class SessionProgramItem < ApplicationRecord
  TIME = /\A([01]\d|2[0-3]):[0-5]\d\z/

  belongs_to :project
  scope_regime :hub, via: :project
  has_rich_text :details

  normalizes :title, with: ->(v) { v.squish }
  normalizes :starts, :ends, with: ->(v) { v.strip.presence }

  # The whole day first, then by time.
  scope :in_order, -> { order(:day, Arel.sql("starts ASC NULLS FIRST"), Arel.sql("ends ASC NULLS LAST"), :id) }

  validates :title, presence: { message: ->(*) { I18n.t("session_program.errors.title") } }, length: { maximum: 160, message: ->(*) { I18n.t("session_program.errors.title_long") } }
  validates :day, presence: { message: ->(*) { I18n.t("session_program.errors.day") } }
  validates :starts, :ends, format: { with: TIME, message: ->(*) { I18n.t("session_program.errors.time") } }, allow_nil: true
  validate :ends_after_it_starts
  validate :facilitators_of_the_hub, if: :will_save_change_to_facilitator_ids?

  def facilitator_ids = Array(self[:facilitator_ids]).map(&:to_i)
  def facilitator_ids=(value)
    self[:facilitator_ids] = Array(value).compact_blank.map(&:to_i).uniq
  end

  private

  def ends_after_it_starts
    return if ends.blank? || errors.any?

    if starts.blank? then errors.add(:starts, I18n.t("session_program.errors.starts_missing"))
    elsif ends <= starts then errors.add(:ends, I18n.t("session_program.errors.ends"))
    end
  end

  # Only the ids added are checked: a contact deleted since blocks nothing.
  def facilitators_of_the_hub
    added = facilitator_ids - Array(attribute_in_database(:facilitator_ids)).map(&:to_i)
    return if added.empty? || project.nil?
    return if Contact.where(hub_id: project.hub_id, id: added).count == added.size

    errors.add(:facilitator_ids, I18n.t("session_program.errors.facilitators"))
  end
end
