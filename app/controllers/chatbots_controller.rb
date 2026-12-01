# Authenticated management of a campfire's inbound chatbots (issue #49):
# list, create (generates a token + exposes the inbound URL to copy), toggle
# active, and regenerate the token. Scoped to the current hub through the
# campfire's recording — no cross-hub chatbot is ever reachable.
class ChatbotsController < ApplicationController
  before_action :require_hub
  before_action :set_campfire
  before_action :set_chatbot, only: %i[update regenerate destroy]

  def index
    @chatbots = @campfire.chatbots.order(:created_at)
    @chatbot = Chatbot.new
  end

  def create
    @chatbot = @campfire.chatbots.build(create_params)
    if @chatbot.save
      redirect_to campfire_chatbots_path(@recording), notice: t("flash.chatbots.created")
    else
      @chatbots = @campfire.chatbots.order(:created_at)
      render :index, status: :unprocessable_entity
    end
  end

  def update
    @chatbot.update!(update_params)
    redirect_to campfire_chatbots_path(@recording), notice: t("flash.chatbots.updated")
  end

  def regenerate
    @chatbot.regenerate_token
    redirect_to campfire_chatbots_path(@recording), notice: t("flash.chatbots.token_regenerated")
  end

  def destroy
    @chatbot.destroy!
    redirect_to campfire_chatbots_path(@recording), notice: t("flash.chatbots.deleted")
  end

  private

  # Resolve the campfire recording inside the current hub (isolation boundary).
  def set_campfire
    @recording = visible_recording!("Campfire", params[:campfire_id])
    @campfire = @recording.recordable
  end

  def set_chatbot
    @chatbot = @campfire.chatbots.find(params[:id])
  end

  def create_params
    params.require(:chatbot).permit(:name, :service)
  end

  # Rename and/or toggle active — only the keys actually submitted are touched
  # (a rename form must never silently deactivate the chatbot, and vice versa).
  def update_params
    permitted = params.require(:chatbot).permit(:name, :active)
    permitted[:active] = ActiveModel::Type::Boolean.new.cast(permitted[:active]) if permitted.key?(:active)
    permitted
  end
end
