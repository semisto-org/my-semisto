# Les trois tris d'un tableau de messages, relevés dans le « Sort by… » de Basecamp le 2026-08-01 :
# Newest post, Latest comment, Alphabetically (A-Z). Écrits UNE fois : l'écran v1
# (`MessageBoardsController`) et l'API de l'écran React (`ProjectMessages`) les lisent ici, sinon
# le second tri, le plus utile (il répond à « quel fil est vivant »), finirait par diverger.
module MessageBoardSort
  SORTS = %w[newest latest_comment alpha].freeze

  # Un tri inconnu retombe sur le défaut, comme la v1.
  def self.normalize(sort) = SORTS.include?(sort) ? sort : "newest"

  # `scope` : des recordings de messages (`recordings`). Le tri est celui de `sort_order` (normalisé).
  def self.sort_rows(scope, sort)
    case normalize(sort)
    when "latest_comment"
      # Le fil le plus récemment animé d'abord ; un message sans commentaire est
      # daté de lui-même, sinon il tomberait tout en bas quoi qu'il arrive.
      scope.order(Arel.sql(<<~SQL.squish))
        COALESCE((SELECT MAX(c.created_at) FROM recordings c
                  WHERE c.parent_id = recordings.id
                    AND c.recordable_type = 'Comment' AND c.status = 'active'),
                 recordings.created_at) DESC
      SQL
    when "alpha"
      # Sans `LOWER`, Postgres range « Zèbre » avant « atelier » ; sans
      # `unaccent`, une base en collation C range « Émondage » après « Zèbre »
      # (l'octet de « É » vient après ceux de l'ASCII).
      scope.order(Arel.sql("LOWER(unaccent(recordings.title)) ASC, LOWER(recordings.title) ASC"))
    else
      scope.order(created_at: :desc, id: :desc)
    end
  end
end
