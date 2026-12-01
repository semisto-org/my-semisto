# La vue « Fils » de la Messagerie (#1444) : les fils de discussion que je suis
# — ceux que j'ai démarrés, ceux où j'ai répondu, ceux où l'on m'a cité —, le
# plus récemment actif d'abord, avec leurs non-lus. Un fil que j'ai cessé de
# suivre (`ThreadUnfollow`) n'y figure plus, comme chez Slack.
#
# Un non-lu de fil est une réponse d'autrui postérieure à la dernière fois que
# j'ai ouvert ce fil (`ThreadRead`) ET à ma propre dernière réponse : qui vient
# de répondre a lu ce qui précède.
#
# Seuls comptent les salons que la Messagerie me montre (`Campfire.ids_for_member`)
# et mes conversations de ce hub : l'isolation est celle de la colonne.
class Messagerie::Fils
  LIMITE = 50

  Fil = Data.define(:racine, :lieu, :non_lus) do
    def derniere = racine.last_thread_reply_at || racine.created_at
  end

  def initialize(user:, hub:, campfire_ids:, conversation_ids:)
    @user = user
    @hub = hub
    @campfire_ids = campfire_ids
    @conversation_ids = conversation_ids
  end

  def liste
    @liste ||= (fils_de(CampfireLine, :campfire_id, @campfire_ids) + fils_de(PingMessage, :ping_conversation_id, @conversation_ids))
               .sort_by { |f| -f.derniere.to_f }.first(LIMITE)
  end

  def non_lus = liste.sum(&:non_lus)

  private

  def fils_de(modele, colonne, conteneurs)
    return [] if conteneurs.empty? || @user.nil?

    table = modele.table_name
    dans = modele.where(colonne => conteneurs)
    repondu = dans.where(creator_id: @user.id).where.not(thread_parent_id: nil).select(:thread_parent_id)
    cites = dans.where(id: Mention.where(mentionable_type: modele.name, mentioned_user_id: @user.id).select(:mentionable_id))
    racines = dans.where(thread_parent_id: nil).where("#{table}.thread_replies_count > 0")
                  .where("#{table}.creator_id = :moi OR #{table}.id IN (#{repondu.to_sql}) OR #{table}.id IN (#{cites.select(:id).to_sql}) " \
                         "OR #{table}.id IN (#{cites.where.not(thread_parent_id: nil).select(:thread_parent_id).to_sql})", moi: @user.id)
                  .order(last_thread_reply_at: :desc).limit(LIMITE)
                  .where.not(id: ThreadUnfollow.where(user_id: @user.id, root_type: modele.name).select(:root_id))
                  .includes(:creator, thread_replies: :creator).to_a
    return [] if racines.empty?

    lectures = ThreadRead.where(user: @user, root_type: modele.name, root_id: racines.map(&:id)).pluck(:root_id, :read_at).to_h
    racines.map do |racine|
      Fil.new(racine: racine, lieu: lieu_de(racine), non_lus: non_lus_de(racine, lectures[racine.id]))
    end
  end

  def non_lus_de(racine, lu_le)
    miennes = racine.thread_replies.select { |r| r.creator_id == @user.id }.map(&:created_at)
    seuil = [ lu_le, miennes.max ].compact.max
    racine.thread_replies.count { |r| r.creator_id != @user.id && (seuil.nil? || r.created_at > seuil) }
  end

  def lieu_de(racine) = racine.is_a?(CampfireLine) ? racine.campfire_id : racine.ping_conversation_id
end
