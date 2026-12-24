module Api
  module V1
    # The « Pépinière » page of the member space (Michael, 2026-12-24), for the
    # association's members whose membership is PAID (`Member#membership_in_order?`):
    #   GET  /my/nursery             → the latest plant list and the contact details
    #   POST /my/nursery/requests    → an e-mail to the nursery, reply to the member
    # The list itself is published through `NurseryPlantListsController`.
    #
    # 404 `no_member` without a member record; 403 `not_in_good_standing` when no
    # membership is in order, except while impersonating, which reads but never
    # writes on the person's behalf (403 `impersonation_refused`).
    class MyNurseryController < BaseController
      # Open to the member portal session, see BaseController.
      serves_member_session!

      MESSAGE_MAX = 3000
      PLANTS_MAX = 80
      PLANT_MAX = 300

      before_action -> { require_scope!(:projecto) }
      before_action :load_member
      before_action :require_screen!, only: :create_request
      rate_limit to: 10, within: 1.hour, only: :create_request, store: ::MySemisto::CarpoolingParticipants::Cadence, name: "nursery-request",
                 by: -> { current_member&.id || request.remote_ip },
                 with: -> { render_error("rate_limited", :too_many_requests, message: I18n.t("nursery_requests.errors.rate_limited")) }

      def show
        render json: { nursery: { list: @list && list_json(@list), contact: @list && contact_json(@list), reply_to: @member.email } }
      end

      def create_request
        return refuse("impersonation_refused", :forbidden) if impersonating?
        return refuse("no_list", :unprocessable_content) unless @list

        message = params[:message]
        plants = params[:plants] || []
        return render_error("invalid", :unprocessable_content) unless (message.nil? || message.is_a?(String)) && plants.is_a?(Array) && plants.all?(String)

        message = message.to_s.strip
        plants = plants.map(&:squish).compact_blank.uniq
        return refuse("empty", :unprocessable_content, field: "message") if message.blank? && plants.empty?
        return refuse("message_too_long", :unprocessable_content, field: "message", count: MESSAGE_MAX) if message.length > MESSAGE_MAX
        return refuse("too_many_plants", :unprocessable_content, field: "plants", count: PLANTS_MAX) if plants.size > PLANTS_MAX || plants.any? { |plant| plant.length > PLANT_MAX }

        NurseryRequestMailer.plant_request(@list, @member, message: message, plants: plants).deliver_later
        render json: { notice: I18n.t("nursery_requests.sent") }, status: :created
      end

      private

      def load_member
        return if performed?
        @member = current_member
        return render_error("no_member", :not_found) unless @member
        return render_error("not_in_good_standing", :forbidden) unless impersonating? || @member.membership_in_order?

        @list = ::Nursery::PlantList.for_member(@member, any_membership: impersonating?)
      end

      def list_json(list) = { id: list.id, name: list.name, published_on: list.published_on, sections: list.sections }

      # The directory card is linked only when its page opens: the member still
      # chose to be in the directory (`AnnuaireMembres.scope`).
      def contact_json(list)
        member = list.contact_member_id && AnnuaireMembres.scope.find_by(id: list.contact_member_id)
        { email: list.contact_email, member: member && { id: member.id, name: member.name, city: member.city.presence, avatar_url: avatar_url(member) } }
      end

      def avatar_url(member)
        Rails.application.routes.url_helpers.rails_blob_path(member.avatar_image, only_path: true) if member.avatar_image.attached?
      end

      def refuse(code, status, field: nil, **values)
        render_error(code, status, message: I18n.t("nursery_requests.errors.#{code}", **values), **(field ? { field: field } : {}))
      end
    end
  end
end
