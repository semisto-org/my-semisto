# A network list of the Contacts lens (CRM lot 3, 2026-12-24): a typed category
# (« Entrepreneurs de jardin », « Propriétaires »…) beside the free tags, with
# the know-how its members can have. Every hub starts with the six lists of the
# mock-up; hub admins rename, add or remove them.
class ContactList < ApplicationRecord
  COLORS = %w[lime brown navy orange slate red green plum].freeze

  DEFAULTS = [
    { name: "Entrepreneurs de jardin", color: "lime", skills: [ "Plantation", "Taille", "Entretien", "Terrassement", "Mares", "Haies" ],
      description: "Les entreprises qui plantent, taillent ou entretiennent avec nous. On les propose aux demandes qu'on ne réalise pas soi-même." },
    { name: "Propriétaires", color: "brown", skills: [ "Terrain à confier", "Terrain à planter" ],
      description: "Des personnes qui ont un terrain à confier ou à planter en forêt comestible." },
    { name: "Porteurs de projet", color: "navy", skills: [ "Cherche un terrain", "Cherche un accompagnement" ],
      description: "Des personnes qui cherchent un terrain ou un appui pour leur forêt comestible." },
    { name: "Pépinières", color: "orange", skills: [ "Fruitiers", "Petits fruits", "Haies", "Vivaces" ],
      description: "Les pépinières amies, pour les plants qu'on n'a pas." },
    { name: "Communes", color: "slate", skills: [],
      description: "Les communes avec qui on travaille, ou pourrait travailler." },
    { name: "Relais", color: "red", skills: [],
      description: "Celles et ceux qui font circuler nos nouvelles et nos demandes." }
  ].freeze

  belongs_to :hub
  has_many :entries, class_name: "ContactListEntry", dependent: :delete_all
  has_many :contacts, through: :entries

  normalizes :name, with: ->(v) { v.to_s.squish }
  normalizes :description, with: ->(v) { v.to_s.squish }
  normalizes :skills, with: ->(v) { Array(v).map { _1.to_s.squish }.reject(&:blank?).uniq.first(20) }

  validates :name, presence: true, length: { maximum: 60 }, uniqueness: { scope: :hub_id, case_sensitive: false }
  validates :description, length: { maximum: 300 }
  validates :color, inclusion: { in: COLORS }

  scope :ordered, -> { order(:position, :id) }

  # The six lists of the mock-up, the first time a hub opens its network.
  def self.ensure_defaults!(hub)
    return if hub.contact_lists.exists?

    transaction do
      DEFAULTS.each_with_index { |d, i| hub.contact_lists.create!(**d, position: i) }
    end
  rescue ActiveRecord::RecordNotUnique, ActiveRecord::RecordInvalid
    nil
  end
end
