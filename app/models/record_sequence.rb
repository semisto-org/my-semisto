# Administratio — le COMPTEUR des numéros de pièce (audit comptable 2026-10-20,
# priorité 1). Une ligne par structure, sorte de pièce (dépense, recette) et
# année ; `last_number` est le dernier numéro DONNÉ, et il ne recule jamais : une
# pièce supprimée garde son numéro pour toujours (le journal des pièces dit
# pourquoi il manque), aucune autre ne le reçoit.
class RecordSequence < ApplicationRecord
  self.table_name = "piece_sequences" # the column and table names stay as they were
  KINDS = %w[expense revenue].freeze

  belongs_to :structure
  scope_regime :hub, via: :structure

  validates :kind, inclusion: { in: KINDS }

  # Le numéro suivant, en une seule instruction atomique : deux pièces saisies
  # au même instant ne reçoivent jamais le même numéro.
  def self.next_number!(structure_id:, kind:, year:)
    sql = sanitize_sql_array([ <<~SQL, structure_id, kind, year ])
      INSERT INTO piece_sequences (structure_id, kind, year, last_number, created_at, updated_at)
      VALUES (?, ?, ?, 1, NOW(), NOW())
      ON CONFLICT (structure_id, kind, year)
      DO UPDATE SET last_number = piece_sequences.last_number + 1, updated_at = NOW()
      RETURNING last_number
    SQL
    connection.select_value(sql).to_i
  end
end
