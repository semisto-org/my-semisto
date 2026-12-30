module Api
  module V1
    # Academy › Annuaire › Lieux (Michael, 2026-12-30), the React screens under
    # `/app/academy/directory/venues`: the map and the list that help a
    # coordinator decide where an activity takes place, one venue's card, and
    # the point of an address for the form.
    #
    # Reads only: writing goes through `/api/v1/academio/locations`, and « Choisir
    # ce lieu » through `PATCH /projects/:id/training`. Everything is scoped to
    # the current hub; sessions are those the person can open.
    class MyAcademyVenuesController < Academio::BaseController
      def index
        VenueGeocodeJob.catch_up(current_hub)
        venues = current_hub.training_locations.includes(photos: { image_attachment: :blob }).order(:name).to_a
        render json: AcademyVenuesResource.index(venues: venues, sessions: sessions)
      end

      def show
        venue = current_hub.training_locations.find(params[:id])
        held_here = sessions.select { |s| s.training_location_id == venue.id }
        attached = current_hub.projects.active.where(kind: "academy", is_template: false, training_location_id: venue.id).count
        render json: AcademyVenuesResource.show(venue: venue, sessions: sessions, held_here: held_here, attached: attached,
                                                types: current_hub.training_types.order(:name).to_a)
      end

      # What the empty form needs: the hub's activity types.
      def new
        render json: AcademyVenuesResource.form(types: current_hub.training_types.order(:name).to_a)
      end

      # GET …/venues/geocode?address= : where the form puts the point while one
      # types. `point` is null when nobody knows the address. A person asks a few
      # addresses a minute, never a stream: the rule of Nominatim.
      def geocode
        address = params[:address].to_s.squish.first(200)
        return render json: { point: nil } if address.blank?
        return render_error("too_many_requests", :too_many_requests) if too_many_lookups?

        point = Rails.cache.fetch("venue_point/#{Digest::SHA256.hexdigest(address.downcase)}", expires_in: 1.day, skip_nil: true) do
          TrainingLocation.locate(address)
        end
        render json: { point: point&.map(&:to_f) }
      end

      private

      LOOKUPS_PER_MINUTE = 20

      def too_many_lookups?
        Rails.cache.increment("venue_lookups/#{Current.user.id}", 1, expires_in: 1.minute).to_i > LOOKUPS_PER_MINUTE
      end

      def sessions
        @sessions ||= accessible_projects.where(kind: "academy", is_template: false, status: %w[active archived])
                                         .includes(:training_type, tools: :root_recording).to_a
                                         .then { |list| Project.preload_academy_session_bounds(list) }
      end
    end
  end
end
