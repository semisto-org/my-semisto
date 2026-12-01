# 2026-10-28 (Michael) — le WORKFLOW d'un type d'activité Academy : une liste
# d'étapes rangées en six phases (Préparer → Clôturer). Chaque étape a un moment
# (J±X depuis un repère de la session) et crée des tâches, des emails et des
# événements. Ici, le gabarit seul, réglé sur le type ; l'exécution par session
# vient ensuite.
class CreateWorkflowSteps < ActiveRecord::Migration[8.1]
  def change
    create_table :workflow_steps do |t|
      t.references :hub, null: false, foreign_key: true
      t.references :training_type, null: false, foreign_key: { on_delete: :cascade }
      t.string :phase, null: false
      t.integer :position, null: false, default: 0
      t.string :title, null: false
      t.string :anchor, null: false, default: "first_day"
      t.integer :offset_days, null: false, default: 0
      t.string :at_time, null: false, default: "09:00"
      t.timestamps
    end
    add_index :workflow_steps, %i[training_type_id phase position]

    create_table :workflow_actions do |t|
      t.references :workflow_step, null: false, foreign_key: { on_delete: :cascade }
      t.string :kind, null: false
      t.integer :position, null: false, default: 0
      t.string :title, null: false
      # Tâche : à qui (un rôle de la session), échéance en jours après le moment
      # de l'étape, et la donnée qui la coche toute seule.
      t.string :assignee_role
      t.integer :due_offset_days
      t.string :auto_check
      # Email : destinataires, objet, envoi automatique ou à relire, rattrapage
      # des inscriptions tardives. Le message est un texte riche (ActionText).
      t.string :recipients, array: true, null: false, default: []
      t.string :subject
      t.string :send_mode, null: false, default: "auto"
      t.boolean :catch_up, null: false, default: true
      # Événement : durée dans le calendrier.
      t.integer :duration_minutes
      t.timestamps
    end
    add_index :workflow_actions, %i[workflow_step_id position]
  end
end
