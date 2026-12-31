# v2 : l'onglet « Tâches » de l'Academy (`GET /api/v1/my/academy/tasks`).
# Chaque projet porte la matière de l'onglet Tâches d'un projet v2
# (`ProjectTasks#as_json`), précédée de ce que l'en-tête de son bloc montre en
# v1 : pastille du type, dates de la session, « Ouvrir la session / le projet ».
class AcademyTasksResource
  include Alba::Resource

  root_key :academy_tasks

  attribute(:tabs) { |_| AcademyActivitiesResource.tabs }
  attribute(:filter) { |h| { mine: h[:mine], session_id: h[:chosen]&.id } }
  # Filtre « session » : à venir / en cours d'abord, puis les passées (date
  # décroissante). Le projet du pôle (sans dates) reste en tête du premier groupe.
  attribute(:sessions) { |h| self.class.filter_sessions(h[:projects]) }
  # « Dans » : les projets où l'on peut poser une tâche.
  attribute(:destinations) do |h|
    h[:projects].select { |p| p.writable_by?(Current.user) }.map { |p| { id: p.id, name: p.name } }
  end
  attribute(:people) { |h| h[:people].map { |u| { id: u.id, name: u.full_name } } }
  attribute(:projects) { |h| h[:blocks].map { |project, tasks| self.class.block(project, tasks) } }

  def self.block(project, tasks)
    academy = project.kind == "academy"
    root = academy ? project.training_root : nil
    {
      id: project.id,
      name: project.name,
      color: project.training_type&.color.presence,
      from: (project.academy_first_day&.iso8601 if academy),
      until: (project.academy_last_day&.iso8601 if academy),
      open_action: open_action(root),
      **tasks
    }
  end

  # Une session mène à son onglet Tâches. Le projet du pôle n'offre plus de lien
  # « Ouvrir le projet » (on y travaille déjà ici).
  def self.open_action(root)
    return unless root

    { label: I18n.t("academio.tasks.open_session"), url: Academio::ReactLinks.session(root.id, "tasks") }
  end

  def self.filter_sessions(projects)
    today = Date.current
    upcoming, past = projects.partition { |p| !past_for_filter?(p, today) }
    far = Date.new(9999)
    # Pôle (hors academy) d'abord, puis sessions par premier jour.
    upcoming = upcoming.sort_by { |p| [ p.academy? ? 1 : 0, p.academy_first_day || far, p.name ] }
    past = past.sort_by { |p| [ p.academy_last_day || p.academy_first_day || Date.new(1), p.name ] }.reverse
    upcoming.map { |p| session_row(p, "a_venir") } + past.map { |p| session_row(p, "passees") }
  end

  def self.past_for_filter?(project, today)
    return false unless project.academy?
    return true if project.academy_cancelled? || project.academy_status == "done"

    last = project.academy_last_day
    last.present? && last < today
  end

  def self.session_row(project, group)
    academy = project.academy?
    {
      id: project.id,
      name: project.name,
      from: (project.academy_first_day&.iso8601 if academy),
      until: (project.academy_last_day&.iso8601 if academy),
      group: group
    }
  end
end
