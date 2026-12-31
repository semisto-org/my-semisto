# v2 : l'onglet « Activité » d'un projet (`Projects::ActivityController#feed`
# et `#page` en v1), pour l'app React. Ce modèle ne fait que METTRE EN FORME :
# le fil lui-même (le SQL, la tranche, les journées, les silences, les replis
# par objet gouvernant, le pointage) vient du moteur partagé de la v1
# (`ActivityDays`, `EventCursor`), appelé par `Api::V1::MyProjectActivitiesController`
# exactement comme le fait l'écran v1.
#
# Aucune règle d'accès n'est réécrite ici :
#   · le projet se résout comme la page d'accueil v2 (`ProjectHome.trouver` :
#     l'un de mes hubs, `Project.openable_by`, ni gabarit, ni Builder), PUIS
#     avec la garde de l'écran v1 du fil (`Projects::ActivityController#visible?`,
#     c'est-à-dire `Project.accessible_to`) : un lecteur d'un projet sur
#     invitation n'a pas de fil en v1 (le cadre répond 404), il n'en a pas ici ;
#   · les événements sont ceux d'`Event.visible_to`, dans le hub du projet.
#
# Une seule chose est retirée par rapport au rendu v1 : un élément mis à la
# corbeille (lui ou son parent direct) ne remonte pas. La v1 l'affichait et
# menait à une page fermée ; l'API ne montre jamais plus que l'écran.
#
# Le projet étant fixé, le résumé de la journée n'a qu'un bloc : ses lignes
# sont mises à plat (`rows`), dans l'ordre de la v1 : les gestes sans objet
# (renommage, réglage), les replis (le plan, le Hill Chart), puis les objets
# touchés, avec qui y a touché et ce qui s'y est passé.
class ProjectActivity
  MAX_PEOPLE = 5

  # Le projet `id`, si `user` peut lire son fil ; sinon nil.
  def self.find(user, id)
    project = ProjectHome.find(user, id)
    return nil unless project
    return nil unless Project.accessible_to(user, project.hub).exists?(id: project.id)

    project
  end

  # Les recordings de la journée à la corbeille, ou dont le parent l'est (un
  # commentaire sous un message jeté, une tâche dans une liste jetée). En une
  # requête pour toute la journée. Partagé avec « Mon activité » (`MyActivity`).
  def self.discarded(events)
    ids = events.filter_map { |e| e.target_id if e.target_type == "Recording" }
    ids |= events.filter_map { |e| e.target.id if e.target.is_a?(Recording) }
    return Set.new if ids.empty?

    Recording.where(id: ids)
             .joins("LEFT JOIN recordings parents_jetes ON parents_jetes.id = recordings.parent_id")
             .where("recordings.status = 'trashed' OR parents_jetes.status = 'trashed'")
             .pluck(:id).to_set
  end

  def self.helps = ApplicationController.helpers

  # L'encart de pointage d'une journée (`TimesheetDaySummary::DayView`), ou nil.
  def self.clocking(p)
    return nil unless p

    {
      total: p.total.to_f, total_label: helps.hours_label(p.total),
      rows: p.rows.map do |l|
        { id: l.user.id, name: l.user.display_name, first_name: helps.dash_first_name(l.user),
          hours: l.hours.to_f, hours_label: helps.hours_label(l.hours) }
      end
    }
  end

  # Le pôle d'un projet pour la pastille (clé, libellé, couleur), ou nil.
  def self.pole(pole)
    return nil unless pole&.enabled?

    { key: pole.canonical_key.presence || "pole-#{pole.id}", label: pole.label,
      color: helps.pole_color_of(pole) }
  end

  # Les lignes d'une journée (gestes, replis, objets touchés), à partir des
  # blocs de `ActivityDays#wrap_up`. Partagé avec le fil du hub (`HubActivity`),
  # qui les rend par projet : une seule mise en forme pour les deux écrans.
  def self.rows(events, blocks, in_trash)
    by_target = events.select { |e| e.target_type == "Recording" }.group_by(&:target_id)

    blocks.flat_map do |block|
      actions = Array(block[:others]).map do |e|
        { kind: "geste", id: "e#{e.id}", actor: e.actor&.display_name, text: text(helps.activity_summary(e)) }
      end
      fallbacks = Array(block[:folds]).reject { |r| in_trash.include?(r[:recording].id) }.map do |r|
        { kind: "repli", id: "r#{r[:recording].id}", recording_id: r[:recording].id,
          text: I18n.t("activity.folded.#{r[:kind]}"),
          actors: helps.activity_group_actors(r[:events]),
          link: link(r[:recording]) }
      end
      objects = Array(block[:targets]).reject { |c| in_trash.include?(c.id) }.map do |target|
        own = by_target[target.id] || []
        { kind: "objet", id: "o#{target.id}", recording_id: target.id,
          title: target.title.presence,
          type: helps.recordable_label(target.recordable_type),
          digest: own.any? ? helps.activity_group_label(own) : nil,
          actors: own.any? ? helps.activity_group_actors(own) : nil,
          link: link(target) }
      end
      actions + fallbacks + objects
    end
  end

  # Un élément dont l'écran React existe (`LinkV2`) s'ouvre là ; le reste dans
  # la v1, par la porte /ouvrir (qui pose le hub de l'élément dans la session).
  def self.link(recording)
    app = LinkV2.app_path(recording)
    app ? { app: app } : { v1: "/open/recording/#{recording.id}" }
  end

  # `activity_summary` rend un fragment HTML (le titre en italique) : le texte
  # seul voyage, entités décodées, et React l'échappe à l'affichage. `squish`
  # remplace aussi les espaces insécables : on les remet dans les guillemets,
  # pour qu'un « ne reste jamais seul en fin de ligne à 320 px.
  def self.text(html)
    Nokogiri::HTML5.fragment(html.to_s).text.squish.gsub("« ", "«\u00A0").gsub(" »", "\u00A0»")
  end

  attr_reader :user, :project, :hub

  # `days` : la sortie de `ActivityDays#build_days` ; `more_available` : celle de
  # `EventCursor#next_event_cursor` ; `continuation` : `continuation_of?`.
  def initialize(user, project, days:, more_available:, continuation:)
    @user = user
    @project = project
    @hub = project.hub
    @days = days
    @next_part = more_available
    @continuation = continuation
  end

  def as_json(*)
    {
      project: {
        id: project.id, name: project.name, hub_id: project.hub_id,
        kind: I18n.t("enums.project_kind.#{project.kind}", default: project.kind),
        pole: pole(project.pole),
        archived: project.status == "archived"
      },
      tabs: tabs,
      days: @days.each_with_index.map { |day, index| day(day, more_available: @continuation && index.zero?) },
      more_available: @next_part && { cursor_at: @next_part[:at], cursor_id: @next_part[:id], after_day: @next_part[:day] }
    }
  end

  private

  def helps = ApplicationController.helpers

  # Les onglets React voisins à proposer dans la barre (les mêmes conditions
  # que la barre de l'accueil v2 : un outil-onglet à racine active).
  def tabs
    tools = project.tab_tools(hub).includes(:root_recording).to_a
    a = ->(kind) { tools.any? { |t| t.kind == kind && t.root_recording&.status == "active" } }
    { messages: a.call("message_board"), tasks: a.call("todoset"), documents: a.call("vault") }
  end

  def day(day, more_available:)
    events = day[:events]
    in_trash = self.class.discarded(events)
    rows = rows(events, Array(day[:wrap_up]), in_trash)
    # Les personnes actives se comptent sur ce qui reste visible : une journée
    # dont tout est parti à la corbeille n'annonce personne au-dessus de
    # « Rien d'autre n'a bougé ». Même règle que `build_days` (acteurs uniques
    # des événements de la tranche), appliquée aux événements montrés.
    visible = rows.empty? ? [] : events.reject { |e| e.target_type == "Recording" && in_trash.include?(e.target_id) }
    people = visible.map(&:actor).compact.uniq
    {
      date: day[:date].iso8601,
      # Une journée coupée par la frontière de tranche : ni date, ni compte, ni
      # pointage (ils ont été dits par la tranche précédente), comme `activity/_days`.
      more_available: more_available,
      silence: day[:silence].to_i,
      active: visible.map(&:actor_id).uniq.size,
      people: people.first(MAX_PEOPLE).map { |u| { id: u.id, name: u.display_name } },
      clocking: more_available ? nil : clocking(day[:clocking]),
      rows: rows
    }
  end

  def clocking(p) = self.class.clocking(p)

  def rows(events, blocks, in_trash)
    self.class.rows(events, blocks, in_trash)
  end

  def pole(pole) = self.class.pole(pole)
end
