# Phase 6b.2 — relie une activité Academy (projet kind: academy) à ses référentiels
# hub-scopés : type d'activité + lieu de formation. Calqué sur le legacy
# (academy_trainings.training_type_id + lieu) : FK NULLABLE partout, aucune
# contrainte bloquante — n'a de sens que pour kind: academy, mais n'impose rien
# aux autres kinds. Défaut de conception ASSUMÉ et RÉVERSIBLE (Michael peut
# ajuster le modèle de lien plus tard). Migration réversible (add_reference).
class AddTrainingRefsToProjects < ActiveRecord::Migration[8.1]
  def change
    add_reference :projects, :training_type, null: true, foreign_key: true, index: true
    add_reference :projects, :training_location, null: true, foreign_key: true, index: true
  end
end
