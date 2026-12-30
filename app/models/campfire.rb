class Campfire < ApplicationRecord
  include Recordable
  # Lines are an off-spine, high-volume table (not Recordings), per the ISA.
  has_many :lines, class_name: "CampfireLine", dependent: :destroy
  # Inbound webhook integrations posting into this chat (issue #49). Off-spine,
  # like the chat itself; isolated to this campfire's hub by construction.
  has_many :chatbots, dependent: :destroy
  # #1262 (ISC-1320) — le marqueur « lu », par personne. `dependent: :destroy` :
  # un salon supprimé n'a plus de lecteurs, et une ligne orpheline ferait
  # ressortir son compte le jour où l'id serait réattribué.
  has_many :reads, class_name: "CampfireRead", dependent: :destroy

  # ── #1262 (ISC-1321) — COMBIEN DE LIGNES M'ATTENDENT, PAR SALON, EN UNE REQUÊTE ─
  #
  # Même famille que `PingConversation.unread_message_counts_for` (#1056) : un
  # seul `GROUP BY`, un aller-retour quel que soit le nombre de salons, et les
  # salons sans rien de neuf n'apparaissent PAS dans le résultat — d'où le
  # `.to_i` côté lecteur, qui rend 0 pour une clé absente.
  #
  # Nos propres lignes ne nous sont jamais nouvelles. Celles des CHATBOTS, si :
  # c'est du contenu posté dans le salon, et une intégration qui annonce un
  # déploiement est exactement ce qu'on ne veut pas rater. Un chatbot n'a pas de
  # `creator_id` (l'auteur est alors `chatbot_id`), et `creator_id <> :moi` rend
  # NULL sur une ligne de chatbot en SQL : sans le `IS NULL` explicite, elles
  # sortaient toutes du compte. Écrit après l'avoir mesuré.
  #
  # LE SEUIL, salon par salon, et c'est la décision de fond de cette issue :
  #   • un salon DÉJÀ OUVERT compte depuis son marqueur ;
  #   • un salon JAMAIS OUVERT compte depuis la DATE D'ENTRÉE DANS LE PROJET,
  #     jamais depuis le début des temps — rejoindre un projet ne doit pas
  #     afficher « 412 nouvelles lignes » d'un historique qu'on n'a pas vécu ;
  #   • sans appartenance explicite (projet `all_access` ouvert à tout le hub),
  #     rien n'est compté tant que le salon n'a pas été ouvert une fois. Le
  #     premier compte commence donc à la première visite, pas avant.
  def self.unread_line_counts_for(user, campfires)
    ids = Array(campfires).map { |c| c.respond_to?(:id) ? c.id : c }
    return {} if user.nil? || ids.empty?

    CampfireLine
      .where(campfire_id: ids)
      .dans_le_flux # #1444 — une réponse restée dans son fil n'est pas un non-lu du salon
      .where("campfire_lines.creator_id IS NULL OR campfire_lines.creator_id <> :moi", moi: user.id)
      .joins(<<~SQL.squish)
        LEFT JOIN campfire_reads
          ON campfire_reads.campfire_id = campfire_lines.campfire_id
         AND campfire_reads.user_id = #{user.id.to_i}
        LEFT JOIN recordings
          ON recordings.recordable_type = 'Campfire'
         AND recordings.recordable_id = campfire_lines.campfire_id
        LEFT JOIN project_memberships
          ON recordings.bucket_type = 'Project'
         AND project_memberships.project_id = recordings.bucket_id
         AND project_memberships.user_id = #{user.id.to_i}
      SQL
      .where(<<~SQL.squish)
        (campfire_reads.read_at IS NOT NULL AND campfire_lines.created_at > campfire_reads.read_at)
        OR (campfire_reads.read_at IS NULL AND project_memberships.created_at IS NOT NULL
            AND campfire_lines.created_at > project_memberships.created_at)
      SQL
      .group("campfire_lines.campfire_id")
      .count
  end

  # ── #1262 (ISC-1322) — QUELS SALONS COMPTENT POUR MOI, DANS CE HUB ──────────
  #
  # Les salons des projets dont je suis MEMBRE (l'appartenance, pas la simple
  # visibilité : depuis #1170 tout membre du hub peut LIRE un projet, et compter
  # les salons de quarante projets qu'on ne suit pas transformerait la pastille
  # en veilleuse permanente), dont l'outil Chat est affiché — éteint au projet
  # (`tools.enabled`) comme éteint au hub (`Tool.disabled_kinds_for`, #1025) —
  # sur des projets actifs et non gabarits, et dont la racine n'est ni archivée
  # ni à la corbeille. Le QG est un projet comme les autres : il compte.
  #
  # Il n'existe AUCUN réglage de sourdine par salon dans ce produit : `Mute`
  # (ISC-44) porte sur une PERSONNE (« Chut… », muter quelqu'un), pas sur un
  # enregistrement. Le critère « un salon muet ne compte pas » n'a donc rien à
  # brancher — il est documenté ici plutôt que deviné.
  #
  # Une requête, et elle rend des ids de `Campfire` (`recordings.recordable_id`).
  #
  # `statut: "archived"` — les salons des projets ARCHIVÉS, que l'« Aller à » de
  # la Messagerie retrouve quand on les cherche (Michael, 2026-10-07). Même
  # règle d'appartenance et d'outil ; seul le statut du projet change.
  def self.ids_for_member(user, hub, statut: "active")
    return [] if user.nil? || hub.nil?
    # Un hub qui a éteint le Chat n'a plus de salon à compter — la pastille ne
    # peut pas mener à un écran que le hub ne propose plus.
    return [] unless Tool.hub_offers?("campfire", hub)

    projects = Project.where(status: statut, hub_id: hub.id, is_template: false)
                     .where(id: ProjectMembership.where(user_id: user.id).select(:project_id))
    Tool.where(kind: "campfire", enabled: true, project_id: projects)
        .joins("INNER JOIN recordings ON recordings.id = tools.root_recording_id " \
               "AND recordings.recordable_type = 'Campfire' AND recordings.status = 'active'")
        .pluck(Arel.sql("recordings.recordable_id"))
  end

  # ── #1262 (ISC-1325) — LE MÊME COMPTE, MAIS RANGÉ PAR OUTIL ─────────────────
  #
  # Les surfaces qui portent le point « nouveau » (tuile du dock, icônes d'outil
  # des cartes de l'accueil, bandeau du QG) raisonnent sur des `Tool`, pas sur
  # des `Campfire`. Elles passent donc par ici plutôt que de traduire chacune de
  # son côté — et surtout : UNE SEULE requête pour toute une page de dix projets,
  # pas une par carte. Les `root_recording` doivent être préchargés par
  # l'appelant (`includes(tools: :root_recording)`), sinon la traduction coûte
  # une requête par outil, ce que l'agrégat cherche justement à éviter.
  #
  # Les clés à zéro sont retirées : le lecteur teste `.to_i.positive?` sur une
  # clé absente aussi bien que sur un zéro, et une carte sans salon ne doit pas
  # porter d'entrée.
  def self.unread_counts_by_tool_for(user, tools)
    channels = Array(tools).select do |t|
      t.kind == "campfire" && t.root_recording&.recordable_type == "Campfire"
    end
    return {} if user.nil? || channels.empty?

    by_channel = unread_line_counts_for(user, channels.map { |t| t.root_recording.recordable_id })
    channels.each_with_object({}) do |t, acc|
      n = by_channel[t.root_recording.recordable_id].to_i
      acc[t.id] = n if n.positive?
    end
  end

  # #1262 (ISC-1323) — la troisième composante du compteur unifié : toutes mes
  # lignes de salon non lues dans CE hub. Même patron que
  # `PingConversation.total_unread_for` — la mesure n'est pas réécrite, c'est
  # celle des tuiles, appliquée à la collection d'ISC-1322.
  def self.total_unread_for(user, hub)
    return 0 if user.nil? || hub.nil?

    # #1447 — un salon en sourdine n'allume plus rien.
    ids = ids_for_member(user, hub) - ChannelMute.ids_for(user, "Campfire").to_a
    unread_line_counts_for(user, ids).values.sum
  end
end
