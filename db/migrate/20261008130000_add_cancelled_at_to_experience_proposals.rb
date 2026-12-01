# Semisto Experience (2026-10-08) — étape 6 : l'annulation automatique à J-5.
# La date d'annulation d'une session retenue ; posée, elle rend le passage
# quotidien idempotent (une session ne s'annule qu'une fois).
class AddCancelledAtToExperienceProposals < ActiveRecord::Migration[8.1]
  def change
    add_column :experience_proposals, :cancelled_at, :datetime
  end
end
