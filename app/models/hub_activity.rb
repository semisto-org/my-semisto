# v2 : le fil d'activité du HUB (`ActivityController#feed` et `#page` en v1),
# pour l'app React. Comme `ProjectActivity`, ce modèle ne fait que METTRE EN
# FORME : le SQL du fil (`Event.visible_to`, donc l'accès projet honoré en SQL),
# les tranches, les journées, les silences, les replis et le pointage viennent
# du moteur partagé de la v1 (`ActivityDays`, `EventCursor`), appelé par
# `Api::V1::MyHubActivitiesController` exactement comme l'écran v1.
#
# La différence avec l'onglet d'un projet : une journée touche plusieurs projets.
# Ses lignes sont donc rangées PAR PROJET (`projects`), dans l'ordre du résumé v1
# (les projets étoilés d'abord, puis par nom), chacun avec sa pastille de pôle.
# Les lignes elles-mêmes sont celles de l'onglet du projet (`ProjectActivity.lignes`).
#
# Les choix des deux filtres (projets, personnes) sont ceux de l'écran v1 : les
# projets que JE peux lire (`Project.accessible_to`), les membres du hub. Proposer
# un projet dont on ne verrait aucun événement serait un filtre qui ment.
class HubActivity
  MAX_PEOPLE = 5

  def self.filterable_projects(user, hub)
    Project.accessible_to(user, hub).active.where(is_template: false).includes(:pole).to_a.sort_by { |p| p.name.to_s.downcase }
  end

  attr_reader :hub

  # `days` : `build_days` ; `more_available` : `next_event_cursor` ; `continuation` :
  # `continuation_of?` ; `projects`, `people` : les choix des filtres ;
  # `filters` : ce qui a réellement été appliqué.
  def initialize(hub, days:, more_available:, continuation:, projects:, people:, filters:)
    @hub = hub
    @days = days
    @next_part = more_available
    @continuation = continuation
    @projects = projects
    @people = people
    @filters = filters
  end

  def as_json(*)
    {
      filters: @filters,
      projects: @projects.map { |p| { id: p.id, name: p.name, pole: ProjectActivity.pole(p.pole) } },
      people: @people.map { |u| { id: u.id, name: u.display_name } },
      days: @days.each_with_index.map { |day, index| day(day, more_available: @continuation && index.zero?) },
      more_available: @next_part && { cursor_at: @next_part[:at], cursor_id: @next_part[:id], after_day: @next_part[:day] }
    }
  end

  private

  def day(day, more_available:)
    events = day[:events]
    in_trash = ProjectActivity.discarded(events)
    groups = Array(day[:wrap_up]).filter_map do |block|
      project = block[:project]
      rows = ProjectActivity.rows(events, [ block ], in_trash)
      next if project.nil? || rows.empty?

      { id: project.id, name: project.name, pole: ProjectActivity.pole(project.pole), starred: block[:starred] == true, rows: rows }
    end
    # Les personnes actives se comptent sur ce qui reste visible (corbeille exclue).
    visible = groups.empty? ? [] : events.reject { |e| e.target_type == "Recording" && in_trash.include?(e.target_id) }
    people = visible.map(&:actor).compact.uniq
    {
      date: day[:date].iso8601,
      more_available: more_available,
      silence: day[:silence].to_i,
      active: visible.map(&:actor_id).uniq.size,
      people: people.first(MAX_PEOPLE).map { |u| { id: u.id, name: u.display_name } },
      clocking: more_available ? nil : ProjectActivity.clocking(day[:clocking]),
      projects: groups
    }
  end
end
