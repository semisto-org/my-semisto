# Academy › Annuaire › Lieux: the payloads of `Api::V1::MyAcademyVenuesController`.
# Keys are in English. A fact that nobody wrote down is null, never false: the
# screen says « à vérifier » instead of excluding the venue.
class AcademyVenuesResource
  BASE = "/app/academy/directory/venues".freeze
  URLS = Rails.application.routes.url_helpers

  class << self
    def index(venues:, sessions:)
      by_venue = sessions.group_by(&:training_location_id)
      wrap(
        venues: venues.map { |v| card(v, by_venue[v.id] || []) },
        sessions: open_sessions(sessions),
        locating: venues.any? { |v| v.address.present? && !v.coordinates? }
      )
    end

    def show(venue:, sessions:, held_here:, attached:, types:)
      wrap(
        venue: card(venue, held_here).merge(
          country: venue.country,
          website_url: venue.website_url,
          day_notes_html: day_notes(venue),
          pricing: venue.pricing,
          booking_contact: venue.booking_contact,
          old_photo_urls: venue.photo_gallery.grep(%r{\Ahttps?://}i),
          photos: photos(venue),
          compatible_type_ids: types.map(&:id) & venue.compatible_training_type_ids,
          history: history(held_here)
        ),
        types: types_of(types),
        sessions: open_sessions(sessions),
        attached_sessions: attached
      )
    end

    def form(types:) = wrap(types: types_of(types))

    private

    def wrap(**content)
      { academy_venues: { onglets: AcademyActivitiesResource.onglets, sous_onglets: AcademyActivitiesResource.sous_onglets(:contacts), **content } }
    end

    def types_of(types) = types.map { |t| { id: t.id, name: t.name, color: t.color } }

    def card(venue, sessions)
      upcoming, past = sessions.partition { |s| upcoming?(s) }
      following = upcoming.min_by { |s| [ s.academy_first_day || Date.new(9999), s.name ] }
      pictures = venue.photos.select { |p| p.image.attached? }
      {
        id: venue.id,
        name: venue.name,
        kind: venue.location_type.presence,
        address: venue.address,
        town: venue.town,
        point: (venue.coordinates? ? [ venue.latitude.to_f, venue.longitude.to_f ] : nil),
        capacity: venue.capacity,
        has_room: venue.has_room, has_forest_garden: venue.has_forest_garden,
        has_accommodation: venue.has_accommodation, has_kitchen: venue.has_kitchen,
        has_public_transport: venue.has_public_transport,
        room_details: venue.room_details, forest_garden_details: venue.forest_garden_details,
        accommodation_details: venue.accommodation_details, kitchen_details: venue.kitchen_details,
        public_transport_details: venue.public_transport_details,
        pricing: venue.pricing,
        cover_url: (picture(pictures.first, [ 720, 540 ]) if pictures.any?),
        photos_count: pictures.size,
        upcoming_count: upcoming.size,
        past_count: past.size,
        next_session: following && session(following)
      }
    end

    def photos(venue)
      venue.photos.select { |p| p.image.attached? }.map do |p|
        { id: p.id, caption: p.caption, thumb_url: picture(p, [ 480, 360 ]),
          url: URLS.rails_representation_path(p.image.variant(resize_to_limit: [ 1800, 1400 ], format: :jpg), only_path: true) }
      end
    end

    # JPEG for everyone: an iPhone sends HEIC, which most browsers cannot show.
    def picture(photo, size)
      URLS.rails_representation_path(photo.image.variant(resize_to_fill: size, format: :jpg), only_path: true)
    end

    # The sessions a venue can still be chosen for, the next one first.
    def open_sessions(sessions)
      sessions.select { |s| s.status == "active" && upcoming?(s) && !%w[done cancelled].include?(s.academy_status) }
              .sort_by { |s| [ s.academy_first_day || Date.new(9999), s.name ] }
              .map do |s|
                session(s).merge(people: s.max_participants, needs_accommodation: s.requires_accommodation, venue_id: s.training_location_id)
              end
    end

    def session(project)
      { id: project.id, name: project.name, starts_on: project.academy_first_day&.iso8601, ends_on: project.academy_last_day&.iso8601,
        url: AcademyActivitiesResource.lien_session(project) }
    end

    # The activities held here, the latest first, with how many people came.
    def history(sessions)
      counts = registered(sessions)
      sessions.sort_by { |s| s.academy_first_day || Date.new(9999) }.reverse.map do |s|
        session(s).merge(upcoming: upcoming?(s), cancelled: s.academy_cancelled?, people: counts[s.training_root&.id].to_i)
      end
    end

    def registered(sessions)
      Recording.active.where(parent_id: sessions.filter_map { |s| s.training_root&.id }, recordable_type: "Participant")
               .joins("JOIN participants ON participants.id = recordings.recordable_id")
               .where.not(participants: { status: "cancelled" }).group(:parent_id).count
    end

    def upcoming?(project) = !project.academy_sessions_past?

    # Imported notes are HTML, the ones typed before the rich editor plain text.
    def day_notes(venue)
      text = venue.description.to_s
      return "" if text.blank?

      helpers = ActionController::Base.helpers
      text.match?(/<\/?[a-z][^>]*>/i) ? HtmlRiche.assaini(text) : helpers.simple_format(ERB::Util.html_escape(CGI.unescapeHTML(text)))
    end
  end
end
