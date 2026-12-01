class AddNotifyToProjectMemberships < ActiveRecord::Migration[8.1]
  # #52 (parité Basecamp « Who's on this project? ») — chaque personne peut couper
  # ou activer les notifications qu'elle reçoit POUR CE projet, sans quitter le
  # projet. Défaut : activé (comme Basecamp), non-null.
  def change
    add_column :project_memberships, :notify, :boolean, default: true, null: false
  end
end
