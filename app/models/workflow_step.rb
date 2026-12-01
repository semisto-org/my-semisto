# 2026-10-28 (Michael) — une ÉTAPE du workflow d'un type d'activité Academy.
#
# Le workflow est une liste, pas un graphe : six phases fixes, dans l'ordre où
# vit une session, et des étapes rangées dedans. Le moment d'une étape se dit
# par rapport à un repère de la session (« 7 jours avant chaque module, 9h ») ;
# chaque étape crée des tâches, des emails et des événements (WorkflowAction).
#
# Donnée de référentiel hub-scopée, comme le type qui la porte (ISC-204) — PAS
# un recordable : c'est un gabarit. Ce que l'étape produit dans une session (les
# tâches, les emails partis) le sera.
class WorkflowStep < ApplicationRecord
  PHASES = %w[prepare publish before during after close].freeze

  # Les repères de temps. `each_block` = le premier jour de chaque suite de
  # journées consécutives : un CFC sur l'année a un module en novembre, un en
  # janvier… et chaque module a ses infos pratiques.
  ANCHORS = %w[created published first_day each_block each_day last_day].freeze

  # Le repère proposé par défaut quand on ajoute une étape dans une phase.
  PHASE_ANCHORS = {
    "prepare" => "created", "publish" => "published", "before" => "each_block",
    "during" => "each_day", "after" => "last_day", "close" => "last_day"
  }.freeze

  belongs_to :hub
  belongs_to :training_type
  scope_regime :hub # ISC-204

  has_many :actions, -> { order(:position, :id) }, class_name: "WorkflowAction",
           inverse_of: :step, dependent: :destroy
  accepts_nested_attributes_for :actions, allow_destroy: true,
                                reject_if: ->(attrs) { attrs["title"].blank? && attrs["id"].blank? }

  normalizes :title, with: ->(t) { t.to_s.squish }
  normalizes :at_time, with: ->(t) { t.to_s.strip }

  validates :title, presence: true, length: { maximum: 120 }
  validates :phase, inclusion: { in: PHASES }
  validates :anchor, inclusion: { in: ANCHORS }
  validates :offset_days, numericality: { only_integer: true, greater_than_or_equal_to: -365, less_than_or_equal_to: 365 }
  validates :at_time, format: { with: /\A([01]\d|2[0-3]):[0-5]\d\z/ }
  validate :same_hub_as_type

  before_validation { self.hub ||= training_type&.hub }

  # « + » entre deux étapes de la toile : l'étape neuve se pose après celle-ci.
  attribute :insert_after_id, :integer

  scope :ordered, -> { in_order_of(:phase, PHASES).order(:position, :id) }

  def self.phase_label(phase) = I18n.t("academio.workflow.phases.#{phase}")
  def self.anchor_label(anchor) = I18n.t("academio.workflow.anchors.#{anchor}")

  # « J-7 », « Jour J », « J+3 » — la pastille de l'éditeur. Un repère qui n'est
  # pas une journée (création, publication) se dit en clair.
  def moment_label
    days = offset_days.to_i
    case anchor
    when "created", "published"
      base = self.class.anchor_label(anchor)
      days.zero? ? base : I18n.t("academio.workflow.moment.after_event", days: days, event: base.downcase)
    else
      j = if days.zero? then I18n.t("academio.workflow.moment.day_j")
      elsif days.negative? then "J#{days}"
      else "J+#{days}"
      end
      [ j, (I18n.t("academio.workflow.moment.each_day") if anchor == "each_day"),
        (I18n.t("academio.workflow.moment.each_block") if anchor == "each_block"), time_label ].compact.join(" · ")
    end
  end

  # Le moment en phrase, pour le formulaire : « 7 jours avant le début de chaque
  # module, à 9h ».
  def moment_sentence
    days = offset_days.to_i
    ref = I18n.t("academio.workflow.anchor_refs.#{anchor}")
    when_txt = if days.zero? then I18n.t("academio.workflow.moment.same_day", ref: ref)
    elsif days.negative? then I18n.t("academio.workflow.moment.before", count: -days, ref: ref)
    else I18n.t("academio.workflow.moment.after", count: days, ref: ref)
    end
    day_anchor? ? "#{when_txt}, #{I18n.t('academio.workflow.moment.at', time: time_label)}" : when_txt
  end

  # Le formulaire dit « 7 jours | avant » : deux champs pour un entier signé.
  def offset_amount = offset_days.to_i.abs
  def offset_direction = offset_days.to_i.negative? ? "before" : "after"

  def offset_amount=(value)
    @offset_amount = value.to_s.strip.to_i.abs
    write_offset
  end

  def offset_direction=(value)
    @offset_direction = value.to_s == "before" ? "before" : "after"
    write_offset
  end

  # « 9h », « 18h30 » — l'heure comme on la dit.
  def time_label
    hours, minutes = at_time.to_s.split(":")
    "#{hours.to_i}h#{minutes unless minutes.to_s == '00'}"
  end

  def day_anchor? = %w[first_day each_block each_day last_day].include?(anchor)

  # Exemple daté pour une session fictive de trois journées (du 21 au 23 du mois
  # prochain) : on voit tout de suite le vrai jour d'envoi.
  def example_date(start_on = Date.current.next_month.change(day: 21))
    return nil unless day_anchor?

    ref = anchor == "last_day" ? start_on + 2 : start_on
    ref + offset_days.to_i
  end

  private

  def write_offset
    amount = @offset_amount || offset_amount
    direction = @offset_direction || offset_direction
    self.offset_days = direction == "before" ? -amount : amount
  end

  def same_hub_as_type
    return if training_type.nil? || hub_id == training_type.hub_id

    errors.add(:hub, :invalid)
  end
end
