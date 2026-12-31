# v2 : l'onglet « Tâches » de l'Academy (`GET /api/v1/my/academy/tasks`).
# Chaque projet porte la matière de l'onglet Tâches d'un projet v2
# (`TachesDuProjet#as_json`), précédée de ce que l'en-tête de son bloc montre en
# v1 : pastille du type, dates de la session, « Ouvrir la session / le projet ».
class AcademyTachesResource
  include Alba::Resource

  root_key :academy_tasks

  attribute(:onglets) { |_| AcademyActivitiesResource.onglets }
  attribute(:filtre) { |h| { miennes: h[:miennes], session_id: h[:choisi]&.id } }
  # Filtre « session » : à venir / en cours d'abord, puis les passées (date
  # décroissante). Le projet du pôle (sans dates) reste en tête du premier groupe.
  attribute(:sessions) { |h| self.class.sessions_du_filtre(h[:projets]) }
  # « Dans » : les projets où l'on peut poser une tâche.
  attribute(:destinations) do |h|
    h[:projets].select { |p| p.writable_by?(Current.user) }.map { |p| { id: p.id, nom: p.name } }
  end
  attribute(:personnes) { |h| h[:personnes].map { |u| { id: u.id, nom: u.full_name } } }
  attribute(:projets) { |h| h[:blocs].map { |project, tasks| self.class.bloc(project, tasks) } }

  def self.bloc(project, tasks)
    academy = project.kind == "academy"
    root = academy ? project.training_root : nil
    {
      id: project.id,
      nom: project.name,
      couleur: project.training_type&.color.presence,
      du: (project.academy_first_day&.iso8601 if academy),
      au: (project.academy_last_day&.iso8601 if academy),
      ouvrir: ouvrir(root),
      **tasks
    }
  end

  # Une session mène à son onglet Tâches. Le projet du pôle n'offre plus de lien
  # « Ouvrir le projet » (on y travaille déjà ici).
  def self.ouvrir(root)
    return unless root

    { libelle: I18n.t("academio.tasks.open_session"), url: Academio::LiensReact.session(root.id, "tasks") }
  end

  def self.sessions_du_filtre(projects)
    today = Date.current
    upcoming, past = projects.partition { |p| !passee_pour_filtre?(p, today) }
    far = Date.new(9999)
    # Pôle (hors academy) d'abord, puis sessions par premier jour.
    upcoming = upcoming.sort_by { |p| [ p.academy? ? 1 : 0, p.academy_first_day || far, p.name ] }
    past = past.sort_by { |p| [ p.academy_last_day || p.academy_first_day || Date.new(1), p.name ] }.reverse
    upcoming.map { |p| ligne_session(p, "a_venir") } + past.map { |p| ligne_session(p, "passees") }
  end

  def self.passee_pour_filtre?(project, today)
    return false unless project.academy?
    return true if project.academy_cancelled? || project.academy_status == "done"

    last = project.academy_last_day
    last.present? && last < today
  end

  def self.ligne_session(project, group)
    academy = project.academy?
    {
      id: project.id,
      nom: project.name,
      du: (project.academy_first_day&.iso8601 if academy),
      au: (project.academy_last_day&.iso8601 if academy),
      groupe: group
    }
  end
end
