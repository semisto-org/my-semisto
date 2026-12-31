# v2 : le fil d'activité du HUB (`ActivityController#feed` et `#page` en v1),
# pour l'app React. Comme `ProjectActivity`, ce modèle ne fait que METTRE EN
# FORME : le SQL du fil (`Event.visible_to`, donc l'accès projet honoré en SQL),
# les tranches, les journées, les silences, les replis et le pointage viennent
# du moteur partagé de la v1 (`ActivityDays`, `EventCursor`), appelé par
# `Api::V1::MyHubActivitiesController` exactement comme l'écran v1.
#
# La différence avec l'onglet d'un projet : une journée touche plusieurs projets.
# Ses lignes sont donc rangées PAR PROJET (`projets`), dans l'ordre du résumé v1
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

  # `jours` : `build_days` ; `suite` : `next_event_cursor` ; `continuation` :
  # `continuation_of?` ; `projets`, `personnes` : les choix des filtres ;
  # `filtres` : ce qui a réellement été appliqué.
  def initialize(hub, jours:, suite:, continuation:, projets:, personnes:, filtres:)
    @hub = hub
    @days = jours
    @next_part = suite
    @continuation = continuation
    @projects = projets
    @people = personnes
    @filters = filtres
  end

  def as_json(*)
    {
      filtres: @filters,
      projets: @projects.map { |p| { id: p.id, name: p.name, pole: ProjectActivity.pole(p.pole) } },
      personnes: @people.map { |u| { id: u.id, name: u.display_name } },
      jours: @days.each_with_index.map { |day, index| jour(day, suite: @continuation && index.zero?) },
      suite: @next_part && { cursor_at: @next_part[:at], cursor_id: @next_part[:id], after_day: @next_part[:day] }
    }
  end

  private

  def jour(day, suite:)
    events = day[:events]
    in_trash = ProjectActivity.discarded(events)
    groups = Array(day[:wrap_up]).filter_map do |block|
      project = block[:project]
      rows = ProjectActivity.lignes(events, [ block ], in_trash)
      next if project.nil? || rows.empty?

      { id: project.id, name: project.name, pole: ProjectActivity.pole(project.pole), starred: block[:starred] == true, lignes: rows }
    end
    # Les personnes actives se comptent sur ce qui reste visible (corbeille exclue).
    visible = groups.empty? ? [] : events.reject { |e| e.target_type == "Recording" && in_trash.include?(e.target_id) }
    people = visible.map(&:actor).compact.uniq
    {
      date: day[:date].iso8601,
      suite: suite,
      silence: day[:silence].to_i,
      actifs: visible.map(&:actor_id).uniq.size,
      personnes: people.first(MAX_PEOPLE).map { |u| { id: u.id, name: u.display_name } },
      pointage: suite ? nil : ProjectActivity.pointage(day[:pointage]),
      projets: groups
    }
  end
end
