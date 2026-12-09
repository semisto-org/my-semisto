module Academio
  # Semisto Experience (2026-10-12) — LES FILS RELAIS vus par la coordination
  # (Academy › Experience › Messages). Pas de copie par email (décision de
  # Michael) : la coordination lit ici chaque échange entre un formateur et un
  # inscrit, et peut répondre à l'inscrit à la place du formateur quand il
  # n'est pas disponible. Le formateur reçoit une copie cachée de cette réponse
  # et la retrouve dans son fil My Semisto.
  class ExperienceConversationsController < InterfaceController
    self.interface_key = "academio"

    def index
      return redirige_vers_react # les fils sont en React (`/app/academy/experience/messages`)

      latest = current_hub.experience_messages.group(:experience_relay_id).order("MAX(experience_messages.id) DESC")
                          .limit(200).pluck(:experience_relay_id, Arel.sql("MAX(experience_messages.id)"), Arel.sql("COUNT(*)"))
      relays = current_hub.experience_relays.includes(:project, participant: :contact).where(id: latest.map(&:first)).index_by(&:id)
      last = ExperienceMessage.where(id: latest.map(&:second)).index_by(&:id)
      @rows = latest.filter_map do |relay_id, last_id, count|
        { relay: relays[relay_id], last: last[last_id], count: count } if relays[relay_id]
      end
    end

    def show
      @relay = find_relay
      return redirige_vers_react(id: @relay.id) # le fil est en React (`/app/academy/experience/messages/:id`)

      @messages = @relay.experience_messages.chronological.includes(:author).last(200)
      @message = ExperienceMessage.new
    end

    def reply
      @relay = find_relay
      @message = @relay.experience_messages.new(hub: @relay.hub, direction: "to_participant", author: Current.user,
                                                subject: params.dig(:experience_message, :subject),
                                                body: params.dig(:experience_message, :body).to_s.strip)
      if @relay.participant_email.blank?
        redirect_to academio_experience_conversation_path(@relay), alert: t("my_semisto.experience.messages.no_email")
      elsif !@relay.open?
        redirect_to academio_experience_conversation_path(@relay), alert: t("academio.experience.conversations.closed")
      elsif @message.save
        ExperienceMailer.relay(@message).deliver_later
        redirect_to academio_experience_conversation_path(@relay),
                    notice: t("my_semisto.experience.messages.sent", name: @relay.participant_name)
      else
        @messages = @relay.experience_messages.chronological.includes(:author).last(200)
        flash.now[:alert] = @message.errors.full_messages.to_sentence
        render :show, status: :unprocessable_entity
      end
    end

    private

    def find_relay = current_hub.experience_relays.includes(:project, participant: :contact).find(params[:id])
  end
end
