class AddScheduleToQuestions < ActiveRecord::Migration[8.1]
  def change
    # 1051 §3.3 — une question a une HEURE de délivrance, pas seulement une
    # cadence. Les questions existantes gardent 9 h : c'est l'heure à laquelle
    # le job unique les posait jusqu'ici — aucun changement de comportement.
    # (`paused` existe depuis create_questions du 21/06 — colonne prévue mais
    # jamais consommée jusqu'à cette tranche, qui la fait vivre.)
    add_column :questions, :ask_hour, :integer, default: 9, null: false
  end
end
