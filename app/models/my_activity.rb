# v2 : « Mon activité » (`MyActivityController` en v1, #742), pour l'app React.
# Ce modèle ne fait que METTRE EN FORME : le fil (le SQL, la tranche, les
# journées, les silences, les fournées) vient du moteur partagé de la v1
# (`ActivityDays`, `EventCursor`), appelé par `Api::V1::MyActivityController`
# exactement comme le fait l'écran v1.
#
# Le périmètre est celui de la v1, écrit une fois ici (`events`) et lu par
# les deux écrans : MES événements, dans le hub courant, l'accès projet honoré
# (`Event.visible_to` d'abord : un projet sur invitation que j'ai quitté garde
# mes anciens événements, et les relire serait une porte dérobée).
#
# Comme l'onglet « Activité » d'un projet v2, un élément mis à la corbeille (lui
# ou son parent direct) ne remonte pas : l'API ne montre jamais plus que l'écran.
class MyActivity
  PAGE_LIMIT = 100
  MAX_EXCERPT = 280

  # MES événements du hub, filtrés par `q` (titre de l'élément ou nom du projet),
  # du plus récent au plus ancien. Le curseur s'applique APRÈS (EventCursor).
  # `actor` : ceux d'une autre personne du hub (le rapport « Ce que X a fait
  # récemment », v1 `reports#person_activity`), lus avec MES droits : un projet
  # où je n'entre pas n'en montre rien.
  def self.events(user, hub, q: nil, actor: user, since: nil)
    scope = Event.visible_to(user, hub).where(actor_id: actor.id)
    scope = scope.where(created_at: since..) if since
    scope = scope.where(ActivityDays::FILTER_SQL, q: "%#{Event.sanitize_sql_like(q)}%") if q.present?
    # `id` en second critère de tri : deux événements de la même microseconde
    # doivent avoir un ordre STABLE, sinon la frontière entre deux tranches en perd un.
    scope.includes(:actor, :bucket, target: :recordable).order(created_at: :desc, id: :desc)
  end

  # `days` : la sortie de `ActivityDays#build_days` (avec `fold_creations`) ;
  # `more_available` : celle de `EventCursor#next_event_cursor` ; `continuation` : `continuation_of?`.
  def initialize(days:, more_available:, continuation:)
    @days = days
    @next_part = more_available
    @continuation = continuation
  end

  def as_json(*)
    {
      days: @days.each_with_index.map { |day, index| day(day, more_available: @continuation && index.zero?) },
      more_available: @next_part && { cursor_at: @next_part[:at], cursor_id: @next_part[:id], after_day: @next_part[:day] }
    }
  end

  # Les chemins de la frise v1 (`activity_item_path`) demandent les routes, que
  # le mandataire de helpers ne porte pas hors d'une vue.
  class Paths
    include Rails.application.routes.url_helpers
    include ActionView::RecordIdentifier # `dom_id`, pour les lignes de Campfire et de Ping
    include ActivityHelper
  end

  private

  # Certains helpers de la frise v1 sont privés à leur module : on les appelle
  # tels quels plutôt que de les recopier.
  def helps = ApplicationController.helpers

  def paths = (@paths ||= Paths.new)

  def day(day, more_available:)
    {
      date: day[:date].iso8601,
      today: day[:date] == Date.current,
      # Une journée coupée par la frontière de tranche : ni badge ni silence
      # (ils ont été dits par la tranche précédente), comme `my_activity/_timeline`.
      more_available: more_available,
      silence: more_available ? 0 : day[:silence].to_i,
      entries: day[:subjects].map { |group| bar_entry(group) }
    }
  end

  # Un sujet : un événement seul, plusieurs gestes sur le même élément, ou une
  # fournée (créations consécutives du même type, même projet).
  def bar_entry(group)
    last = group.first
    batch = group.size > 1 && last.action.to_s == "created"
    title = helps.activity_target_title(last)
    sentence =
      if batch
        "#{I18n.t("activity.actions.created")} #{I18n.t("ui.my_activity_batch", count: group.size)}"
      elsif group.size > 1
        [ helps.activity_group_label(group), (title.present? ? "« #{title} »" : nil) ].compact.join(" ")
      else
        text(helps.activity_summary(last))
      end
    {
      id: "e#{last.id}",
      at: last.created_at.iso8601,
      hour: helps.send(:activity_time_label, last.created_at),
      sentence: sentence,
      context: helps.activity_context_label(last).presence,
      excerpt: helps.send(:activity_excerpt, last)&.truncate(MAX_EXCERPT, separator: " "),
      # Une fournée n'a pas de lien d'ensemble : chacun de ses éléments porte le sien.
      link: batch ? nil : link(last),
      elements: batch ? elements(group) : []
    }
  end

  def elements(group)
    group.filter_map do |e|
      title = helps.activity_target_title(e)
      next if title.blank?

      { id: "e#{e.id}", title: title, checkmark: helps.send(:activity_todo_checked?, e.target) ? true : false, link: link(e) }
    end
  end

  # Un élément dont l'écran React existe (`LinkV2`) s'ouvre là ; tout le reste au
  # chemin même de la frise v1 (`activity_item_path`). Le fil ne parle que du hub de la session,
  # donc ce chemin s'ouvre tel quel, et il couvre ce que la porte /ouvrir ne
  # couvre pas : un élément archivé, une fiche de l'annuaire (Contacto).
  def link(event)
    target = event.target
    app = target.is_a?(Recording) ? LinkV2.app_path(target) : nil
    return { app: app } if app

    path = paths.activity_item_path(event)
    path ? { v1: path } : nil
  end

  # `activity_summary` rend un fragment HTML (le titre en italique) : le texte
  # seul voyage, entités décodées, et React l'échappe à l'affichage.
  def text(html)
    Nokogiri::HTML5.fragment(html.to_s).text.squish.gsub("« ", "« ").gsub(" »", " »")
  end
end
