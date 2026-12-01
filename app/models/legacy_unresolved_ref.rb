# ISC-227 — une FK legacy vers un domaine pas encore importé. Stockée ici plutôt
# que perdue ; la passe de réconciliation (Phase 10) la résout quand la table
# cible est importée. Idempotente : re-logger la même FK ne crée pas de doublon.
class LegacyUnresolvedRef < ApplicationRecord
  scope_regime :global # table technique, aucun hub

  validates :from_table, :from_legacy_id, :fk_column, :target_table, :target_legacy_id, presence: true

  def self.log!(from_table:, from_legacy_id:, fk_column:, target_table:, target_legacy_id:)
    find_or_create_by!(
      from_table: from_table.to_s, from_legacy_id: from_legacy_id.to_s, fk_column: fk_column.to_s
    ) do |ref|
      ref.target_table = target_table.to_s
      ref.target_legacy_id = target_legacy_id.to_s
    end
  end
end
