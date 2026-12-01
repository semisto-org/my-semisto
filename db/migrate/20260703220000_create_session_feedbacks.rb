class CreateSessionFeedbacks < ActiveRecord::Migration[8.1]
  def change
    create_table :session_feedbacks do |t|
      # La séance notée (ScheduleEntry). SessionFeedback est un recordable project-
      # scopé : le projet (bucket) est porté par son Recording ; cette FK relie la séance.
      t.references :schedule_entry, null: false, foreign_key: true
      # Auteur du retour (participant/contact). Nullable : la saisie interne (staff)
      # peut transcrire un retour papier sans le rattacher ; la soumission par le
      # membre — qui lie l'auteur — est la Phase 9 (My Semisto), hors périmètre ici.
      t.references :contact, null: true, foreign_key: true

      t.integer :rating, null: false            # note globale 1–5 (legacy)
      t.text :comment, null: false, default: "" # commentaire libre (legacy)
      t.boolean :would_recommend                 # recommanderait ? (legacy, optionnel côté staff)

      t.timestamps
    end
  end
end
