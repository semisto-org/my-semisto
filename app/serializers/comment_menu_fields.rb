# What the ••• menu of a comment reads, after the v1 `shared/_comment_menu`:
# its reactions, whether the viewer may correct or trash it (the comment's own
# predicates, the same the API applies), whether it is in the viewer's
# bookmarks, and who was notified of it. Computed once for a whole thread, so a
# long discussion costs a handful of queries and not a few per comment.
#
# Used by every v2 screen that shows a comment thread (a meeting, a to-do): the
# fields are written once here and merged into each screen's own comment hash.
class CommentMenuFields
  def initialize(comments, viewer:, writable:)
    @comments = comments.to_a
    @viewer = viewer
    @writable = writable ? true : false
    ids = @comments.map(&:id)
    @bookmarked = viewer ? Bookmark.where(user: viewer, bookmarkable_type: "Recording", bookmarkable_id: ids).pluck(:bookmarkable_id).to_set : Set.new
    @boosts = Boost.where(boostable_type: "Recording", boostable_id: ids).includes(:booster).order(:created_at).group_by(&:boostable_id)
    @mentioned = Mention.where(mentionable_type: "Recording", mentionable_id: ids).includes(:mentioned_user).group_by(&:mentionable_id)
    @subscribers = {}
  end

  def for(comment)
    corps = comment.recordable
    {
      boosts: (@boosts[comment.id] || []).map { |b| { id: b.id, content: b.content, author: b.booster&.display_name, mine: b.booster_id == @viewer&.id } },
      can_boost: @writable,
      can_edit: @writable && corps.respond_to?(:editable_by?) && corps.editable_by?(@viewer) ? true : false,
      can_trash: @writable && corps.respond_to?(:trashable_by?) && corps.trashable_by?(@viewer) ? true : false,
      bookmarked: @bookmarked.include?(comment.id),
      notified: notified(comment)
    }
  end

  private

  # `Recording#comment_notified_users`, read from the preloaded mentions and
  # the parent's subscribers (shared by the whole thread): who was cited, and
  # who followed the thread, but never the author.
  def notified(comment)
    cites = (@mentioned[comment.id] || []).map(&:mentioned_user)
    abonnes = comment.parent_id ? (@subscribers[comment.parent_id] ||= Subscription.where(subscribable_type: "Recording", subscribable_id: comment.parent_id).includes(:user).map(&:user)) : []
    ((cites + abonnes).compact.uniq - [ comment.creator ]).map(&:display_name)
  end
end
