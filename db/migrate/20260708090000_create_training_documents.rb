# ISC-244.1 / ISC-266 — TrainingDocument : document de formation d'une activité
# Academy. Recordable project-scopé (« Tout est un Recording ») : son Recording
# porte le bucket (le projet `kind: academy`) et hérite PAR CONSTRUCTION de toute
# la couche spine (commentaires, corbeille, API polymorphe). Le fichier vit dans
# ActiveStorage (`has_one_attached :file`). Le lien de session est optionnel
# (`schedule_entry_id` nullable = document « Général »). `uploaded_by` distingue
# un dépôt de l'équipe (« team ») d'un dépôt formateur (« trainer »).
class CreateTrainingDocuments < ActiveRecord::Migration[8.1]
  def change
    create_table :training_documents do |t|
      t.string   :name, null: false
      t.bigint   :schedule_entry_id
      t.string   :uploaded_by, null: false, default: "team"
      t.datetime :uploaded_at, null: false

      t.timestamps
    end

    add_index :training_documents, :schedule_entry_id
  end
end
