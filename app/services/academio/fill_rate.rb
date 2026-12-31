module Academio
  # Le REMPLISSAGE d'Academio (ex-« Reporting », Phase 6b.2) : inscrits, places et
  # présence, activité par activité, groupés par type. Extrait tel quel de
  # `Academio::ReportingController` pour que l'écran v1 et l'API v2
  # (`GET /api/v1/my/academy/reporting/occupancy`) lisent UN SEUL calcul : deux
  # copies diraient deux taux pour la même activité.
  #
  # Entrée : les activités qu'on a le droit de compter (relation de projets, déjà
  # bornée au hub et aux droits par l'appelant). Le service ne fait qu'agréger
  # l'existant (Project kind:academy, Participant, ParticipantCategory,
  # ScheduleEntry, Attendance), contraint à ces buckets : aucune fuite inter-hubs.
  #
  # ── Formules ─────────────────────────────────────────────────────────────────
  #   inscrits (par activité)  = places PRISES (#1077, Academio::SeatCounts).
  #   quota (par activité)     = AcademioHelper#academy_capacity : les places déclarées
  #                              priment, Σ ParticipantCategory.quota en repli.
  #   remplissage              = inscrits / quota  (nil si quota == 0 : « — »).
  #   sessions (par activité)  = nb de ScheduleEntry datés.
  #   présences (par activité) = nb d'Attendance présentes reliant un participant
  #                              INSCRIT à une session datée de CETTE activité.
  #   séances ÉVALUABLES       = séances passées OU déjà pointées.
  #   taux de présence         = présences / (inscrits × séances évaluables).
  #   Totaux : agrégats GLOBAUX pondérés (Σ / Σ), jamais une moyenne de taux.
  class FillRate
    ENROLLED_STATUSES = %w[registered confirmed].freeze

    attr_reader :activities

    # `activities` : la relation des projets academy à compter (actifs, hors
    # gabarits, hors démo, accessibles), cf. l'appelant.
    def initialize(activities)
      @activities = activities
                      .includes(:training_type, :training_location,
                                tools: :root_recording) # ISC-840 — la ligne mène à l'outil « Formation »
                      .order(:name)
                      .to_a
    end

    def rows
      @rows ||= begin
        ids = activities.map(&:id)
        # #1077 — « inscrits » compte les PLACES PRISES : une inscription abandonnée
        # sur la page Stripe n'en a jamais pris. Celles qui attendent leur acompte
        # gardent leur colonne.
        seats      = Academio::SeatCounts.by_activity(ids)
        quota      = quota_by_activity(ids)
        sessions   = sessions_by_activity(ids)
        evaluated  = evaluated_sessions_by_activity(ids)
        present    = present_by_activity(ids)
        class_sessions    = class_session_span_by_activity(ids)

        activities.map do |activity|
          counts = seats[activity.id]
          i = counts.taken
          q = ApplicationController.helpers.academy_capacity(activity, quota[activity.id]).to_i
          s = sessions[activity.id].to_i
          p = present[activity.id].to_i
          # La présence se divise par les seules séances ÉVALUABLES, jamais par celles à venir.
          expected = i * evaluated[activity.id].to_i
          span = class_sessions[activity.id] || {}
          {
            activity: activity,
            # Les dates DÉCLARÉES sur l'activité priment ; à défaut, la première et
            # la dernière séance font la période (Michael, 2026-10-21).
            starts_on: activity.starts_on || span[:starts_on],
            ends_on: activity.starts_on ? activity.ends_on : span[:ends_on],
            location: activity.training_location&.name.presence || span[:location],
            cancelled: activity.academy_cancelled?,
            registrants: i,
            awaiting_deposit: counts.awaiting,
            quota: q,
            fill_rate: (q.positive? ? i.to_f / q : nil),
            sessions: s,
            present: p,
            expected: expected,
            attendance_rate: (expected.positive? ? p.to_f / expected : nil)
          }
        end
      end
    end

    # Totaux hub : agrégats globaux (pondérés) sur les lignes calculées.
    def totals
      @totals ||= aggregate(rows).merge(attendance_rate: attendance_rate(rows))
    end

    # Groupé par TYPE d'activité, puis par DATE (Michael, 2026-10-12) : types par
    # ordre alphabétique, activités sans type en dernier ; activités sans date en
    # fin de groupe.
    def groups
      @groups ||= begin
        by_date = ->(r) { [ r[:starts_on] || Date.new(9999), r[:activity].name ] }
        rows.group_by { |r| r[:activity].training_type }
            .sort_by { |type, _| [ type ? 0 : 1, type&.name.to_s.downcase ] }
            .map { |type, rs| { type: type, rows: rs.sort_by(&by_date), totals: aggregate(rs) } }
      end
    end

    private

    # Agrégats pondérés sur un ensemble de lignes : la tête du hub et chaque groupe de
    # type partagent la même arithmétique (Σ inscrits / Σ places).
    def aggregate(rows)
      registrants = rows.sum { |r| r[:registrants] }
      quota    = rows.sum { |r| r[:quota] }
      {
        activities: rows.size,
        registrants: registrants,
        awaiting_deposit: rows.sum { |r| r[:awaiting_deposit] },
        quota: quota,
        fill_rate: (quota.positive? ? registrants.to_f / quota : nil)
      }
    end

    # présence moyenne = Σ présences / Σ (inscrits × séances évaluables).
    def attendance_rate(rows)
      expected = rows.sum { |r| r[:expected] }
      expected.positive? ? rows.sum { |r| r[:present] }.to_f / expected : nil
    end

    # { activity_id => Σ quota } — les catégories sans quota comptent pour 0.
    def quota_by_activity(ids)
      return {} if ids.empty?
      Recording.active
               .where(recordable_type: "ParticipantCategory", bucket_id: ids)
               .joins("JOIN participant_categories pc ON pc.id = recordings.recordable_id")
               .group("recordings.bucket_id")
               .sum(Arel.sql("COALESCE(pc.quota, 0)"))
    end

    # { activity_id => nb sessions datées } — cohérent avec la matrice de présences.
    def sessions_by_activity(ids)
      return {} if ids.empty?
      Recording.active
               .where(recordable_type: "ScheduleEntry", bucket_id: ids)
               .joins("JOIN schedule_entries se ON se.id = recordings.recordable_id")
               .where.not(se: { starts_at: nil })
               .group("recordings.bucket_id")
               .count
    end

    # { activity_id => { starts_on:, ends_on:, location: } } — la période couverte par
    # les séances datées et non annulées, et le premier lieu saisi sur l'une d'elles.
    # Les dates se lisent dans le fuseau du hub (Time.zone), jamais en UTC.
    def class_session_span_by_activity(ids)
      return {} if ids.empty?
      Recording.active.without_cancelled_events
               .where(recordable_type: "ScheduleEntry", bucket_id: ids)
               .joins("JOIN schedule_entries se ON se.id = recordings.recordable_id")
               .where.not(se: { starts_at: nil })
               .order("se.starts_at")
               .pluck("recordings.bucket_id", "se.starts_at", "se.ends_at", "se.location")
               .group_by(&:first)
               .transform_values do |entries|
                 {
                   starts_on: entries.first[1].in_time_zone.to_date,
                   ends_on: entries.map { |_, s, e, _| (e || s).in_time_zone.to_date }.max,
                   location: entries.map(&:last).find(&:present?)
                 }
               end
    end

    # { activity_id => nb sessions ÉVALUABLES } : passées (le pointage se fait après
    # coup) OU déjà pointées. Aucune séance évaluable ⇒ la présence n'existe pas ⇒ « — ».
    def evaluated_sessions_by_activity(ids)
      return {} if ids.empty?
      Recording.active
               .where(recordable_type: "ScheduleEntry", bucket_id: ids)
               .joins("JOIN schedule_entries se ON se.id = recordings.recordable_id")
               .joins("LEFT JOIN attendances att ON att.schedule_entry_id = se.id")
               .where("COALESCE(se.ends_at, se.starts_at) < ? OR att.id IS NOT NULL", Time.current)
               .group("recordings.bucket_id")
               .distinct
               .count("recordings.id")
    end

    # { activity_id => nb présences } — présences (present=true) reliant un participant
    # INSCRIT à une session datée de LA MÊME activité (pr.bucket_id = sr.bucket_id).
    def present_by_activity(ids)
      return {} if ids.empty?
      Attendance
        .where(present: true)
        .joins("JOIN recordings pr ON pr.recordable_type = 'Participant' AND pr.recordable_id = attendances.participant_id AND pr.status = 'active'")
        .joins("JOIN recordings sr ON sr.recordable_type = 'ScheduleEntry' AND sr.recordable_id = attendances.schedule_entry_id AND sr.status = 'active'")
        .joins("JOIN participants p ON p.id = attendances.participant_id")
        .joins("JOIN schedule_entries se ON se.id = attendances.schedule_entry_id")
        .where("pr.bucket_id = sr.bucket_id")
        .where(pr: { bucket_id: ids })
        .where(p: { status: ENROLLED_STATUSES })
        .where.not(se: { starts_at: nil })
        .group("pr.bucket_id")
        .count
    end
  end
end
