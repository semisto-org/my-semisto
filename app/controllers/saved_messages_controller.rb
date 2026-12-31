# « Garder de côté » (Michael, 2026-11-04) : la marque personnelle d'un message
# de la Messagerie (`SavedMessage`). Les gestes (garder, retirer, traiter,
# rouvrir, en faire une tâche) passent par l'API (`/api/v1/my/saved_messages`) ;
# la liste est la vue « Gardés de côté » de la Messagerie React.
#
# Reste une seule porte : le lien « Voir le message » du rappel de « Mes tâches »
# né d'un message gardé, qui retrouve le message dans son canal.
class SavedMessagesController < ApplicationController
  before_action :require_hub

  # Rouvre le message dans son canal : le canal autour de la ligne (elle peut
  # être ancienne), ou le fil quand la réponse y est restée. Un canal devenu
  # inaccessible (404 sinon, comme pour le lire) ramène à la vue des gardés.
  def show
    saved = SavedMessage.for_owner(Current.user, current_hub).find(params[:id])
    redirect_to message_app_path(saved.message) || MessagingHub::Links.gardes
  end

  private

  def message_app_path(message)
    return nil if message.nil?

    if message.is_a?(CampfireLine)
      channel = openable_recordings.where(recordable_type: "Campfire", recordable_id: message.campfire_id).where.not(status: "trashed").first
      return nil unless channel

      message.dans_le_flux? ? MessagingHub::Links.salon(channel, message: message.id) : MessagingHub::Links.fil("channel", channel, message.thread_parent_id)
    else
      conversation = PingConversation.for_participant(Current.user, current_hub).find_by(id: message.ping_conversation_id)
      return nil unless conversation

      message.dans_le_flux? ? MessagingHub::Links.direct(conversation, message: message.id) : MessagingHub::Links.fil("direct", conversation, message.thread_parent_id)
    end
  end
end
