module MySemisto
  # 2026-11-04 — L'ACCUEIL VIVANT de l'Espace Membre (refonte « forêt
  # comestible », v2 validée par Michael). Tout ce que l'accueil raconte de la
  # personne, résolu ici une fois par requête, au niveau modèle :
  #
  # - le MOMENT (matin, journée, soir, nuit) qui peint le ciel de la scène ;
  # - les STRATES de sa forêt comestible (racines, herbacées, arbustes,
  #   canopée), lues dans ce qui existe déjà : adhésion, activités vécues,
  #   missions et annonces, transmission ;
  # - les BILLETS de ses prochains rendez-vous (prochaine séance, lieu, qui y va) ;
  # - les MERCIS de la semaine dans ses hubs ;
  # - les NOUVEAUX VISAGES de l'annuaire.
  #
  # Rien n'est stocké : c'est une lecture. Les visages ne montrent que des
  # personnes qui ont choisi de figurer dans l'annuaire (`visible_in_directory`).
  class Home
    Strate = Data.define(:key, :count, :detail_key, :detail_args)
    Ticket = Data.define(:activity, :starts_at, :ends_at, :place, :faces, :others, :ongoing)
    Thank = Data.define(:from, :to, :note, :at, :href_mission)
    Root = Data.define(:since, :effectif, :city, :charter)

    MOMENTS = %i[matin journee soir nuit].freeze
    TICKETS = 3
    FACES = 3
    THANKS = 2
    NEWCOMERS = 6
    THANKS_WINDOW = 14.days
    NEWCOMERS_WINDOW = 45.days

    # Durée du jour à 50,5° N (Namur), en heures, de janvier à décembre : la
    # frise des mois de la scène. Une donnée vraie plutôt qu'un décor.
    DAYLIGHT_HOURS = [ 8.4, 10.0, 11.9, 13.8, 15.5, 16.4, 16.0, 14.5, 12.6, 10.6, 8.9, 7.9 ].freeze

    def self.moment(time = Time.current)
      case time.hour
      when 5...12 then :matin
      when 12...18 then :journee
      when 18...22 then :soir
      else :nuit
      end
    end

    def initialize(member, activities:, today: Date.current, now: Time.current)
      @member = member
      @activities = activities
      @today = today
      @now = now
    end

    attr_reader :member

    def hub_ids
      @hub_ids ||= member.member_enrollments.pluck(:hub_id)
    end

    # ── Racines : l'adhésion ────────────────────────────────────────────────
    def root
      enrollments = member.member_enrollments.to_a
      since = enrollments.filter_map(&:joined_on).min || enrollments.map { _1.created_at.to_date }.min
      Root.new(
        since: since,
        effectif: enrollments.any? { _1.membership_type == "effectif" },
        city: member.city.presence,
        charter: SemosCharterAcceptance.current_for?(member)
      )
    end

    # ── Les trois strates au-dessus du sol ──────────────────────────────────
    def strates
      @strates ||= [
        Strate.new(key: :canopee, count: canopy_count, detail_key: canopy_count.positive? ? :count : :next, detail_args: { count: canopy_count }),
        Strate.new(key: :arbustes, count: shrubs_count, detail_key: shrubs_count.positive? ? :count : :next, detail_args: { missions: missions_lived, listings: listings_count, count: shrubs_count }),
        Strate.new(key: :herbacees, count: lived_activities_count, detail_key: lived_activities_count.positive? ? :count : :next, detail_args: { count: lived_activities_count })
      ]
    end

    # Les herbacées comptent les tampons Academy de l'herbier : une inscription
    # réelle à une activité déjà commencée (pas un accès de formateur).
    def lived_activities_count = herbarium.activities_lived

    def herbarium
      @herbarium ||= Herbarium.new(member, today: @today)
    end

    def missions_lived
      @missions_lived ||= HeroJourney.new(member, on: @today).missions_lived
    end

    def listings_count
      @listings_count ||= MarketplaceListing.where(member_id: member.id).where.not(status: "withdrawn").count
    end

    def shrubs_count = missions_lived + listings_count

    def canopy_count
      @canopy_count ||= MySemisto::TrainerActivities.for(member).project_ids.size +
                        Carnet.published.joins(:carnet_authors).where(carnet_authors: { member_id: member.id }).distinct.count
    end

    # ── Billets : les prochains rendez-vous ─────────────────────────────────
    def tickets
      @tickets ||= begin
        upcoming = @activities.select do |a|
          !a.academy_cancelled? && a.academy_last_day.present? && a.academy_last_day >= @today
        end
        upcoming = upcoming.sort_by { _1.academy_first_day || @today }.first(TICKETS)
        sessions = next_sessions(upcoming.map(&:id))
        people = participants_by_project(upcoming.map(&:id))
        upcoming.map do |activity|
          session = sessions[activity.id]
          faces, total = people.fetch(activity.id, [ [], 0 ])
          Ticket.new(
            activity: activity,
            starts_at: session&.starts_at,
            ends_at: session&.ends_at,
            place: activity.training_location&.name.presence || session&.location.presence,
            faces: faces.first(FACES),
            others: [ total - 1 - faces.first(FACES).size, 0 ].max,
            ongoing: activity.academy_first_day.present? && activity.academy_first_day <= @today
          )
        end
      end
    end

    # ── Mercis de la semaine (Food Forest Heroes) ───────────────────────────
    def thanks
      return [] if hub_ids.empty?
      @thanks ||= MissionThank.joins(:mission)
                              .where(missions: { hub_id: hub_ids })
                              .where(created_at: THANKS_WINDOW.ago(@now)..)
                              .where.not(note: nil)
                              .includes(:from_member, :to_member, :mission)
                              .order(created_at: :desc)
                              .limit(THANKS)
                              .map { Thank.new(from: _1.from_member, to: _1.to_member, note: _1.note, at: _1.created_at, href_mission: _1.mission) }
    end

    # ── Nouveaux visages de l'annuaire ──────────────────────────────────────
    def newcomers
      return [] if hub_ids.empty?
      @newcomers ||= Member.joins(:member_enrollments)
                           .where(member_enrollments: { hub_id: hub_ids, left_on: nil })
                           .where("COALESCE(member_enrollments.joined_on, member_enrollments.created_at::date) >= ?", @today - NEWCOMERS_WINDOW)
                           .where(visible_in_directory: true).where.not(email: [ nil, "" ])
                           .where.not(id: member.id)
                           .order(Arel.sql("MAX(COALESCE(member_enrollments.joined_on, member_enrollments.created_at::date)) DESC"))
                           .group("members.id")
                           .limit(NEWCOMERS)
                           .with_attached_avatar_image
                           .to_a
    end

    private

    # La prochaine séance non annulée de chaque activité (ou celle en cours).
    def next_sessions(project_ids)
      return {} if project_ids.empty?
      Recording.active
               .where(recordable_type: "ScheduleEntry", bucket_id: project_ids)
               .joins("JOIN schedule_entries se ON se.id = recordings.recordable_id")
               .where("se.starts_at IS NOT NULL AND se.cancelled_at IS NULL")
               .where("COALESCE(se.ends_at, se.starts_at) >= ?", @now)
               .order(Arel.sql("se.starts_at ASC"))
               .pluck(:bucket_id, Arel.sql("se.starts_at"), Arel.sql("se.ends_at"), Arel.sql("se.location"))
               .each_with_object({}) do |(bucket_id, starts_at, ends_at, location), acc|
                 # A raw SQL pluck comes back in UTC: read it in the app's zone, or a
                 # séance just after midnight (Brussels) falls on the day before.
                 acc[bucket_id] ||= Struct.new(:starts_at, :ends_at, :location).new(starts_at&.in_time_zone, ends_at&.in_time_zone, location)
               end
    end

    # { project_id => [ [membres visibles, hors moi], nombre total d'inscrit·e·s ] }
    def participants_by_project(project_ids)
      return {} if project_ids.empty?
      rows = Recording.active
                      .where(recordable_type: "Participant", bucket_id: project_ids)
                      .joins("JOIN participants p ON p.id = recordings.recordable_id")
                      .joins("JOIN contacts c ON c.id = p.contact_id")
                      .where.not(p: { status: "cancelled" })
                      .pluck(:bucket_id, Arel.sql("c.member_id"))
      member_ids = rows.filter_map(&:last).uniq - [ member.id ]
      visible = Member.where(id: member_ids, visible_in_directory: true).with_attached_avatar_image.index_by(&:id)
      rows.group_by(&:first).transform_values do |pairs|
        faces = pairs.filter_map { visible[_1.last] }.uniq
        [ faces, pairs.size ]
      end
    end
  end
end
