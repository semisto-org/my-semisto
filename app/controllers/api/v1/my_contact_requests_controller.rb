module Api
  module V1
    # The requests of the CRM (Michael, 2026-12-24, lot 2), in the Contacts lens.
    #
    #   GET   /my/contact-requests                     the list: view (open, won, closed, all), pole_id, owner_id (or « none »), origin
    #   GET   /my/contact-requests/follow-ups          « À relancer »: mine=1 for the caller's own
    #   GET   /my/contact-requests/dashboard           the figures of a year (lot 4): year, pole_id
    #   GET   /my/contact-requests/{id}                the drawer
    #   POST  /my/contact-requests                     a new one
    #   PATCH /my/contact-requests/{id}                status, owner, origin, pole, amount, title, loss reason
    #   POST  /my/contact-requests/{id}/interest       « Ça m'intéresse », or no longer
    #   POST  /my/contact-requests/{id}/take           « Je m'en charge »
    #   POST  /my/contact-requests/{id}/follow-up      « Noter la relance »: an exchange on the card, the delay starts again
    #   POST  /my/contact-requests/{id}/postpone       « Reporter » by `days`
    #
    # Writing is refused while an account is borrowed.
    class MyContactRequestsController < BaseController
      VIEWS = %w[open won closed all].freeze

      before_action { require_scope!(:contacto) }
      before_action :refuse_impersonation!, except: %i[index show follow_ups dashboard]
      before_action :load_request, only: %i[show update interest take follow_up postpone]

      def index
        all = filtered(current_hub.contact_requests)
        view = VIEWS.include?(params[:view]) ? params[:view] : "open"
        rows = ContactRequestResource.preload(in_view(all, view)).order(created_at: :desc, id: :desc).to_a
        render json: { contact_requests: {
          view: view,
          counts: VIEWS.index_with { |v| in_view(all, v).count },
          follow_ups: current_hub.contact_requests.to_follow_up.count,
          rows: rows.map { |r| ContactRequestResource.row(r, viewer: Current.user) },
          options: options
        } }
      end

      def follow_ups
        all = current_hub.contact_requests.to_follow_up
        mine = all.where(owner: Current.user)
        rows = ContactRequestResource.preload(params[:mine] == "1" ? mine : all).to_a.sort_by { |r| [ -r.days_without_news, r.id ] }
        render json: { contact_follow_ups: { mine: mine.count, all: all.count, rows: rows.map { |r| ContactRequestResource.row(r, viewer: Current.user) }, postpone_days: ContactRequest::POSTPONE_DAYS } }
      end

      def dashboard
        year = params[:year].to_i
        year = Date.current.year unless year.between?(2000, Date.current.year + 1)
        pole = params[:pole_id].presence && ContactRequest.offered_poles(current_hub).find_by(id: params[:pole_id])
        render json: { contact_dashboard: ContactRequestDashboard.new(current_hub, year: year, pole_id: pole&.id).to_h }
      end

      def show
        render json: { contact_request: ContactRequestResource.detail(@request, viewer: Current.user), options: options }
      end

      def create
        contact = current_hub.contacts.find_by(id: params[:contact_id])
        return render_error("contact_missing", :unprocessable_content) unless contact

        request = current_hub.contact_requests.new(contact: contact, creator: Current.user, **attributes)
        request.owner ||= Current.user unless params.key?(:owner_id)
        return invalid(request) unless request.save

        render json: { contact_request: ContactRequestResource.detail(request, viewer: Current.user) }, status: :created
      end

      def update
        @request.assign_attributes(attributes)
        return render_error("loss_reason_missing", :unprocessable_content) if @request.status == "lost" && @request.loss_reason.blank?
        return invalid(@request) unless @request.save

        render json: { contact_request: ContactRequestResource.detail(@request.reload, viewer: Current.user) }
      end

      def interest
        @request.toggle_interest!(Current.user)
        render json: { contact_request: ContactRequestResource.detail(@request.reload, viewer: Current.user) }
      end

      def take
        @request.update!(owner: Current.user)
        render json: { contact_request: ContactRequestResource.detail(@request.reload, viewer: Current.user) }
      end

      def follow_up
        kind = ContactInteraction::KINDS.include?(params[:kind]) ? params[:kind] : "call"
        @request.follow_up!(by: Current.user, body: params[:body].to_s, kind: kind)
        render json: { contact_request: ContactRequestResource.detail(@request.reload, viewer: Current.user) }
      rescue ActiveRecord::RecordInvalid => e
        invalid(e.record)
      end

      def postpone
        days = params[:days].to_i
        return render_error("invalid_days", :unprocessable_content) unless days.between?(1, 90)

        @request.postpone!(days)
        render json: { contact_request: ContactRequestResource.detail(@request.reload, viewer: Current.user) }
      end

      private

      def load_request
        @request = current_hub.contact_requests.find(params[:id])
      end

      def in_view(scope, view)
        case view
        when "open" then scope.open
        when "won" then scope.won
        when "closed" then scope.lost_or_dropped
        else scope
        end
      end

      def filtered(scope)
        scope = scope.where(pole_id: params[:pole_id]) if params[:pole_id].present?
        scope = params[:owner_id] == "none" ? scope.where(owner_id: nil) : scope.where(owner_id: params[:owner_id]) if params[:owner_id].present?
        scope = scope.where(origin: params[:origin]) if params[:origin].present?
        scope
      end

      def options
        {
          statuses: ContactRequest::STATUSES.map { |s| { value: s, label: I18n.t("contact_requests.statuses.#{s}") } },
          origins: ContactRequest::ORIGINS.map { |o| { value: o, label: I18n.t("contact_requests.origins.#{o}") } },
          poles: ContactRequest.offered_poles(current_hub).map { |p| ContactRequestResource.pole(p) },
          people: ContactRelationshipPeople.of(current_hub).map { |u| ContactRelationshipResource.person(u) },
          me: Current.user.id
        }
      end

      # The owner and the pole are read again in what is offered: an id made up leads nowhere.
      def attributes
        a = params.permit(:title, :status, :origin, :loss_reason).to_h.symbolize_keys
        a[:amount_cents] = params[:amount_cents].presence&.to_i if params.key?(:amount_cents)
        if params.key?(:owner_id)
          a[:owner] = params[:owner_id].presence && (ContactRelationshipPeople.of(current_hub).find_by(id: params[:owner_id]) or raise ActiveRecord::RecordNotFound)
        end
        a[:pole] = params[:pole_id].presence && ContactRequest.offered_poles(current_hub).find(params[:pole_id]) if params.key?(:pole_id)
        a
      end

      def invalid(record)
        render_error("invalid", :unprocessable_content, messages: record.errors.full_messages)
      end

      def refuse_impersonation!
        render_error("impersonation_refused", :forbidden) if !performed? && impersonating?
      end
    end
  end
end
