# v2 : la recherche, tous mes hubs fusionnés (comme « Mes tâches », l'Agenda et
# les Projets).
#
# Aucune règle d'accès n'est réécrite ici. Hub par hub, on reprend celle de
# l'écran v1 (`SearchController#build_results`) :
#   · `Recording.visible_to(user, hub)` : le projet est dans le hub ET (ouvert à
#     tous, OU j'en suis membre, OU je suis admin du hub). Ni `openable_by` ni
#     la vitrine Academy : une session dont je ne suis pas ne remonte pas dans
#     une recherche (ISC-1073/1074) ;
#   · `Recording.search` : titre ou corps riche, insensible aux accents, jamais
#     `builder_notes` (ISC-1152) ;
#   · `active` : ni corbeille ni archivé.
# Les facettes simples de la v1 suivent : outil, tri, période.
class RecherchePersonnelle
  OUTILS = SearchController::TOOL_FACETS
  TRIS = SearchController::SORTS
  PERIODES = SearchController::TIME_RANGES
  LIMITE = 100 # comme la v1, mais pour tous les hubs réunis
  EXTRAIT = 160
  Q_MAX = 200 # au-delà, ce n'est plus une recherche

  attr_reader :user, :q, :outil, :tri, :periode

  def initialize(user, q:, outil: nil, tri: nil, periode: nil)
    @user = user
    @q = q.to_s.strip.first(Q_MAX)
    @outil = OUTILS.key?(outil.to_s) ? outil.to_s : nil
    @tri = TRIS.include?(tri.to_s) ? tri.to_s : "best_match"
    @periode = PERIODES.include?(periode.to_s) ? periode.to_s : "last_12_months"
  end

  def hubs
    @hubs ||= user.memberships.includes(:hub).order(:created_at, :id).map(&:hub)
  end

  def as_json(*)
    {
      q: q, outil: outil, tri: tri, periode: periode,
      hubs: hubs.map { |h| { id: h.id, name: h.name } },
      outils: OUTILS.keys.map { |k| { key: k, label: I18n.t("ui.search_facet_#{k}") } },
      resultats: resultats,
      tronque: tronque?
    }
  end

  def resultats
    return [] if q.blank?

    @resultats ||= begin
      # Un même recording peut sortir de plusieurs hubs : l'exception Builder de
      # `visible_to` ouvre le projet builder depuis CHACUN de mes hubs. On le
      # garde une fois, sous le hub de son projet s'il est à moi, sinon sous le
      # premier des miens qui le montre (comme la porte /ouvrir).
      vus = {}
      hubs.each do |hub|
        du_hub(hub).each do |r|
          vus[r.id] = [ r, hub ] if !vus.key?(r.id) || r.bucket.hub_id == hub.id
        end
      end
      lignes = tries(vus.values)
      @tronque = lignes.size > LIMITE
      lignes = lignes.first(LIMITE)
      precharger(lignes.map(&:first))
      lignes.map { |r, hub| ligne(r, hub) }
    end
  end

  # Plus de LIMITE résultats : l'écran le dit (« précise ta recherche »).
  def tronque?
    resultats
    @tronque || false
  end

  private

  # La requête de l'écran v1 (`SearchController#build_results`), ordre compris,
  # AVANT la limite. Une ligne de plus que la limite dit qu'on a tronqué.
  def du_hub(hub)
    scope = Recording.visible_to(user, hub).active.search(q)
                     .preload(:creator, :recordable, bucket: :hub, parent: [ :parent, :recordable ])
    scope = scope.where(recordable_type: OUTILS[outil]) if outil
    scope = scope.where("recordings.updated_at >= ?", 12.months.ago) if periode == "last_12_months"
    scope.search_order(q, tri).limit(LIMITE + 1).to_a
  end

  # La fusion des hubs garde l'ordre de la v1 : le rang `match_rank` (titre
  # avant corps) calculé par la base, puis la fraîcheur.
  def tries(lignes)
    lignes.sort_by do |r, _|
      rang = tri == "best_match" ? r.match_rank.to_i : 0
      [ rang, -r.updated_at.to_f, -r.id ]
    end
  end

  # En requêtes groupées, jamais une par ligne : le corps riche (l'extrait) et
  # les assignés des tâches (ISC-176).
  def precharger(recordings)
    avec_corps = recordings.map(&:recordable).select { _1.class.reflect_on_association(:rich_text_body) }
    ActiveRecord::Associations::Preloader.new(records: avec_corps, associations: :rich_text_body).call if avec_corps.any?
    taches = recordings.select { _1.recordable_type == "Todo" }.map(&:recordable)
    ActiveRecord::Associations::Preloader.new(records: taches, associations: :assignees).call if taches.any?
  end

  def ligne(recording, hub)
    {
      id: recording.id,
      hub_id: hub.id,
      type: recording.recordable_type,
      type_label: helpers.recordable_label(recording.recordable_type),
      title: recording.title.to_s,
      annule: recording.recordable_type == "ScheduleEntry" && recording.recordable.cancelled?,
      contenant: helpers.search_holder_label(recording),
      extrait: extrait(recording),
      projet: { id: recording.bucket.id, name: recording.bucket.name },
      auteur: recording.creator&.display_name,
      date: recording.updated_at.iso8601,
      evenement: evenement(recording),
      tache: tache(recording)
    }
  end

  # L'heure d'un événement, comme la v1 : début, ou journée entière.
  def evenement(recording)
    return nil unless recording.recordable_type == "ScheduleEntry"

    e = recording.recordable
    { debut: e.starts_at&.iso8601, toute_la_journee: e.all_day? }
  end

  # L'état d'une tâche, comme la v1 : faite ou non, et ses assignés.
  def tache(recording)
    return nil unless recording.recordable_type == "Todo"

    t = recording.recordable
    { faite: t.completed?, assignes: t.assignees.map(&:display_name) }
  end

  # L'extrait de la v1 (`search_excerpt`), en segments : l'app web surligne les
  # segments `trouve` sans jamais injecter de HTML. Nil quand il n'y a pas de
  # corps : la v1 retombait alors sur le titre, déjà affiché juste au-dessus.
  def extrait(recording)
    body = recording.recordable.respond_to?(:body) ? recording.recordable.body : nil
    texte = body&.to_plain_text.to_s.squish
    return nil if texte.blank?

    texte = helpers.search_plain_excerpt(texte, q, length: EXTRAIT)
    texte.split(/(#{Regexp.escape(q)})/i).reject(&:empty?)
         .map { |morceau| { texte: morceau, trouve: morceau.casecmp?(q) } }
  end

  def helpers = ApplicationController.helpers
end
