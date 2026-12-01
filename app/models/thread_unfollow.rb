# « Ne plus suivre ce fil » (Michael, 2026-10-28, « comme sur Slack ») : la
# personne n'est plus prévenue des réponses de ce fil — ni notification, ni
# push, ni non-lu dans la vue « Fils ». Une @mention nominative passe quand
# même (elle notifie par sa propre voix). Répondre à nouveau dans le fil le
# fait suivre de nouveau (`FilDeDiscussion#suivre_a_nouveau`).
#
# Ne pas confondre avec `ChannelMute` (#1447), qui fait taire tout un canal.
class ThreadUnfollow < ApplicationRecord
  belongs_to :user
  belongs_to :root, polymorphic: true

  validates :root_type, inclusion: { in: %w[CampfireLine PingMessage] }
  validates :root_id, uniqueness: { scope: %i[user_id root_type] }

  def self.unfollowed?(user, root)
    return false if user.nil? || root.nil?

    exists?(user_id: user.id, root_type: root.class.name, root_id: root.id)
  end

  def self.unfollow!(user, root)
    find_or_create_by!(user: user, root_type: root.class.name, root_id: root.id)
  rescue ActiveRecord::RecordNotUnique
    retry
  end

  def self.follow!(user, root)
    where(user_id: user.id, root_type: root.class.name, root_id: root.id).delete_all
  end
end
