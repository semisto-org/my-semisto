# v2 : « Mon activité » (`MyActivityController` en v1, #742), pour l'app React.
# Ce modèle ne fait que METTRE EN FORME : le fil (le SQL, la tranche, les
# journées, les silences, les fournées) vient du moteur partagé de la v1
# (`ActivityDays`, `EventCursor`), appelé par `Api::V1::MyActivityController`
# exactement comme le fait l'écran v1.
#
# Le périmètre est celui de la v1, écrit une fois ici (`evenements`) et lu par
# les deux écrans : MES événements, dans le hub courant, l'accès projet honoré
# (`Event.visible_to` d'abord : un projet sur invitation que j'ai quitté garde
# mes anciens événements, et les relire serait une porte dérobée).
#
# Comme l'onglet « Activité » d'un projet v2, un élément mis à la corbeille (lui
# ou son parent direct) ne remonte pas : l'API ne montre jamais plus que l'écran.
class MonActivite
  PAGE_LIMIT = 100
  EXTRAIT_MAX = 280

  # MES événements du hub, filtrés par `q` (titre de l'élément ou nom du projet),
  # du plus récent au plus ancien. Le curseur s'applique APRÈS (EventCursor).
  # `actor` : ceux d'une autre personne du hub (le rapport « Ce que X a fait
  # récemment », v1 `reports#person_activity`), lus avec MES droits : un projet
  # où je n'entre pas n'en montre rien.
  def self.evenements(user, hub, q: nil, actor: user, depuis: nil)
    scope = Event.visible_to(user, hub).where(actor_id: actor.id)
    scope = scope.where(created_at: depuis..) if depuis
    scope = scope.where(ActivityDays::FILTER_SQL, q: "%#{Event.sanitize_sql_like(q)}%") if q.present?
    # `id` en second critère de tri : deux événements de la même microseconde
    # doivent avoir un ordre STABLE, sinon la frontière entre deux tranches en perd un.
    scope.includes(:actor, :bucket, target: :recordable).order(created_at: :desc, id: :desc)
  end

  # `jours` : la sortie de `ActivityDays#build_days` (avec `fold_creations`) ;
  # `suite` : celle de `EventCursor#next_event_cursor` ; `continuation` : `continuation_of?`.
  def initialize(jours:, suite:, continuation:)
    @jours = jours
    @suite = suite
    @continuation = continuation
  end

  def as_json(*)
    {
      jours: @jours.each_with_index.map { |jour, index| jour(jour, suite: @continuation && index.zero?) },
      suite: @suite && { cursor_at: @suite[:at], cursor_id: @suite[:id], after_day: @suite[:day] }
    }
  end

  # Les chemins de la frise v1 (`activity_item_path`) demandent les routes, que
  # le mandataire de helpers ne porte pas hors d'une vue.
  class Chemins
    include Rails.application.routes.url_helpers
    include ActionView::RecordIdentifier # `dom_id`, pour les lignes de Campfire et de Ping
    include ActivityHelper
  end

  private

  # Certains helpers de la frise v1 sont privés à leur module : on les appelle
  # tels quels plutôt que de les recopier.
  def aides = ApplicationController.helpers

  def chemins = (@chemins ||= Chemins.new)

  def jour(jour, suite:)
    {
      date: jour[:date].iso8601,
      aujourdhui: jour[:date] == Date.current,
      # Une journée coupée par la frontière de tranche : ni badge ni silence
      # (ils ont été dits par la tranche précédente), comme `my_activity/_timeline`.
      suite: suite,
      silence: suite ? 0 : jour[:silence].to_i,
      entrees: jour[:subjects].map { |groupe| entree(groupe) }
    }
  end

  # Un sujet : un événement seul, plusieurs gestes sur le même élément, ou une
  # fournée (créations consécutives du même type, même projet).
  def entree(groupe)
    dernier = groupe.first
    fournee = groupe.size > 1 && dernier.action.to_s == "created"
    titre = aides.activity_target_title(dernier)
    phrase =
      if fournee
        "#{I18n.t("activity.actions.created")} #{I18n.t("ui.my_activity_batch", count: groupe.size)}"
      elsif groupe.size > 1
        [ aides.activity_group_label(groupe), (titre.present? ? "« #{titre} »" : nil) ].compact.join(" ")
      else
        texte(aides.activity_summary(dernier))
      end
    {
      id: "e#{dernier.id}",
      at: dernier.created_at.iso8601,
      heure: aides.send(:activity_time_label, dernier.created_at),
      phrase: phrase,
      contexte: aides.activity_context_label(dernier).presence,
      extrait: aides.send(:activity_excerpt, dernier)&.truncate(EXTRAIT_MAX, separator: " "),
      # Une fournée n'a pas de lien d'ensemble : chacun de ses éléments porte le sien.
      lien: fournee ? nil : lien(dernier),
      elements: fournee ? elements(groupe) : []
    }
  end

  def elements(groupe)
    groupe.filter_map do |e|
      titre = aides.activity_target_title(e)
      next if titre.blank?

      { id: "e#{e.id}", titre: titre, coche: aides.send(:activity_todo_checked?, e.target) ? true : false, lien: lien(e) }
    end
  end

  # Un message s'ouvre dans sa page React ; tout le reste au chemin même de la
  # frise v1 (`activity_item_path`). Le fil ne parle que du hub de la session,
  # donc ce chemin s'ouvre tel quel, et il couvre ce que la porte /ouvrir ne
  # couvre pas : un élément archivé, une fiche de l'annuaire (Contacto).
  def lien(evenement)
    cible = evenement.target
    return { app: "/projets/#{cible.bucket_id}/messages/#{cible.id}" } if cible.is_a?(Recording) && cible.recordable_type == "Message"

    chemin = chemins.activity_item_path(evenement)
    chemin ? { v1: chemin } : nil
  end

  # `activity_summary` rend un fragment HTML (le titre en italique) : le texte
  # seul voyage, entités décodées, et React l'échappe à l'affichage.
  def texte(html)
    Nokogiri::HTML5.fragment(html.to_s).text.squish.gsub("« ", "« ").gsub(" »", " »")
  end
end
