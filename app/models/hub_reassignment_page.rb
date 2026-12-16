# v2 : « Réassigner le travail de quelqu'un » en React (`/app/hub/settings/reassign`),
# le jumeau de l'écran v1 `HubSettings::ReassignmentsController#new`, en deux
# temps : de QUI (et éventuellement dans un seul projet), puis COMBIEN avant de
# choisir quoi en faire. Le geste reste `MassReassignment` (validation et
# application), sans une règle recopiée ici.
#
# Tout se lit dans le hub donné ; le contrôleur ne l'appelle qu'après la garde
# admin. Code et clés en anglais, libellés en français (ceux de la v1) ; une
# personne se dit par son prénom (`display_name`), comme la v1.
class HubReassignmentPage
  attr_reader :hub, :actor

  def initialize(hub:, actor:)
    @hub = hub
    @actor = actor
  end

  def people = hub.users.par_nom

  def projects = hub.projects.active.where(is_template: false).includes(:pole).order(:name)

  def find_person(id) = id.present? ? people.find_by(id: id) : nil
  def find_project(id) = id.present? ? projects.find_by(id: id) : nil

  def build(person:, project:, action:, target: nil)
    MassReassignment.new(hub: hub, person: person, project: project, action: action, target: target, actor: actor)
  end

  # L'écran : les personnes et les projets, les trois gestes, et, une personne
  # choisie, ce que le geste toucherait (compté avant d'agir).
  def as_json(person:, project:)
    counts = person && build(person: person, project: project, action: "unassign").counts
    {
      people: people.map { |u| { id: u.id, name: u.display_name } },
      projects: projects.map { |p| { id: p.id, name: p.name, pole: p.pole&.label } },
      actions: MassReassignment::ACTIONS.map do |key|
        { key: key, label: I18n.t("ui.reassign_action_#{key}"), hint: I18n.t("ui.reassign_action_#{key}_hint") }
      end,
      person_id: person&.id,
      project_id: project&.id,
      counts: (counts && {
        todos: counts["Todo"], cards: counts["Card"], total: counts.values.sum,
        text: I18n.t("ui.reassign_counts", todos: I18n.t("ui.reassign_counts_todos", count: counts["Todo"]),
                                           cards: I18n.t("ui.reassign_counts_cards", count: counts["Card"]), person: person.display_name,
                                           perimetre: project ? project.name : I18n.t("ui.reassign_all_projects_inline"))
      })
    }
  end
end
