# « Garder de côté » (Michael, 2026-11-04) — les gestes sur la marque
# personnelle d'un message de la Messagerie (`SavedMessage`). La liste vit dans
# `MessagerieController#saved`, dans le cadre de la Messagerie.
#
# Garder un message demande de pouvoir le LIRE, rien de plus : la marque est à
# soi et n'écrit rien dans le canal (même règle que le signet, #1170). Un salon
# qu'on ne voit pas, une conversation dont on n'est pas, répondent 404.
class SavedMessagesController < ApplicationController
  before_action :require_hub
  before_action :set_saved, except: :create

  def create
    SavedMessage.keep!(Current.user, current_hub, message_demande)
    redirect_back fallback_location: messagerie_saved_path
  end

  # Rouvre le message dans son canal — le lien du rappel de « Mes tâches » né
  # d'un message gardé. Un canal devenu inaccessible ramène à la liste.
  def show
    message = @saved.message
    salons = if message.is_a?(CampfireLine)
      openable_recordings.where(recordable_type: "Campfire", recordable_id: message.campfire_id).where.not(status: "trashed").index_by(&:recordable_id)
    else
      {}
    end
    conversations = message.is_a?(PingMessage) ? PingConversation.for_participant(Current.user, current_hub).where(id: message.ping_conversation_id).index_by(&:id) : {}
    chemin = helpers.chemin_du_message_garde(message, salons: salons, conversations: conversations)
    redirect_to chemin || messagerie_saved_path
  end

  def destroy
    @saved.destroy!
    redirect_back fallback_location: messagerie_saved_path
  end

  def complete
    @saved.complete!
    redirect_back fallback_location: messagerie_saved_path
  end

  def reopen
    @saved.reopen!
    redirect_back fallback_location: messagerie_saved_path(status: "completed")
  end

  # « Créer une tâche » : un rappel perso de « Mes tâches », qui ramène au message.
  def to_task
    @saved.to_reminder!
    redirect_back fallback_location: messagerie_saved_path, notice: t("messagerie.gardes.tache_creee")
  end

  private

  def set_saved
    @saved = SavedMessage.for_owner(Current.user, current_hub).find(params[:id])
  end

  def message_demande
    id = params.require(:message_id)
    case params.require(:kind)
    when "campfire"
      ligne = CampfireLine.find(id)
      visible_recording!("Campfire", ligne.campfire.recording&.id)
      ligne
    when "ping"
      message = PingMessage.find(id)
      PingConversation.for_participant(Current.user, current_hub).find(message.ping_conversation_id)
      message
    else
      raise ActionController::BadRequest, "kind"
    end
  end
end
