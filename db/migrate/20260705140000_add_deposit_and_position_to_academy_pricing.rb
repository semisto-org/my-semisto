# Phase 6b (parité Academy, inc. 3) — les tarifs (ParticipantCategory) et packs
# (TrainingPack) portaient le prix mais pas l'ACOMPTE ni la POSITION, contrairement
# au legacy (academy_participant_categories : deposit_amount + position ;
# academy_training_packs : deposit_amount + position).
class AddDepositAndPositionToAcademyPricing < ActiveRecord::Migration[8.1]
  def change
    add_column :participant_categories, :deposit_cents, :integer, default: 0, null: false
    add_column :participant_categories, :position, :integer
    add_column :training_packs, :deposit_cents, :integer, default: 0, null: false
    add_column :training_packs, :position, :integer
  end
end
