# Guérison des 91 projets prod tenus en otage par le statut academy retiré
# « idea » (bug « Flaya », 2026-08-04). La migration du 2026-07-14
# (RetireAcademyIdeaStatus) était scopée kind: academy — les non-academy
# importés porteurs d'« idea » n'ont jamais été ratissés, et 14 academy
# « idea » sont réapparus après elle (vecteur d'import, hors validation).
class HealRetiredAcademyStatuses < ActiveRecord::Migration[8.1]
  def up
    # Non-academy : le champ n'a pas de sens (doctrine phase 6b.2) et la
    # validation est désormais bornée aux academy — on normalise au défaut
    # pour que la donnée cesse d'être un piège.
    Project.where.not(kind: "academy")
           .where.not(academy_status: Project::ACADEMY_STATUSES)
           .update_all(academy_status: "planned")

    # Academy « idea » réapparus : même règle, mot pour mot, que la migration
    # d'origine (verdict CDO arbitré par Michael, 2026-07-14) — du travail
    # réel passe en « planifiée », une vraie idée rejoint le carnet et le
    # projet vide part à la corbeille (récupérable).
    Project.where(kind: "academy", academy_status: "idea").find_each do |project|
      has_content = Recording.where(bucket_id: project.id,
                                    recordable_type: %w[Participant ScheduleEntry]).exists?
      if has_content
        project.update_columns(academy_status: "planned")
      else
        IdeaNote.create!(hub_id: project.hub_id, title: project.name,
                         content: project.description.to_s)
        project.update_columns(status: "trashed")
      end
    end

    # Défense : tout academy encore hors liste (autre valeur héritée) → planifiée.
    Project.where(kind: "academy")
           .where.not(academy_status: Project::ACADEMY_STATUSES)
           .update_all(academy_status: "planned")
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
