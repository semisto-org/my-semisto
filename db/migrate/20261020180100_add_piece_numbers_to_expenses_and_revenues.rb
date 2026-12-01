# Inaltérabilité des pièces (audit comptable 2026-10-20, priorité 1) — le NUMÉRO
# DE PIÈCE. La comptabilité simplifiée d'une ASBL (AR 29/04/2019) tient un journal
# chronologique de pièces numérotées : chaque dépense et chaque recette reçoit,
# en entrant dans les comptes, un numéro d'ordre continu PAR STRUCTURE (chaque
# ASBL a sa comptabilité) et PAR ANNÉE. Affiché « D-2026-0042 » / « R-2026-0007 ».
#
# Une dépense « prévue » et une recette « brouillon » ne sont pas encore des
# pièces : elles n'ont pas de numéro, elles le reçoivent en quittant cet état.
#
# Le compteur vit à part (`piece_sequences`, une ligne par structure, sorte et
# année) et ne recule jamais : le numéro d'une pièce supprimée n'est pas
# redonné — le trou s'explique dans le journal des pièces, qui garde la pièce.
#
# Reprise de l'existant : les pièces déjà saisies sont numérotées ici, dans
# l'ordre de leur date (facture pour une dépense, recette sinon), puis de leur
# saisie — ce que le journal aurait donné s'il avait existé dès le début.
class AddPieceNumbersToExpensesAndRevenues < ActiveRecord::Migration[8.1]
  def up
    create_table :piece_sequences do |t|
      t.references :structure, null: false, foreign_key: true
      t.string :kind, null: false
      t.integer :year, null: false
      t.integer :last_number, null: false, default: 0
      t.timestamps
    end
    add_index :piece_sequences, %i[structure_id kind year], unique: true
    add_check_constraint :piece_sequences, "kind IN ('expense', 'revenue')", name: "piece_sequences_kind_known"

    %i[expenses revenues].each do |table|
      add_column table, :piece_year, :integer
      add_column table, :piece_number, :integer
      add_index table, %i[structure_id piece_year piece_number], unique: true,
        where: "piece_number IS NOT NULL", name: "index_#{table}_on_piece_number"
    end

    backfill(:expenses, "COALESCE(invoice_date, created_at::date)", "status <> 'planned'")
    backfill(:revenues, "COALESCE(date, created_at::date)", "status <> 'draft'")

    { expenses: "expense", revenues: "revenue" }.each do |table, kind|
      execute <<~SQL
        INSERT INTO piece_sequences (structure_id, kind, year, last_number, created_at, updated_at)
        SELECT structure_id, '#{kind}', piece_year, MAX(piece_number), NOW(), NOW()
        FROM #{table} WHERE piece_number IS NOT NULL
        GROUP BY structure_id, piece_year
      SQL
    end
  end

  def down
    drop_table :piece_sequences
    %i[expenses revenues].each do |table|
      remove_index table, name: "index_#{table}_on_piece_number"
      remove_column table, :piece_number
      remove_column table, :piece_year
    end
  end

  private

  def backfill(table, date_sql, registered_sql)
    execute <<~SQL
      UPDATE #{table} AS t
      SET piece_year = n.piece_year, piece_number = n.piece_number
      FROM (
        SELECT id,
               EXTRACT(YEAR FROM #{date_sql})::integer AS piece_year,
               ROW_NUMBER() OVER (
                 PARTITION BY structure_id, EXTRACT(YEAR FROM #{date_sql})
                 ORDER BY #{date_sql}, id
               )::integer AS piece_number
        FROM #{table}
        WHERE #{registered_sql}
      ) AS n
      WHERE t.id = n.id
    SQL
  end
end
