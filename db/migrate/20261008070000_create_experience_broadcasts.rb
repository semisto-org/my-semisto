# Semisto Experience (2026-10-08) — étape 3 : LES EMAILS GROUPÉS d'un formateur
# à ses inscrits, envoyés depuis son espace My Semisto avec copie à
# formations@semisto.org. On en garde la trace (qui, quoi, combien) : c'est
# l'historique qu'il retrouve sous le formulaire, et ce que la coordination
# consulte en cas de question.
class CreateExperienceBroadcasts < ActiveRecord::Migration[8.1]
  def change
    create_table :experience_broadcasts do |t|
      t.references :hub, null: false, foreign_key: true
      t.references :project, null: false, foreign_key: true
      t.references :experience_trainer, null: false, foreign_key: true
      t.string :subject, null: false
      t.text :body, null: false
      t.integer :recipients_count, null: false, default: 0
      t.timestamps
    end
  end
end
