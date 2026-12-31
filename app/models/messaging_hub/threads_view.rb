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
class MessagingHub::ThreadsView
  LIMIT = 50

  ThreadView = Data.define(:racine, :lieu, :non_lus) do
    def derniere = racine.last_thread_reply_at || racine.created_at
  end

  def initialize(user:, hub:, campfire_ids:, conversation_ids:)
    @user = user
    @hub = hub
    @campfire_ids = campfire_ids
    @conversation_ids = conversation_ids
  end

  def liste
    @selected_list ||= (threads_of(CampfireLine, :campfire_id, @campfire_ids) + threads_of(PingMessage, :ping_conversation_id, @conversation_ids))
               .sort_by { |f| -f.derniere.to_f }.first(LIMIT)
  end

  def non_lus = liste.sum(&:non_lus)

  private

  def threads_of(template, column, containers)
    return [] if containers.empty? || @user.nil?

    table = template.table_name
    within = template.where(column => containers)
    answered = within.where(creator_id: @user.id).where.not(thread_parent_id: nil).select(:thread_parent_id)
    cites = within.where(id: Mention.where(mentionable_type: template.name, mentioned_user_id: @user.id).select(:mentionable_id))
    roots = within.where(thread_parent_id: nil).where("#{table}.thread_replies_count > 0")
                  .where("#{table}.creator_id = :moi OR #{table}.id IN (#{answered.to_sql}) OR #{table}.id IN (#{cites.select(:id).to_sql}) " \
                         "OR #{table}.id IN (#{cites.where.not(thread_parent_id: nil).select(:thread_parent_id).to_sql})", moi: @user.id)
                  .order(last_thread_reply_at: :desc).limit(LIMIT)
                  .where.not(id: ThreadUnfollow.where(user_id: @user.id, root_type: template.name).select(:root_id))
                  .includes(:creator, thread_replies: :creator).to_a
    return [] if roots.empty?

    readings = ThreadRead.where(user: @user, root_type: template.name, root_id: roots.map(&:id)).pluck(:root_id, :read_at).to_h
    roots.map do |root|
      ThreadView.new(racine: root, lieu: venue_of(root), non_lus: unread_of(root, readings[root.id]))
    end
  end

  def unread_of(root, read_at)
    mine = root.thread_replies.select { |r| r.creator_id == @user.id }.map(&:created_at)
    threshold = [ read_at, mine.max ].compact.max
    root.thread_replies.count { |r| r.creator_id != @user.id && (threshold.nil? || r.created_at > threshold) }
  end

  def venue_of(root) = root.is_a?(CampfireLine) ? root.campfire_id : root.ping_conversation_id
end
