# Semisto Experience (2026-10-08) — LA RÉPARTITION DATÉE du bénéfice net d'une
# session Experience : la part du formateur, celle du pot du pôle Academy et
# celle du pot d'un projet (le jardin-forêt pédagogique). Rien ne va au pot
# commun : la règle Academy à 50 % ne s'applique pas aux Experiences.
#
# Comme une règle de contribution, une répartition ne se corrige pas : on en
# pose une nouvelle à une nouvelle date (ex. 70/20/10 dès le 1er janvier 2027,
# puis 50/30/20 dès le 1er juillet). La DATE DE LA SESSION choisit la
# répartition, et la clôture du bilan la fige.
class ExperienceShareRule < ApplicationRecord
  belongs_to :hub
  scope_regime :hub # ISC-204
  belongs_to :pot_project, class_name: "Project", optional: true
  belongs_to :created_by, class_name: "User", optional: true
  has_many :closings, class_name: "ContributionClosing", dependent: :restrict_with_error

  validates :effective_from, presence: true, uniqueness: { scope: :hub_id }
  validates :trainer_percent, :pole_percent, :project_percent,
            numericality: { only_integer: true, greater_than_or_equal_to: 0, less_than_or_equal_to: 100 }
  validate :sums_to_hundred
  validate :pot_project_of_the_hub

  scope :chronological, -> { order(effective_from: :desc) }

  def self.in_force_on(hub, date)
    return nil if hub.nil? || date.nil?

    where(hub_id: hub.id).where(effective_from: ..date).order(effective_from: :desc).first
  end

  # Le partage d'un bénéfice net : [formateur, pot du pôle, pot du projet]. Le
  # pot du projet prend le reste des arrondis ; un net nul ou négatif ne se
  # partage pas.
  def split(net_cents)
    net = [ net_cents.to_i, 0 ].max
    trainer = (net * trainer_percent / 100.0).round
    pole = (net * pole_percent / 100.0).round
    [ trainer, pole, net - trainer - pole ]
  end

  def label = "#{trainer_percent} / #{pole_percent} / #{project_percent}"

  private

  def sums_to_hundred
    total = [ trainer_percent, pole_percent, project_percent ].sum(&:to_i)
    errors.add(:base, :not_hundred) unless total == 100
  end

  def pot_project_of_the_hub
    errors.add(:pot_project, :invalid) if pot_project && pot_project.hub_id != hub_id
  end
end
