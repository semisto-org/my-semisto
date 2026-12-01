# Retire le statut d'activité « Idée » (verdict CDO, arbitré par Michael 2026-07-14).
#
# Le mot « idée » désignait DEUX choses : un statut d'activité (Project#academy_status) ET
# l'onglet « Idées » (le carnet — IdeaNote, un autre modèle). On allait chercher ses
# activités-idées dans le carnet… et on y trouvait le vide. Un mot = une chose.
#
# Désormais : une idée d'activité EST une idée du carnet, qu'on PROMEUT en activité.
#
# Migration des lignes existantes — deux cas, aucune perte :
#   • activité « idée » SANS inscrit ni séance  → c'est une vraie idée : elle rejoint le
#     carnet (IdeaNote) et le projet, vide, part à la corbeille (soft-delete, récupérable) ;
#   • activité « idée » AVEC inscrits ou séances → ce n'est pas une idée, c'est du travail
#     réel mal étiqueté : elle passe simplement en « planifiée ».
class RetireAcademyIdeaStatus < ActiveRecord::Migration[8.1]
  def up
    # Le DÉFAUT de la colonne était « idea » : sans ce changement, TOUT nouveau projet
    # naîtrait avec un statut que le modèle refuse désormais. Une activité naît « planifiée ».
    change_column_default :projects, :academy_status, from: "idea", to: "planned"

    Project.where(kind: "academy", academy_status: "idea").find_each do |project|
      has_content = Recording.where(bucket_id: project.id,
                                    recordable_type: %w[Participant ScheduleEntry]).exists?

      if has_content
        # Du travail réel : on ne le relègue pas dans un carnet de notes.
        project.update_columns(academy_status: "planned")
      else
        # Une vraie idée : elle rejoint le carnet.
        IdeaNote.create!(hub_id: project.hub_id, title: project.name,
                         content: project.description.to_s)
        # Corbeille (soft-delete) plutôt que destruction : récupérable si on s'est trompé.
        project.update_columns(status: "trashed")
      end
    end
  end

  # Irréversible par nature : au retour, on ne saurait pas distinguer les activités qui
  # étaient « idée » de celles qui ont toujours été « planifiée ». Rien n'est détruit pour
  # autant — les IdeaNote créées et les projets en corbeille restent en base.
  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
