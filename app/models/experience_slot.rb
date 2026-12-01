# Semisto Experience (2026-10-07) — UN CRÉNEAU ouvert aux propositions des
# formateurs : une date, une plage horaire, un lieu (Naninne en pratique) et un
# thème de saison suggéré.
#
# Réglage hub-scopé (patron TrainingHoliday/PromoCode, ISC-204), PAS un
# recordable : la session (projet kind academy) naîtra quand la coordination
# aura choisi parmi les propositions. Cadrage : /mnt/project-files/experience.
#
# `proposals_deadline` — la date limite des propositions. Vide à la saisie, elle
# vaut trois mois avant la date : le temps de choisir PUIS de communiquer.
#
# `status` — open (ouvert aux propositions), closed (retiré par la
# coordination) ou assigned (une proposition est retenue : `project` est la
# session créée). La date limite passée se lit à côté, sans changer le statut.
class ExperienceSlot < ApplicationRecord
  STATUSES = %w[open closed assigned].freeze
  # Ce que la coordination pose à la main ; `assigned` naît du choix d'une proposition.
  MANUAL_STATUSES = %w[open closed].freeze
  DEADLINE_MONTHS = 3
  TIME_FORMAT = /\A([01]\d|2[0-3]):[0-5]\d\z/

  EDITABLE_ATTRIBUTES = %i[training_type_id training_location_id date start_time end_time
                           theme notes proposals_deadline status].freeze

  belongs_to :hub
  scope_regime :hub # ISC-204
  belongs_to :training_type
  belongs_to :training_location, optional: true
  belongs_to :project, optional: true
  has_many :experience_proposals, dependent: :restrict_with_error

  scope :chronological, -> { order(:date, :start_time) }
  scope :upcoming, -> { where(date: Date.current..) }
  scope :in_year, ->(year) { where(date: Date.new(year, 1, 1)..Date.new(year, 12, 31)) }

  normalizes :start_time, :end_time, with: ->(t) { t.to_s.strip.first(5) }
  normalizes :theme, with: ->(t) { t.to_s.strip }

  before_validation :default_deadline

  validates :date, presence: true
  validates :start_time, :end_time, format: { with: TIME_FORMAT }
  validates :status, inclusion: { in: STATUSES }
  validates :proposals_deadline, presence: true
  validate :ends_after_start
  validate :deadline_before_date
  validate :references_of_the_hub
  validate :assigned_with_project

  # Le lieu d'office d'une date Experience : toujours aux Jardins d'ici
  # (test du 2026-10-12). Trouvé par son nom, parmi les lieux du hub.
  DEFAULT_LOCATION_NAME = "Jardins d'ici"

  def self.default_location(hub)
    hub.training_locations.where("unaccent(lower(name)) LIKE unaccent(lower(?))", "%jardin%d_ici%").order(:name).first
  end

  # Le deuxième samedi d'un mois : le rendez-vous fixe de Semisto Experience.
  def self.second_saturday(year, month)
    first = Date.new(year, month, 1)
    first + ((6 - first.wday) % 7) + 7
  end

  # Un deuxième samedi qu'on peut encore ouvrir : sa date limite par défaut
  # (trois mois avant) n'est pas passée, sinon personne ne pourrait y proposer.
  def self.openable?(date, today = Date.current) = (date << DEADLINE_MONTHS) >= today

  # Ouvre d'un geste les deuxièmes samedis de l'année qui n'ont pas encore de
  # date Experience et qu'on peut encore ouvrir, sur le modèle `template`
  # (type, lieu, heures). Rend les dates créées.
  def self.open_second_saturdays!(hub:, year:, template:, today: Date.current)
    taken = hub.experience_slots.in_year(year).pluck(:date).to_set
    (1..12).filter_map do |month|
      date = second_saturday(year, month)
      next if !openable?(date, today) || taken.include?(date)

      hub.experience_slots.create!(training_type_id: template.training_type_id, training_location_id: template.training_location_id,
                                   start_time: template.start_time, end_time: template.end_time, date: date)
    end
  end

  def open? = status == "open"
  def assigned? = status == "assigned"

  # Ouvert ET la date limite pas encore passée : c'est ce que verra le formateur.
  def accepting_proposals?(today = Date.current) = open? && today <= proposals_deadline

  # open | deadline_passed | past | closed — l'état tel que l'écran le dit.
  def state(today = Date.current)
    return :assigned if assigned?
    return :closed unless open?
    return :past if date < today
    return :deadline_passed if today > proposals_deadline

    :open
  end

  def starts_at = Time.zone.parse("#{date} #{start_time}")
  def ends_at = Time.zone.parse("#{date} #{end_time}")

  # Durée en minutes (l'écran l'affiche en heures).
  def duration_minutes = ((ends_at - starts_at) / 60).round

  private

  def default_deadline
    self.proposals_deadline = date << DEADLINE_MONTHS if proposals_deadline.blank? && date.present?
  end

  def ends_after_start
    return unless start_time.to_s.match?(TIME_FORMAT) && end_time.to_s.match?(TIME_FORMAT)

    errors.add(:end_time, :after_start) if end_time <= start_time
  end

  def deadline_before_date
    return if date.blank? || proposals_deadline.blank?

    errors.add(:proposals_deadline, :after_date) if proposals_deadline > date
  end

  def assigned_with_project
    if assigned? && project_id.blank?
      errors.add(:status, :assigned_without_project)
    elsif !assigned? && project_id.present? && will_save_change_to_status?
      errors.add(:status, :already_assigned)
    end
  end

  def references_of_the_hub
    if training_type && (training_type.hub_id != hub_id || !training_type.experience?)
      errors.add(:training_type, :not_experience)
    end
    if training_location && training_location.hub_id != hub_id
      errors.add(:training_location, :foreign)
    end
    errors.add(:project, :foreign) if project && project.hub_id != hub_id
  end
end
