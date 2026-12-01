# Administratio — l'ÉTAT POSÉ À LA MAIN d'une échéance administrative (Michael,
# 2026-10-29 : « un échéancier qui nous permette de voir ce qui est à faire et ce
# qui est fait, pour chaque exercice »). Le catalogue des obligations et ce que
# les données en disent vivent dans `AdministrativeCalendar` ; une ligne ici ne
# sert qu'à ce qu'elles ne savent pas :
#
#   • `done`           — fait, à la date `done_on` (listing clients déposé…) ;
#   • `not_applicable` — sans objet pour l'exercice `year`, ou pour la structure
#                        tout entière quand `year` vaut 0 (`ALWAYS`) ;
#   • `custom`         — une échéance propre à la structure (statuts modifiés,
#                        rapport d'agrément…), avec son titre et sa date, qui
#                        commence « à faire » (`todo`).
#
# Retirer la ligne rend l'obligation à ce que les données en disent.
class AdministrativeDeadline < ApplicationRecord
  STATUSES = %w[todo done not_applicable].freeze
  CUSTOM = "custom".freeze
  ALWAYS = 0

  belongs_to :hub
  scope_regime :hub # ISC-204
  include BelongsToStructure
  belongs_to :done_by, class_name: "User", optional: true

  before_validation { self.done_on ||= Date.current if status == "done" }
  before_validation { self.done_on = nil unless status == "done" }

  validates :status, inclusion: { in: STATUSES }
  validates :key, presence: true
  validates :key, inclusion: { in: ->(_) { AdministrativeCalendar::KEYS + [ CUSTOM ] } }
  validates :year, numericality: { only_integer: true }
  validates :year, numericality: { greater_than: 2000 }, if: :custom?
  validates :title, :due_on, presence: true, if: :custom?
  validates :status, exclusion: { in: %w[todo] }, unless: :custom?
  validates :year, exclusion: { in: [ ALWAYS ] }, if: -> { status == "done" }
  validates :period, uniqueness: { scope: %i[structure_id key year] }, unless: :custom?

  scope :custom, -> { where(key: CUSTOM) }
  scope :catalogue, -> { where.not(key: CUSTOM) }

  def custom? = key == CUSTOM
  def always? = year == ALWAYS
end
