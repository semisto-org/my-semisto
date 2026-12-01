# Un projet design créé à l'écran ou par l'API naissait sans son outil « Conception »
# (`plan` n'est pas au picker) : la tuile n'apparaissait qu'après qu'un coordinateur
# eut ouvert la Conception depuis Design Labs (projet 205, 2026-10-05). La création
# l'installe désormais (`Project#conception_root`) ; cette migration rattrape les
# designs déjà nés sans.
#
# Idempotent : un design qui a déjà un outil `plan` n'est pas touché. Ce qui est
# posé est le contenant (une scène `Concept` vide), pas du contenu de conception.
# La corbeille est laissée de côté : personne ne la voit.
class BackfillConceptionToolsOnDesignProjects < ActiveRecord::Migration[8.1]
  def up
    designs = Project.where(kind: "design").where.not(status: "trashed")
                     .where.not(id: Tool.where(kind: "plan").select(:project_id))
    say_with_time "outil « Conception » posé sur les designs qui ne l'ont pas" do
      designs.find_each.count do |project|
        project.conception_root(creator: project.creator)
      end
    end
  end

  def down
    # Rien à défaire proprement : une fois posée, la scène a pu recevoir du contenu.
  end
end
