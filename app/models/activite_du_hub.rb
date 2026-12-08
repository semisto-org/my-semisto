# v2 : le fil d'activité du HUB (`ActivityController#feed` et `#page` en v1),
# pour l'app React. Comme `ActiviteDuProjet`, ce modèle ne fait que METTRE EN
# FORME : le SQL du fil (`Event.visible_to`, donc l'accès projet honoré en SQL),
# les tranches, les journées, les silences, les replis et le pointage viennent
# du moteur partagé de la v1 (`ActivityDays`, `EventCursor`), appelé par
# `Api::V1::MyHubActivitiesController` exactement comme l'écran v1.
#
# La différence avec l'onglet d'un projet : une journée touche plusieurs projets.
# Ses lignes sont donc rangées PAR PROJET (`projets`), dans l'ordre du résumé v1
# (les projets étoilés d'abord, puis par nom), chacun avec sa pastille de pôle.
# Les lignes elles-mêmes sont celles de l'onglet du projet (`ActiviteDuProjet.lignes`).
#
# Les choix des deux filtres (projets, personnes) sont ceux de l'écran v1 : les
# projets que JE peux lire (`Project.accessible_to`), les membres du hub. Proposer
# un projet dont on ne verrait aucun événement serait un filtre qui ment.
class ActiviteDuHub
  PERSONNES_MAX = 5

  def self.projets_filtrables(user, hub)
    Project.accessible_to(user, hub).active.where(is_template: false).includes(:pole).to_a.sort_by { |p| p.name.to_s.downcase }
  end

  attr_reader :hub

  # `jours` : `build_days` ; `suite` : `next_event_cursor` ; `continuation` :
  # `continuation_of?` ; `projets`, `personnes` : les choix des filtres ;
  # `filtres` : ce qui a réellement été appliqué.
  def initialize(hub, jours:, suite:, continuation:, projets:, personnes:, filtres:)
    @hub = hub
    @jours = jours
    @suite = suite
    @continuation = continuation
    @projets = projets
    @personnes = personnes
    @filtres = filtres
  end

  def as_json(*)
    {
      filtres: @filtres,
      projets: @projets.map { |p| { id: p.id, name: p.name, pole: ActiviteDuProjet.pole(p.pole) } },
      personnes: @personnes.map { |u| { id: u.id, name: u.display_name } },
      jours: @jours.each_with_index.map { |jour, index| jour(jour, suite: @continuation && index.zero?) },
      suite: @suite && { cursor_at: @suite[:at], cursor_id: @suite[:id], after_day: @suite[:day] }
    }
  end

  private

  def jour(jour, suite:)
    evenements = jour[:events]
    a_la_corbeille = ActiviteDuProjet.jetes(evenements)
    groupes = Array(jour[:wrap_up]).filter_map do |bloc|
      projet = bloc[:project]
      lignes = ActiviteDuProjet.lignes(evenements, [ bloc ], a_la_corbeille)
      next if projet.nil? || lignes.empty?

      { id: projet.id, name: projet.name, pole: ActiviteDuProjet.pole(projet.pole), starred: bloc[:starred] == true, lignes: lignes }
    end
    # Les personnes actives se comptent sur ce qui reste visible (corbeille exclue).
    visibles = groupes.empty? ? [] : evenements.reject { |e| e.target_type == "Recording" && a_la_corbeille.include?(e.target_id) }
    gens = visibles.map(&:actor).compact.uniq
    {
      date: jour[:date].iso8601,
      suite: suite,
      silence: jour[:silence].to_i,
      actifs: visibles.map(&:actor_id).uniq.size,
      personnes: gens.first(PERSONNES_MAX).map { |u| { id: u.id, name: u.display_name } },
      pointage: suite ? nil : ActiviteDuProjet.pointage(jour[:pointage]),
      projets: groupes
    }
  end
end
