module MySemisto
  # ISC-272/273/274 — covoiturage d'une activité, réservé aux INSCRITS.
  #   update  → « Mon trajet » : ville/CP/pays + statut (none/seeking/offering).
  #             Option invalide → 422. Écrit sur le Participant du membre.
  #   contact → relais email ANONYME vers un autre participant (ISC-274) : `to` = la
  #             cible, `reply_to` = l'expéditeur ; les adresses ne transitent jamais
  #             par le HTML. Message vide → 422. Cible hors activité → 404.
  class CarpoolingController < BaseController
    before_action :require_asbl_member!
    include MySemisto::RecordLoader

    def update
      activity = accessible_activity
      return head(:not_found) unless MySemisto::ActivityRights.for(current_member, activity).registered?

      participant = MySemisto::MemberParticipant.for(current_member, activity)
      return head(:not_found) if participant.nil?

      choice = params[:carpooling].to_s
      unless Participant::CARPOOLINGS.include?(choice)
        return record_error(activity, t("my_semisto.academy.carpooling.errors.invalid_option"), :unprocessable_entity)
      end

      participant.update!(
        carpooling: choice,
        departure_city: params[:departure_city].to_s.strip,
        departure_postal_code: params[:departure_postal_code].to_s.strip,
        departure_country: params[:departure_country].to_s.strip
      )
      redirect_to record_anchor(activity), notice: t("my_semisto.academy.carpooling.saved")
    end

    def contact
      activity = accessible_activity
      return head(:not_found) unless MySemisto::ActivityRights.for(current_member, activity).registered?

      sender = MySemisto::MemberParticipant.for(current_member, activity)
      target = MySemisto::CarpoolingParticipants.find_target(activity, params[:participant_id])
      return head(:not_found) if sender.nil? || target.nil? || target.id == sender.id
      return head(:not_found) if target.contact&.email.blank?

      message = params[:message].to_s.strip
      if message.blank?
        return record_error(activity, t("my_semisto.academy.carpooling.errors.empty_message"), :unprocessable_entity)
      end

      MySemistoMailer.carpooling_message(
        activity: activity, from_participant: sender, to_participant: target,
        reply_to: current_member.email, message: message
      ).deliver_later

      redirect_to record_anchor(activity), notice: t("my_semisto.academy.carpooling.message_sent")
    end

    private

    def record_error(activity, message, status)
      load_record(activity)
      flash.now[:alert] = message
      render_record(status: status)
    end

    def record_anchor(activity) = "#{record_path(activity)}#covoiturage"
  end
end
