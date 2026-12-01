# #1447 — « METTRE CE CANAL EN SOURDINE » (Messagerie, façon Slack).
#
# Un canal, c'est un salon Chat (`Campfire`) ou une conversation de ping
# (`PingConversation`). En sourdine, pour CETTE personne seulement :
#   • ses nouveaux messages ne notifient plus et ne poussent plus rien ;
#   • il ne compte plus dans les pastilles (My Bar, en-tête) ;
#   • dans la colonne de la Messagerie, il est grisé, sans pastille, et
#     descend en bas de son groupe ; il ne remonte plus dans « Non lus ».
# Une @mention reste une @mention : elle notifie quand même (`notify_mentioned`
# et le push des pings le savent).
#
# Ne pas confondre avec `Mute` (ISC-44), qui fait taire une PERSONNE partout.
class ChannelMute < ApplicationRecord
  CHANNEL_TYPES = %w[Campfire PingConversation].freeze

  belongs_to :user
  belongs_to :channel, polymorphic: true

  validates :channel_type, inclusion: { in: CHANNEL_TYPES }
  validates :channel_id, uniqueness: { scope: %i[user_id channel_type] }

  def self.muted?(user, channel)
    return false if user.nil? || channel.nil?

    exists?(user_id: user.id, channel_type: channel.class.base_class.name, channel_id: channel.id)
  end

  # Les ids des canaux d'un type que la personne a mis en sourdine — un `Set`,
  # interrogé en boucle par la colonne et les compteurs.
  def self.ids_for(user, type)
    return Set.new if user.nil?

    where(user_id: user.id, channel_type: type).pluck(:channel_id).to_set
  end

  # Les personnes, parmi `users`, qui ont mis `channel` en sourdine.
  def self.user_ids_muting(channel, users)
    ids = Array(users).compact.map(&:id)
    return Set.new if ids.empty?

    where(channel_type: channel.class.base_class.name, channel_id: channel.id, user_id: ids).pluck(:user_id).to_set
  end

  def self.mute!(user, channel)
    find_or_create_by!(user: user, channel: channel)
  rescue ActiveRecord::RecordNotUnique
    find_by!(user: user, channel: channel)
  end

  def self.unmute!(user, channel)
    where(user: user, channel: channel).delete_all
  end
end
