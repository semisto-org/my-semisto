class AddWeeklyTasksEmailToUsers < ActiveRecord::Migration[8.1]
  # « Emailing tasks every Monday » — leur bascule, dans la barre de « My tasks ».
  #
  # Coupé par défaut, comme le résumé quotidien (#558) : allumer un envoi
  # hebdomadaire pour tout le monde à la faveur d'un déploiement, c'est écrire à
  # des gens qui n'ont rien demandé.
  def change
    add_column :users, :weekly_tasks_email_enabled, :boolean, default: false, null: false
  end
end
