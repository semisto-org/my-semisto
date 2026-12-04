module Api
  module V1
    # v2 : « Mes activités » de l'Espace Membre et la fiche d'une activité
    # (`MemberActivitiesScreen`, `MemberActivityScreen`), ce que rendent les
    # écrans My Semisto `MySemisto::AcademyController#index` et `#show`.
    # Pour MA fiche membre, tous hubs (aucun X-Hub-Id). Sans
    # fiche membre : 404 `no_member` ; pas membre de l'association : 403
    # `not_a_member`, sauf en prise d'identité, comme la v1. Une activité qui
    # ne m'est pas accessible : 404, jamais 403 (le portail est opaque). Un
    # jeton doit porter `projecto`. Gestes portés : l'avis sur une session, mon
    # trajet de covoiturage et le relais anonyme vers un autre participant.
    class MyActivitiesController < BaseController
      before_action -> { require_scope!(:projecto) }
      before_action :load_activity, only: %i[show feedback carpooling carpooling_contact]
      before_action :refuse_impersonation!, only: %i[feedback carpooling carpooling_contact]
      # Un e-mail part vers une autre personne : un geste de l'écran, jamais d'un
      # jeton, et 10 messages par 10 minutes et par personne.
      before_action :require_screen!, only: :carpooling_contact
      rate_limit to: 10, within: 10.minutes, only: :carpooling_contact, store: MySemisto::CarpoolingParticipants::Cadence, name: "relais",
                 by: -> { Current.user&.id || request.remote_ip },
                 with: -> { render_error("rate_limited", :too_many_requests, message: I18n.t("my_semisto.academy.carpooling.errors.rate_limited")) }

      def index
        screen = MemberActivitiesScreen.new(Current.user, impersonation: impersonation?)
        return render_error("no_member", :not_found) if screen.not_found?
        return render_error("not_a_member", :forbidden) unless screen.allowed?
        render json: { member_activities: screen.as_json }
      end

      def show
        render json: { member_activity: screen_for(@activity).as_json }
      end

      # L'avis d'un·e inscrit·e sur une session commencée (`SessionFeedbacksController#create`) :
      # les règles et leurs statuts sont ceux de `MySemisto::FeedbackSubmission`. Qui n'est
      # pas inscrit·e ne voit pas ce geste : 404, comme la v1. En prise d'identité, refusé.
      def feedback
        return render_not_found unless MySemisto::ActivityRights.for(@member, @activity).registered?
        result = MySemisto::FeedbackSubmission.call(
          activity: @activity, member: @member, session_id: params[:session_id].to_s[/\A\d+\z/],
          rating: params[:rating], would_recommend: params[:would_recommend], comment: params[:comment].is_a?(String) ? params[:comment].first(5000) : nil
        )
        unless result.ok?
          code = { unprocessable_entity: :unprocessable_content }.fetch(result.status, result.status)
          return render_error(feedback_error_code(result.message), code, message: result.message)
        end
        render json: { member_activity: screen_for(@activity).as_json, notice: result.message }, status: :created
      end

      # « Mon trajet » (`CarpoolingController#update`) : ville, code postal, pays et
      # statut, écrits sur MON Participant. Réservé aux inscrit·es (404 sinon).
      def carpooling
        participant = my_participant or return render_not_found
        choice = params[:carpooling].to_s
        unless Participant::CARPOOLINGS.include?(choice)
          return render_error("invalid_option", :unprocessable_content, message: I18n.t("my_semisto.academy.carpooling.errors.invalid_option"))
        end
        country = params[:departure_country].to_s.strip
        unless country.empty? || MySemistoHelper::MY_SEMISTO_CARPOOL_COUNTRIES.include?(country)
          return render_error("invalid_country", :unprocessable_content, message: I18n.t("my_semisto.academy.carpooling.errors.invalid_country"))
        end
        participant.update!(
          carpooling: choice,
          departure_city: params[:departure_city].to_s.strip.first(100),
          departure_postal_code: params[:departure_postal_code].to_s.strip.first(20),
          departure_country: country
        )
        render json: { member_activity: screen_for(@activity).as_json, notice: I18n.t("my_semisto.academy.carpooling.saved") }
      end

      # Le relais ANONYME vers un autre participant (`CarpoolingController#contact`,
      # ISC-274) : l'e-mail part vers la cible, la réponse revient à l'expéditeur ;
      # aucune adresse ne passe par l'API. Seul un participant LISTÉ (propose ou
      # cherche) est une cible ; tout autre (hors activité, sans covoiturage, moi,
      # sans e-mail) : le même 404.
      def carpooling_contact
        sender = my_participant or return render_not_found
        target = MySemisto::CarpoolingParticipants.find_listed_target(@activity, params[:participant_id].to_s[/\A\d+\z/])
        return render_not_found if target.nil? || target.id == sender.id || target.contact&.email.blank?
        message = params[:message].is_a?(String) ? params[:message].strip : ""
        if message.empty?
          return render_error("empty_message", :unprocessable_content, message: I18n.t("my_semisto.academy.carpooling.errors.empty_message"))
        end
        MySemistoMailer.carpooling_message(
          activity: @activity, from_participant: sender, to_participant: target, reply_to: @member.email, message: message.first(5000)
        ).deliver_later
        render json: { notice: I18n.t("my_semisto.academy.carpooling.message_sent") }, status: :accepted
      end

      private

      def my_participant
        return nil unless MySemisto::ActivityRights.for(@member, @activity).registered?
        MySemisto::MemberParticipant.for(@member, @activity)
      end

      def screen_for(activity)
        MemberActivityScreen.new(@member, activity, impersonation: impersonation?, screen: @current_api_token.is_a?(SessionApiToken))
      end

      def load_activity
        member = Current.user.member
        return render_error("no_member", :not_found) unless member
        return render_error("not_a_member", :forbidden) unless impersonation? || member.asbl_member?
        @member = member
        @activity = MySemisto::AccessibleActivities.for(member).find(params[:id].to_s[/\A\d+\z/])
        render_not_found unless @activity
      end

      FEEDBACK_ERRORS = %w[invalid_session future_session invalid_rating recommend_required duplicate].freeze

      # Le code nommé d'un refus (`FeedbackSubmission` ne rend que sa phrase).
      def feedback_error_code(message)
        FEEDBACK_ERRORS.find { I18n.t("my_semisto.academy.feedback.errors.#{_1}") == message } || "invalid"
      end

      def refuse_impersonation!
        return if performed? || !impersonation?
        render_error("impersonation_refused", :forbidden, message: I18n.t("my_semisto.academy.impersonation_refused"))
      end

      def impersonation? = Current.impersonation.present?
    end
  end
end
