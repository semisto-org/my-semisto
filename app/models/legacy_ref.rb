# ISC-226 — mapping idempotent d'une ligne de l'ancienne app vers son nouvel
# enregistrement. Rejouer un import consulte ce mapping (find-by-ref) avant de
# créer : rejeu = zéro doublon. Table technique globale (pas de hub).
class LegacyRef < ApplicationRecord
  scope_regime :global # ISC-204 — table technique, aucun hub

  belongs_to :new_record, polymorphic: true, foreign_key: :new_id, foreign_type: :new_type

  validates :legacy_table, :legacy_id, :new_type, :new_id, presence: true
  validates :legacy_id, uniqueness: { scope: :legacy_table }

  # Le mapping pour une ligne legacy donnée, s'il existe.
  def self.for(legacy_table, legacy_id)
    find_by(legacy_table: legacy_table.to_s, legacy_id: legacy_id.to_s)
  end

  # Pointe (ou re-pointe) une clé legacy vers un enregistrement, idempotent.
  def self.link!(legacy_table, legacy_id, record)
    find_or_initialize_by(legacy_table: legacy_table.to_s, legacy_id: legacy_id.to_s).tap do |ref|
      ref.update!(new_record: record)
    end
  end
end
