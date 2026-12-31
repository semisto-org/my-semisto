module Academio
  # v2 : ce que lisent les deux sous-pages « Présences » d'une session Academy,
  # la matrice (`ParticipantLists::AttendancesController#show`) et le Jour J
  # (`ParticipantLists::DayOfController#show`), pour les écrans React
  # `/app/academy/sessions/:id/attendance` et `/app/academy/sessions/:id/day-of`.
  #
  # Les MÊMES requêtes que la v1, sur le même `scope` (`visible_recordings` de
  # la personne, comme l'écran) : l'API ne montre pas plus que l'écran.
  #
  # - Les séances : ScheduleEntry datées et actives de l'activité, sans les
  #   séances annulées (ISC-1038), en ordre chronologique.
  # - La matrice : TOUTES les inscriptions actives de l'activité, par date de
  #   création, comme la v1 (liste d'attente et annulées comprises).
  # - Le Jour J : les inscrit·es qui ont une place (`ENROLLED_STATUSES`), par
  #   nom ; la séance montrée est `class_session` si elle est de la session, sinon
  #   celle du jour, sinon la prochaine, sinon la dernière.
  class AttendancePage
    attr_reader :list, :activity

    def initialize(list, scope:, class_session: nil, today: Date.current)
      @list = list
      @activity = list.bucket
      @scope = scope
      @requested_class_session = class_session
      @today = today
    end

    # L'en-tête de la session et ses onglets, lus comme sur la page Inscrit·es.
    def page_session = @page_session ||= Academio::PageSession.new(list)

    def class_sessions
      @class_sessions ||= @scope.active.without_cancelled_events
                         .where(recordable_type: "ScheduleEntry", bucket_id: activity.id)
                         .joins("JOIN schedule_entries se ON se.id = recordings.recordable_id")
                         .where("se.starts_at IS NOT NULL")
                         .order(Arel.sql("se.starts_at ASC"))
                         .preload(:recordable).to_a
    end

    # ── La matrice ────────────────────────────────────────────────────────

    def registrations
      @registrations ||= @scope.active
                              .where(recordable_type: "Participant", bucket_id: activity.id)
                              .includes(recordable: :contact)
                              .order(:created_at).to_a
    end

    # { [schedule_entry_id, participant_id] => Attendance }
    def attendances
      @attendances ||= Attendance.where(schedule_entry_id: class_sessions.map(&:recordable_id),
                                      participant_id: registrations.map(&:recordable_id))
                               .index_by { |a| [ a.schedule_entry_id, a.participant_id ] }
    end

    def state(class_session, registration)
      attendance = attendances[[ class_session.recordable_id, registration.recordable_id ]]
      return "unmarked" if attendance.nil?

      attendance.present ? "present" : "absent"
    end

    # ── Le Jour J ─────────────────────────────────────────────────────────

    def class_session
      return @class_session if defined?(@class_session)

      @class_session = choose_class_session
    end

    def people
      @people ||= @scope.active
                           .where(recordable_type: "Participant", bucket_id: activity.id)
                           .joins("JOIN participants p ON p.id = recordings.recordable_id")
                           .where(p: { status: Academio::SeatCounts::ENROLLED_STATUSES })
                           .preload(recordable: :contact).to_a
                           .sort_by { |rec| rec.recordable.contact.display_name.to_s.downcase }
    end

    # { participant_id => Attendance } pour la séance montrée.
    def arrivals
      @arrivals ||= if class_session
        Attendance.where(schedule_entry_id: class_session.recordable_id, participant_id: people.map(&:recordable_id))
                  .index_by(&:participant_id)
      else
        {}
      end
    end

    def arrived?(person) = arrivals[person.recordable_id]&.present == true

    def arrived_count = arrivals.values.count(&:present)

    def trainers = activity.facilitators.to_a

    # Le lieu de la séance comme la v1 : le sien, sinon celui de la formation ;
    # un lien de visio ne s'affiche pas.
    def location(rec_class_session)
      venue = rec_class_session.recordable.try(:location).presence || activity.training_location&.name
      venue.presence unless venue.to_s.start_with?("http")
    end

    private

    def choose_class_session
      if @requested_class_session.present?
        found = class_sessions.find { |rec| rec.id.to_s == @requested_class_session.to_s }
        return found if found
      end
      extent = ->(rec) { rec.recordable.starts_at.to_date..(rec.recordable.ends_at || rec.recordable.starts_at).to_date }
      class_sessions.find { |rec| extent.call(rec).cover?(@today) } ||
        class_sessions.find { |rec| rec.recordable.starts_at.to_date > @today } ||
        class_sessions.last
    end
  end
end
