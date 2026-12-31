module Academio
  # v2 : l'accueil « Activités » de la lentille Academy, pour l'API
  # (`GET /api/v1/my/academy/activities`) et l'écran React `/app/academy`.
  #
  # Les MÊMES lectures que l'écran v1 (`Academio::ActivitiesController#index`) :
  #   • les sessions : les projets `kind: academy` actifs, hors gabarits,
  #     ACCESSIBLES à la personne dans ce hub (`Project.accessible_to`), à venir
  #     par date puis passées (faites ou annulées) du plus récent au plus ancien ;
  #   • les inscrits (registered|confirmed) et le repli de capacité sur la somme
  #     des quotas de catégories ;
  #   • le workflow d'un coup d'œil (`WorkflowGlance`) et « Cette semaine » ;
  #   • la frise : dix mois à partir de `start`, les séances datées des sessions
  #     actives du hub que la personne peut voir (`Recording.visible_to`), hors
  #     sessions et séances annulées, les congés et les conflits.
  # Lecture seule : rien n'est recalculé ni écrit.
  #
  # Avec `type:`, les sessions de ce seul type d'activité : la page v1 d'une
  # activité du catalogue (`Academio::ActivitiesController#show`), qui ajoute
  # ses prochaines séances (`next_class_sessions`).
  class ActivitiesHome
    MONTH_TIMELINE = 10
    REGISTRANTS = %w[registered confirmed].freeze

    TimelineView = Data.define(:start, :finish, :month, :rows, :holidays)
    Row = Data.define(:owner, :class_sessions)

    attr_reader :hub, :user, :start, :type

    def initialize(user:, hub:, start: nil, type: nil)
      @user = user
      @hub = hub
      @start = (start || Date.current).beginning_of_month
      @type = type
    end

    def sessions
      @sessions ||= begin
        scope = Project.accessible_to(user, hub).active.where(kind: "academy", is_template: false)
        scope = scope.where(training_type_id: type.id) if type
        Project.preload_academy_session_bounds(
          scope.includes(:training_type, :training_location, tools: :root_recording).to_a
        )
      end
    end

    # Les prochaines séances des sessions de la liste, celles que la personne
    # peut voir, qui ne sont pas finies (v1 `upcoming_sessions`) : hors
    # sessions annulées, par date de début.
    def next_class_sessions(limit = 5)
      ids = sessions.map(&:id)
      return [] if ids.empty?

      Recording.visible_to(user, hub).active
               .not_in_cancelled_activity
               .where(recordable_type: "ScheduleEntry", bucket_id: ids)
               .joins("JOIN schedule_entries se ON se.id = recordings.recordable_id")
               .where("se.starts_at IS NOT NULL")
               .where("COALESCE(se.ends_at, se.starts_at) >= ?", Time.current.beginning_of_day)
               .order(Arel.sql("se.starts_at ASC"))
               .limit(limit)
               .preload(:recordable, bucket: { tools: :root_recording })
               .to_a
    end

    def upcoming = zones.first
    def past = zones.last

    def registrants = @registrants ||= registrants_by_session(sessions.map(&:id))
    def quotas = @quotas ||= quotas_by_session(sessions.map(&:id))
    def workflow = @workflow ||= WorkflowGlance.lines(sessions)
    def this_week = @this_week ||= WorkflowGlance.this_week(sessions)

    # Weekly Academy 2026-12-16 : les échéanciers en retard, toutes sessions
    # visibles confondues : [[participant, résumé]], le plus ancien retard
    # d'abord. Les inscriptions annulées et les sessions annulées n'y sont pas.
    def overdue_due_dates(today = Date.current)
      @overdue_due_dates ||= begin
        ids = sessions.reject(&:academy_cancelled?).map(&:id)
        plans = ids.empty? ? [] : PaymentPlan.joins(participant: :recording)
                                             .merge(Recording.visible_to(user, hub).active)
                                             .where(recordings: { bucket_id: ids })
                                             .where(payment_installments: { id: PaymentInstallment.where("due_on < ?", today).select(:id) })
                                             .joins(:payment_installments).distinct
                                             .preload(payment_installments: %i[payment academy_email_deliveries],
                                                      participant: [ :contact, :payments, { recording: { bucket: [ :training_type, { tools: :root_recording } ] } } ])
                                             .to_a
        plans.reject { |pl| pl.participant.status == "cancelled" }
             .filter_map { |pl| (r = InstallmentFollowUp.summary(pl, today: today)) && [ pl.participant, r ] }
             .sort_by { |_, r| r[:since] }
      end
    end

    # { session_id => [[location, meeting_point], …] } — place of each dated,
    # non-cancelled séance, in chronological order. A multi-day session can
    # change place. Blank strings stay: the serializer falls through to the
    # meeting point, then to the project's training location.
    def class_session_venues
      @class_session_venues ||= begin
        ids = sessions.map(&:id)
        return {} if ids.empty?

        Recording.active.without_cancelled_events
                 .where(recordable_type: "ScheduleEntry", bucket_id: ids)
                 .joins("JOIN schedule_entries se ON se.id = recordings.recordable_id")
                 .where.not(se: { starts_at: nil })
                 .order(Arel.sql("se.starts_at ASC"))
                 .pluck("recordings.bucket_id", "se.location", "se.meeting_point")
                 .group_by(&:first)
                 .transform_values { |rows| rows.map { |row| row.drop(1) } }
      end
    end

    def capacity(session, quota = quotas[session.id])
      seats = session.max_participants.to_i
      return seats if seats.positive?

      quota.to_i.positive? ? quota.to_i : nil
    end

    def timeline
      @timeline ||= begin
        finish = (start >> (MONTH_TIMELINE - 1)).end_of_month
        class_sessions = class_sessions_between(start, finish)
        holidays = hub.training_holidays.where(date: start..finish).to_a
        conflicts = SeasonConflicts.for(class_sessions, hub: hub)
        rows = class_sessions.group_by { |rec| rec.bucket.training_type || rec.bucket }
                        .sort_by { |prop, recs| [ recs.map { |r| r.recordable.starts_at }.min, prop.name ] }
                        .map { |prop, recs| Row.new(prop, recs.map { |r| [ r, conflicts[r.id] ] }) }
        TimelineView.new(start, finish, (0...MONTH_TIMELINE).map { |i| start >> i }, rows, TrainingHoliday.ranges(holidays))
      end
    end

    # Les inscrit·es, les places et le workflow des sessions de la frise, qui ne
    # sont pas toutes dans la liste (une session du hub que je vois sans y avoir
    # accès en écriture) : quatre requêtes pour toute la frise, comme en v1.
    def timeline_sessions = @timeline_sessions ||= timeline.rows.flat_map { |l| l.class_sessions.map { |rec, _| rec.bucket } }.uniq
    def timeline_registrants = @timeline_registrants ||= registrants_by_session(timeline_sessions.map(&:id))
    def timeline_quotas = @timeline_quotas ||= quotas_by_session(timeline_sessions.map(&:id))
    def workflow_timeline = @workflow_timeline ||= WorkflowGlance.lines(timeline_sessions)

    def facilitators
      @facilitators ||= begin
        ids = (timeline_sessions.flat_map(&:facilitator_ids) +
               timeline.rows.flat_map { |l| l.class_sessions.flat_map { |rec, _| rec.recordable.facilitator_ids } }).uniq
        ids.empty? ? {} : hub.contacts.where(id: ids).to_a.to_h { |c| [ c.id, c.display_name ] }
      end
    end

    private

    # Faite ou annulée : passée (la même règle que l'écran v1).
    def past?(session) = session.academy_cancelled? || session.academy_status == "done"

    def zones
      @zones ||= begin
        by_date = ->(s) { [ s.academy_first_day || Date.new(9999), s.name ] }
        come, past = sessions.partition { |s| !past?(s) }
        [ come.sort_by(&by_date), past.sort_by(&by_date).reverse ]
      end
    end

    def registrants_by_session(ids)
      return {} if ids.empty?

      Recording.active.where(recordable_type: "Participant", bucket_id: ids)
               .joins("JOIN participants p ON p.id = recordings.recordable_id")
               .where(p: { status: REGISTRANTS })
               .group("recordings.bucket_id").count
    end

    def quotas_by_session(ids)
      return {} if ids.empty?

      Recording.active.where(recordable_type: "ParticipantCategory", bucket_id: ids)
               .joins("JOIN participant_categories pc ON pc.id = recordings.recordable_id")
               .group("recordings.bucket_id")
               .sum(Arel.sql("COALESCE(pc.quota, 0)"))
    end

    def class_sessions_between(first, last)
      ids = hub.projects.active.where(kind: "academy", is_template: false).pluck(:id)
      return [] if ids.empty?

      Recording.visible_to(user, hub).active
               .not_in_cancelled_activity
               .without_cancelled_events
               .where(recordable_type: "ScheduleEntry", bucket_id: ids)
               .joins("JOIN schedule_entries se ON se.id = recordings.recordable_id")
               .where("se.starts_at IS NOT NULL")
               .where("se.starts_at <= ? AND COALESCE(se.ends_at, se.starts_at) >= ?", last.end_of_day, first.beginning_of_day)
               .order(Arel.sql("se.starts_at ASC"))
               .preload(:recordable, bucket: [ :training_type, :training_location, { tools: :root_recording } ])
               .to_a
    end
  end
end
