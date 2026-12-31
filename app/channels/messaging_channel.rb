# v2 : le temps réel de la Messagerie (`MessagingHub::Diffusion`), en JSON.
#
# Paramètres : `hub_id` (obligatoire), et la conversation ouverte : `location`
# ("canal" ou "direct") et `id`. L'abonnement rejoue les accès de l'écran,
# comme `Api::V1::MyMessagingController` :
#   • le hub doit être l'un des miens ;
#   • un canal : `Recording.openable_by` dans CE hub, ni à la corbeille ni
#     dans un outil éteint par le hub (`requested_channel`) ;
#   • un message direct : `PingConversation.for_participant` dans CE hub.
# Sinon, refus : un id forgé ou d'un autre hub n'apprend rien, pas même que
# la conversation existe. Le flux personnel (colonne, « … écrit ») est
# toujours celui de la personne connectée, dans ce hub.
class MessagingChannel < ApplicationCable::Channel
  def subscribed
    hub = current_user.hubs.find_by(id: params[:hub_id])
    return reject if hub.nil?

    stream = conversation(hub)
    return reject if stream == :refus

    stream_from MessagingHub::Diffusion.personal(current_user, hub)
    stream_from stream if stream
  end

  private

  def conversation(hub)
    case params[:location].presence
    when nil then nil
    when "canal"
      channel = Recording.openable_by(current_user, hub).where(recordable_type: "Campfire").where.not(status: "trashed").find_by(id: params[:id])
      return :refus if channel.nil? || Tool.disabled_kinds_for(hub).include?(channel.tool_kind)

      MessagingHub::Diffusion.conversation("canal", channel.id)
    when "direct"
      ping = PingConversation.for_participant(current_user, hub).find_by(id: params[:id])
      ping ? MessagingHub::Diffusion.conversation("direct", ping.id) : :refus
    else :refus
    end
  end
end
