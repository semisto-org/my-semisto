# #802 — la pagination PAR CURSEUR du fil d'événements, partagée par les trois
# écrans qui en montrent un : l'activité du hub, « Mon activité », et l'activité
# d'une personne dans les rapports.
#
# Pourquoi un curseur et pas un numéro de page : le fil s'écrit par le haut. Avec
# `OFFSET`, un événement arrivé entre la page 1 et la page 2 décale tout — on
# relit une ligne déjà vue, ou on en saute une, et rien à l'écran ne le dit. Un
# curseur désigne une POSITION dans le fil, pas un rang : ce qui arrive au-dessus
# ne le déplace pas. C'est ce que demande « sans doublon ni trou ».
#
# La clé est la PAIRE `(created_at, id)`. `created_at` seul ne suffit pas : deux
# événements de la même microseconde (une fournée de tâches créées dans la même
# transaction — ça arrive) se disputeraient la frontière, et l'un des deux
# tomberait dans le trou entre les deux pages.
module EventCursor
  extend ActiveSupport::Concern

  # Restreint `scope` à ce qui vient APRÈS le curseur (donc, en tri décroissant,
  # strictement avant lui). Sans curseur valide, le scope est rendu tel quel : une
  # première page est un fil sans curseur.
  def after_event_cursor(scope, at: params[:cursor_at], id: params[:cursor_id])
    at = parse_cursor_time(at)
    # Un paramètre répété (`cursor_id[]=x`) arrive en tableau : illisible vaut
    # absent, comme un curseur mal formé, plutôt qu'une erreur 500.
    id = id.is_a?(String) || id.is_a?(Integer) ? id.to_s.presence&.to_i : nil
    return scope unless at && id

    # Comparaison de RANGÉE, pas deux conditions `OR` : Postgres la résout d'un
    # balayage sur l'index `(created_at DESC, id DESC)`.
    scope.where("(events.created_at, events.id) < (?, ?)", at, id)
  end

  # Le curseur de la tranche SUIVANTE, ou `nil` s'il n'y a rien de plus à charger.
  #
  # « Autant d'événements que la limite » vaut « il y en a peut-être d'autres » :
  # on préfère une dernière tranche vide (qui ne rend aucun cadre, donc s'arrête)
  # à un fil tronqué en silence. Le prix est une requête de trop dans le cas exact
  # où le total est un multiple de la limite.
  def next_event_cursor(events, limit)
    return nil if events.size < limit

    dernier = events.last
    return nil unless dernier

    { at: dernier.created_at.iso8601(6), id: dernier.id,
      # Le jour de la frontière : la tranche suivante s'en sert pour ne PAS
      # réafficher l'étiquette d'une journée coupée en deux (AC 4).
      day: dernier.created_at.to_date.iso8601 }
  end

  # Les paramètres à repasser au cadre suivant : le curseur ET tous les filtres.
  # Un curseur qui perdrait les filtres ramènerait la suite d'un AUTRE fil — le
  # bug le plus discret de cette mécanique, parce que la page 1 aurait l'air juste.
  def event_cursor_params(cursor, filters = {})
    filters.compact_blank.merge(cursor_at: cursor[:at], cursor_id: cursor[:id], after_day: cursor[:day])
  end

  # La journée déjà annoncée par la tranche précédente, si la première de
  # celle-ci est la même.
  def continuation_of?(days, raw_day = params[:after_day])
    return false if days.blank? || raw_day.blank?

    Date.iso8601(raw_day.to_s) == days.first[:date]
  rescue Date::Error, ArgumentError # une valeur démesurée lève ArgumentError, pas Date::Error
    false
  end

  private

  # ISO 8601 STRICT, et c'est un garde-fou et non du zèle. `Time.zone.parse` est
  # permissif : sur un curseur tronqué ou mal encodé
  # (« 2026-08-24T06%3A32%3A59 »), il lit la DATE et jette le reste, rendant
  # minuit — un curseur silencieusement DÉPLACÉ de plusieurs heures, qui saute
  # tout ce qui s'est passé dans la journée. Un fil tronqué sans un mot est
  # exactement le défaut que cette issue corrige ; l'introduire par la porte du
  # curseur serait ironique. Un curseur illisible est donc IGNORÉ (première
  # tranche), pas interprété de travers.
  def parse_cursor_time(raw)
    return nil unless raw.is_a?(String) && raw.present?

    Time.zone.iso8601(raw.to_s)
  rescue ArgumentError, Date::Error
    nil
  end
end
