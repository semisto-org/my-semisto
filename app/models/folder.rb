class Folder < ApplicationRecord
  belongs_to :hub
  scope_regime :hub # ISC-204
  has_many :projects, dependent: :nullify

  # #824 — l'ordre de la rangée est celui que la personne a posé ; le nom ne
  # tranche que les ex æquo. Les dossiers d'avant la migration partagent tous
  # `position = 0`, et retrouvent donc exactement leur ordre alphabétique.
  scope :ordered, -> { order(:position, :name) }

  validates :name, presence: true
  # Un emoji, pas une phrase : le champ est un pictogramme. Certains emojis
  # (drapeaux, familles, modificateurs de teint) coûtent plusieurs points de
  # code — d'où la marge, plutôt qu'un `length: 1` qui les refuserait.
  validates :icon, length: { maximum: 8 }, allow_blank: true

  # Un dossier neuf se range EN FIN de rangée : la création ne bouscule pas
  # l'ordre que la personne a posé.
  before_create :place_at_end

  # `.strip` parce qu'un espace collé à l'emoji le décentre dans sa pastille.
  # Posé au modèle (parité interface ↔ API, 2026-10-05) : l'écran et le jeton
  # écrivent la même chose.
  normalizes :icon, with: ->(icon) { icon.to_s.strip }

  # #824 — le glisser-déposer de la rangée de dossiers : `[{ id:, position: }]`.
  # La recherche est scopée au HUB : un id forgé pointant le dossier d'un autre
  # hub est simplement ignoré — l'isolation ne dépend pas du corps de la requête.
  def self.reorder!(hub, entries)
    entries = Array(entries).map { |e| e.to_h.with_indifferent_access }
    by_id = hub.folders.where(id: entries.map { |e| e[:id] }).index_by(&:id)

    transaction do
      entries.each { |entry| by_id[entry[:id].to_i]&.update!(position: entry[:position].to_i) }
    end
  end

  private

  def place_at_end
    self.position = (hub.folders.maximum(:position) || -1) + 1 if position.to_i.zero?
  end
end
