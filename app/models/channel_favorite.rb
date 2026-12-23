# Les FAVORIS de la Messagerie (Michael, 2026-12-23).
#
# Un canal, c'est un salon Chat (`Campfire`) ou une conversation de messages
# directs (`PingConversation`), comme pour la sourdine (`ChannelMute`). En
# favori, pour CETTE personne seulement, il monte dans la section « Favoris »
# en haut de la colonne et n'est plus répété à sa place habituelle. Rien
# d'autre ne change : notifications, pastilles et non-lus restent les mêmes.
#
# Ne pas confondre avec l'étoile d'un projet (`ProjectMembership#starred`),
# qui alimentait la section avant cette table et n'y touche plus.
class ChannelFavorite < ApplicationRecord
  CHANNEL_TYPES = %w[Campfire PingConversation].freeze

  belongs_to :user
  belongs_to :channel, polymorphic: true

  validates :channel_type, inclusion: { in: CHANNEL_TYPES }
  validates :channel_id, uniqueness: { scope: %i[user_id channel_type] }

  def self.favorite?(user, channel)
    return false if user.nil? || channel.nil?

    exists?(user_id: user.id, channel_type: channel.class.base_class.name, channel_id: channel.id)
  end

  # Les ids des canaux d'un type mis en favori par la personne, en `Set`.
  def self.ids_for(user, type)
    return Set.new if user.nil?

    where(user_id: user.id, channel_type: type).pluck(:channel_id).to_set
  end

  def self.add!(user, channel)
    find_or_create_by!(user: user, channel: channel)
  rescue ActiveRecord::RecordNotUnique
    find_by!(user: user, channel: channel)
  end

  def self.remove!(user, channel)
    where(user: user, channel: channel).delete_all
  end
end
