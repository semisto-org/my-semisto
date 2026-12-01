# Les projets « mis en avant » — un par pôle chez Semisto (Academy, Design Lab,
# Pépinière-école, Food Forest Heroes) — montent sur l'accueil, entre le bandeau
# du QG et les dossiers. Un drapeau posé par un admin du hub, rien de plus.
class AddFeaturedToProjects < ActiveRecord::Migration[8.1]
  def change
    add_column :projects, :featured, :boolean, default: false, null: false
  end
end
