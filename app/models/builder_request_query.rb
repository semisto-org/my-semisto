# ISC-1148/1149 (#1183) — LA LENTILLE, EN UN SEUL OBJET.
#
# Les tris et les filtres du Builder vivent ICI et pas dans le contrôleur, pour
# une raison très concrète : l'ÉCRAN et l'API (`GET /api/v1/builder/requests`)
# doivent répondre exactement la même chose aux mêmes paramètres. Recopiés, les
# deux auraient divergé à la première correction — et le jour où l'API ne cache
# plus les refusées, personne ne s'en apercevrait.
#
# Tout est en SQL, jamais en post-filtrage Ruby : la pagination, le compteur
# (« 12 demandes ») et la liste doivent dire la même chose, ce qu'un `select` en
# mémoire ne garantit pas dès que la limite mord.
#
# L'ISOLATION N'EST PAS RÉÉCRITE ICI. Le `scope` reçu vient déjà de
# `Recording.visible_to` (l'exception builder comprise, ISC-1133) : cet objet ne
# fait que RÉTRÉCIR ce qu'on lui donne. C'est ce qui garantit qu'aucun filtre
# neuf ne peut ouvrir une porte.
class BuilderRequestQuery
  SORTS = %w[top recent trending].freeze
  DEFAULT_SORT = "top".freeze

  # « Tendance » = les voix des sept derniers jours. Sept et pas trente : une
  # semaine est la maille à laquelle on regarde le tableau, et une fenêtre plus
  # large redirait ce que « Top » dit déjà.
  TRENDING_WINDOW = 7.days

  # Une demande FUSIONNÉE ou REFUSÉE ne s'affiche pas par défaut : la première a
  # été absorbée (c'est l'autre qui porte la discussion), la seconde est close.
  # Elles reviennent dès que `status` les NOMME — on ne cache rien, on range.
  HIDDEN_STATUSES = %w[merged declined].freeze

  PLAFOND = 200

  # Les cases à cocher et les sélecteurs, dans l'ordre où ils se lisent. Nommés
  # ici parce que la barre de filtres, les pastilles actives et l'API itèrent
  # tous la même liste — trois recopies auraient fait trois vérités.
  SELECTS = %w[kind status tag screen].freeze
  # ISC-1180 (#1186) — `without_issue` rejoint la liste : « planifiées dont
  # personne n'a encore rédigé l'issue » est la question que se pose un
  # bâtisseur (ou un agent) devant la file de fabrication. Comme
  # « unanswered », c'est un outil de TRIAGE : ignoré sans le grant.
  FLAGS = %w[mine following unanswered without_issue].freeze

  attr_reader :sort, :filters

  # `builder:` — le porteur du grant voit le filtre « Sans réponse » ; pour tout
  # autre, le paramètre est IGNORÉ (pas refusé : c'est un paramètre d'URL que
  # n'importe qui peut écrire, et une erreur ici n'aiderait personne).
  def initialize(scope:, params:, user: nil, builder: false)
    @scope = scope
    @user = user
    @builder = builder
    @sort = SORTS.include?(params[:sort].to_s) ? params[:sort].to_s : DEFAULT_SORT
    @filters = lire_les_filtres(params)
  end

  # La relation, triée et bornée. `includes` ici et pas chez l'appelant : la
  # ligne de liste rend l'auteur, le recordable et ses tags — sans ça, deux cents
  # lignes font six cents requêtes.
  def recordings
    trier(filtrer(base)).includes(:creator, recordable: :tags).limit(PLAFOND)
  end

  # Le NOMBRE DE RÉSULTATS de l'en-tête (« 12 demandes »), compté en SQL sur la
  # même relation que la liste, sans son tri ni sa limite : `COUNT` avec un
  # `ORDER BY` par sous-requête coûte pour rien, et la limite mentirait au-delà
  # de 200.
  def count = filtrer(base).count(:all)

  def filtered? = filters.any?

  # Les pastilles actives : une paire [clé, valeur] par filtre posé. La vue les
  # habille, l'API les ignore — le sens du filtre vit ici, sa présentation là-bas.
  def active_filters = filters.to_a

  # L'URL qui RETIRE un filtre (la croix d'une pastille) : tous les autres, plus
  # le tri, moins celui-là. Écrit ici pour que la croix ne puisse pas oublier le
  # tri en chemin.
  def params_without(key)
    reste = filters.except(key.to_s)
    reste.merge("sort" => sort).reject { |_, v| v.blank? }
  end

  def to_params = filters.merge("sort" => sort).reject { |_, v| v.blank? }

  private

  attr_reader :user

  def builder? = @builder

  def lire_les_filtres(params)
    filtres = {}
    filtres["kind"] = params[:kind].to_s if BuilderRequest::KINDS.include?(params[:kind].to_s)
    filtres["status"] = params[:status].to_s if BuilderRequest::STATUSES.include?(params[:status].to_s)
    filtres["tag"] = params[:tag].to_s.strip if params[:tag].to_s.strip.present?
    filtres["screen"] = params[:screen].to_s.strip if params[:screen].to_s.strip.present?
    FLAGS.each do |drapeau|
      next unless params[drapeau].to_s.in?(%w[1 true on])
      # « Sans réponse » est un outil de TRIAGE : il n'a de sens que pour qui
      # répond. Pour les autres il est ignoré — l'URL reste valide, la liste
      # reste juste.
      next if drapeau.in?(%w[unanswered without_issue]) && !builder?
      next if drapeau.in?(%w[mine following]) && user.nil?

      filtres[drapeau] = "1"
    end
    filtres
  end

  # La base : les demandes du projet, jointes à leur recordable pour que tri et
  # filtres lisent les colonnes de `builder_requests` sans seconde requête.
  def base
    @scope.joins("INNER JOIN builder_requests ON builder_requests.id = recordings.recordable_id")
  end

  def filtrer(relation)
    relation = relation.where("builder_requests.kind = ?", filters["kind"]) if filters["kind"]
    relation = appliquer_le_statut(relation)
    relation = appliquer_le_tag(relation) if filters["tag"]
    relation = relation.where("builder_requests.screen = ?", filters["screen"]) if filters["screen"]
    relation = relation.where(creator_id: user.id) if filters["mine"]
    relation = relation.where(abonnement_existe) if filters["following"]
    relation = relation.where(sans_reponse_de_batisseur) if filters["unanswered"]
    relation = relation.where(builder_requests: { github_issue_number: nil }) if filters["without_issue"]
    relation
  end

  def appliquer_le_statut(relation)
    return relation.where("builder_requests.status = ?", filters["status"]) if filters["status"]

    relation.where("builder_requests.status NOT IN (?)", HIDDEN_STATUSES)
  end

  # Le tag se cherche PAR SON NOM, insensible à la casse : l'URL d'une pastille
  # porte le mot tel qu'il s'écrit, pas un identifiant — un lien partagé doit
  # rester lisible et survivre à un renommage de casse.
  def appliquer_le_tag(relation)
    relation.joins(<<~SQL.squish)
      INNER JOIN builder_request_tags
        ON builder_request_tags.builder_request_id = builder_requests.id
      INNER JOIN tags ON tags.id = builder_request_tags.tag_id
    SQL
      .where("lower(tags.name) = ?", filters["tag"].downcase)
  end

  def abonnement_existe
    Recording.sanitize_sql_array([ <<~SQL.squish, user.id ])
      EXISTS (SELECT 1 FROM subscriptions
               WHERE subscriptions.subscribable_type = 'Recording'
                 AND subscriptions.subscribable_id = recordings.id
                 AND subscriptions.user_id = ?)
    SQL
  end

  # « Sans réponse » = AUCUNE ligne de commentaire par un porteur du grant
  # `builder` ni par Nova. Un commentaire d'un autre membre ne compte pas : la
  # question « quelqu'un de l'équipe a-t-il répondu ? » est celle qu'on se pose
  # en triage, et deux membres qui se répondent entre eux n'y répondent pas.
  #
  # Les commentaires à la CORBEILLE ne comptent pas non plus (`status = 'active'`) :
  # une réponse effacée n'est plus une réponse.
  def sans_reponse_de_batisseur
    Recording.sanitize_sql_array([ <<~SQL.squish, User.nova&.id || 0 ])
      NOT EXISTS (SELECT 1 FROM recordings reponses
                   WHERE reponses.parent_id = recordings.id
                     AND reponses.recordable_type = 'Comment'
                     AND reponses.status = 'active'
                     AND (reponses.creator_id = ?
                          OR reponses.creator_id IN (SELECT user_id FROM interface_grants
                                                      WHERE interface = 'builder' AND hub_id IS NULL)))
    SQL
  end

  def trier(relation)
    case sort
    when "recent"   then relation.order("recordings.created_at DESC")
    when "trending" then relation.order(Arel.sql(ordre_tendance))
    else relation.order("builder_requests.votes_count DESC, recordings.created_at DESC")
    end
  end

  # La sous-requête compte les voix de la fenêtre. En `ORDER BY` et non en
  # colonne sélectionnée : la relation reste une relation de `Recording`, donc
  # tout ce qui la consomme (la vue, le serializer, `count`) continue de marcher.
  def ordre_tendance
    Recording.sanitize_sql_array([ <<~SQL.squish, TRENDING_WINDOW.ago ])
      (SELECT COUNT(*) FROM builder_votes
        WHERE builder_votes.builder_request_id = builder_requests.id
          AND builder_votes.created_at >= ?) DESC,
      builder_requests.votes_count DESC,
      recordings.created_at DESC
    SQL
  end
end
