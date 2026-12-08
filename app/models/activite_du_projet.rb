# v2 : l'onglet « Activité » d'un projet (`Projects::ActivityController#feed`
# et `#page` en v1), pour l'app React. Ce modèle ne fait que METTRE EN FORME :
# le fil lui-même (le SQL, la tranche, les journées, les silences, les replis
# par objet gouvernant, le pointage) vient du moteur partagé de la v1
# (`ActivityDays`, `EventCursor`), appelé par `Api::V1::MyProjectActivitiesController`
# exactement comme le fait l'écran v1.
#
# Aucune règle d'accès n'est réécrite ici :
#   · le projet se résout comme la page d'accueil v2 (`AccueilDuProjet.trouver` :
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
# sont mises à plat (`lignes`), dans l'ordre de la v1 : les gestes sans objet
# (renommage, réglage), les replis (le plan, le Hill Chart), puis les objets
# touchés, avec qui y a touché et ce qui s'y est passé.
class ActiviteDuProjet
  PERSONNES_MAX = 5

  # Le projet `id`, si `user` peut lire son fil ; sinon nil.
  def self.trouver(user, id)
    projet = AccueilDuProjet.trouver(user, id)
    return nil unless projet
    return nil unless Project.accessible_to(user, projet.hub).exists?(id: projet.id)

    projet
  end

  # Les recordings de la journée à la corbeille, ou dont le parent l'est (un
  # commentaire sous un message jeté, une tâche dans une liste jetée). En une
  # requête pour toute la journée. Partagé avec « Mon activité » (`MonActivite`).
  def self.jetes(evenements)
    ids = evenements.filter_map { |e| e.target_id if e.target_type == "Recording" }
    ids |= evenements.filter_map { |e| e.target.id if e.target.is_a?(Recording) }
    return Set.new if ids.empty?

    Recording.where(id: ids)
             .joins("LEFT JOIN recordings parents_jetes ON parents_jetes.id = recordings.parent_id")
             .where("recordings.status = 'trashed' OR parents_jetes.status = 'trashed'")
             .pluck(:id).to_set
  end

  def self.aides = ApplicationController.helpers

  # L'encart de pointage d'une journée (`TimesheetDaySummary::Jour`), ou nil.
  def self.pointage(p)
    return nil unless p

    {
      total: p.total.to_f, total_label: aides.hours_label(p.total),
      lignes: p.lignes.map do |l|
        { id: l.user.id, name: l.user.display_name, first_name: aides.dash_first_name(l.user),
          heures: l.hours.to_f, heures_label: aides.hours_label(l.hours) }
      end
    }
  end

  # Le pôle d'un projet pour la pastille (clé, libellé, couleur), ou nil.
  def self.pole(pole)
    return nil unless pole&.enabled?

    { key: pole.canonical_key.presence || "pole-#{pole.id}", label: pole.label,
      color: aides.pole_color_of(pole) }
  end

  # Les lignes d'une journée (gestes, replis, objets touchés), à partir des
  # blocs de `ActivityDays#wrap_up`. Partagé avec le fil du hub (`ActiviteDuHub`),
  # qui les rend par projet : une seule mise en forme pour les deux écrans.
  def self.lignes(evenements, blocs, a_la_corbeille)
    par_cible = evenements.select { |e| e.target_type == "Recording" }.group_by(&:target_id)

    blocs.flat_map do |bloc|
      gestes = Array(bloc[:others]).map do |e|
        { genre: "geste", id: "e#{e.id}", acteur: e.actor&.display_name, texte: texte(aides.activity_summary(e)) }
      end
      replis = Array(bloc[:folds]).reject { |r| a_la_corbeille.include?(r[:recording].id) }.map do |r|
        { genre: "repli", id: "r#{r[:recording].id}", recording_id: r[:recording].id,
          texte: I18n.t("activity.folded.#{r[:kind]}"),
          acteurs: aides.activity_group_actors(r[:events]),
          lien: lien(r[:recording]) }
      end
      objets = Array(bloc[:targets]).reject { |c| a_la_corbeille.include?(c.id) }.map do |cible|
        siens = par_cible[cible.id] || []
        { genre: "objet", id: "o#{cible.id}", recording_id: cible.id,
          titre: cible.title.presence,
          type: aides.recordable_label(cible.recordable_type),
          resume: siens.any? ? aides.activity_group_label(siens) : nil,
          acteurs: siens.any? ? aides.activity_group_actors(siens) : nil,
          lien: lien(cible) }
      end
      gestes + replis + objets
    end
  end

  # Un message s'ouvre dans sa page React ; le reste dans la v1, par la porte
  # /ouvrir (qui pose le hub de l'élément dans la session).
  def self.lien(recording)
    if recording.recordable_type == "Message"
      { app: "/projets/#{recording.bucket_id}/messages/#{recording.id}" }
    else
      { v1: "/ouvrir/recording/#{recording.id}" }
    end
  end

  # `activity_summary` rend un fragment HTML (le titre en italique) : le texte
  # seul voyage, entités décodées, et React l'échappe à l'affichage. `squish`
  # remplace aussi les espaces insécables : on les remet dans les guillemets,
  # pour qu'un « ne reste jamais seul en fin de ligne à 320 px.
  def self.texte(html)
    Nokogiri::HTML5.fragment(html.to_s).text.squish.gsub("« ", "«\u00A0").gsub(" »", "\u00A0»")
  end

  attr_reader :user, :projet, :hub

  # `jours` : la sortie de `ActivityDays#build_days` ; `suite` : celle de
  # `EventCursor#next_event_cursor` ; `continuation` : `continuation_of?`.
  def initialize(user, projet, jours:, suite:, continuation:)
    @user = user
    @projet = projet
    @hub = projet.hub
    @jours = jours
    @suite = suite
    @continuation = continuation
  end

  def as_json(*)
    {
      projet: {
        id: projet.id, name: projet.name, hub_id: projet.hub_id,
        kind: I18n.t("enums.project_kind.#{projet.kind}", default: projet.kind),
        pole: pole(projet.pole),
        archived: projet.status == "archived"
      },
      onglets: onglets,
      jours: @jours.each_with_index.map { |jour, index| jour(jour, suite: @continuation && index.zero?) },
      suite: @suite && { cursor_at: @suite[:at], cursor_id: @suite[:id], after_day: @suite[:day] }
    }
  end

  private

  def aides = ApplicationController.helpers

  # Les onglets React voisins à proposer dans la barre (les mêmes conditions
  # que la barre de l'accueil v2 : un outil-onglet à racine active).
  def onglets
    outils = projet.tab_tools(hub).includes(:root_recording).to_a
    a = ->(kind) { outils.any? { |t| t.kind == kind && t.root_recording&.status == "active" } }
    { messages: a.call("message_board"), taches: a.call("todoset"), documents: a.call("vault") }
  end

  def jour(jour, suite:)
    evenements = jour[:events]
    a_la_corbeille = self.class.jetes(evenements)
    lignes = lignes(evenements, Array(jour[:wrap_up]), a_la_corbeille)
    # Les personnes actives se comptent sur ce qui reste visible : une journée
    # dont tout est parti à la corbeille n'annonce personne au-dessus de
    # « Rien d'autre n'a bougé ». Même règle que `build_days` (acteurs uniques
    # des événements de la tranche), appliquée aux événements montrés.
    visibles = lignes.empty? ? [] : evenements.reject { |e| e.target_type == "Recording" && a_la_corbeille.include?(e.target_id) }
    gens = visibles.map(&:actor).compact.uniq
    {
      date: jour[:date].iso8601,
      # Une journée coupée par la frontière de tranche : ni date, ni compte, ni
      # pointage (ils ont été dits par la tranche précédente), comme `activity/_days`.
      suite: suite,
      silence: jour[:silence].to_i,
      actifs: visibles.map(&:actor_id).uniq.size,
      personnes: gens.first(PERSONNES_MAX).map { |u| { id: u.id, name: u.display_name } },
      pointage: suite ? nil : pointage(jour[:pointage]),
      lignes: lignes
    }
  end

  def pointage(p) = self.class.pointage(p)

  def lignes(evenements, blocs, a_la_corbeille)
    self.class.lignes(evenements, blocs, a_la_corbeille)
  end

  def pole(pole) = self.class.pole(pole)
end
