module MySemisto
  # 2026-11-04 — MON HERBIER (refonte « forêt comestible », v2 validée par
  # Michael). Chaque activité vécue laisse un tampon ; les cercles vides sont
  # les rendez-vous à venir, « à cueillir ». Deux sources, déjà là :
  #
  # - les activités Academy où le membre est INSCRIT (une participation réelle,
  #   pas un accès de formateur ni un accès accordé, et pas une inscription
  #   annulée ou en liste d'attente) ; une activité annulée ne laisse rien ;
  # - les missions Food Forest Heroes où son engagement est accepté (une
  #   mission sans date se cueille le jour de l'engagement).
  #
  # Rien n'est stocké : c'est une lecture, comme l'accueil.
  class Herbarium
    Stamp = Data.define(:key, :pole, :title, :on, :plant, :tilt, :href, :to_collect) do
      def year = on.year
    end

    # Les illustrations aquarelle du Design System qui tiennent dans un disque.
    PLANTS = %w[pommier alisma oxalis].freeze
    LIVED_STATUSES = %w[registered confirmed].freeze

    def initialize(member, today: Date.current)
      @member = member
      @today = today
    end

    attr_reader :member

    # Les tampons cueillis, du plus récent au plus ancien.
    def collected
      @collected ||= (academy.reject(&:to_collect) + missions.reject(&:to_collect))
                     .sort_by { [ _1.on, _1.key ] }.reverse
    end

    # Les cercles vides : ce qui vient, du plus proche au plus lointain.
    def to_collect
      @to_collect ||= (academy.select(&:to_collect) + missions.select(&:to_collect)).sort_by { [ _1.on, _1.key ] }
    end

    def by_year = collected.group_by(&:year)

    def activities_lived = academy.count { !_1.to_collect }

    def since_year = collected.last&.year

    def empty? = collected.empty? && to_collect.empty?

    # Le bandeau de l'accueil : les derniers tampons, dans l'ordre où ils ont
    # été cueillis, puis les deux prochains cercles vides.
    def strip(collected_count: 5, to_collect_count: 2)
      collected.first(collected_count).reverse + to_collect.first(to_collect_count)
    end

    private

    def academy
      @academy ||= begin
        projects = Project.where(id: attended_project_ids, kind: "academy", is_template: false)
                          .where.not(status: "trashed").to_a
        Project.preload_academy_session_bounds(projects)
        projects.reject(&:academy_cancelled?).filter_map do |activity|
          day = activity.academy_first_day
          next unless day
          stamp(key: "activity-#{activity.id}", pole: :academy, title: activity.name, on: day,
                seed: activity.training_type_id || activity.id, href: "/academy/#{activity.id}",
                to_collect: day > @today)
        end
      end
    end

    def missions
      @missions ||= member.mission_assignments.includes(:mission).where.not(engagement_accepted_at: nil)
                          .to_a.uniq(&:mission_id).map do |assignment|
        mission = assignment.mission
        day = mission.starts_on || assignment.engagement_accepted_at.to_date
        # Une mission archivée garde son tampon, sans lien : sa page n'est plus
        # ouverte aux membres.
        stamp(key: "mission-#{mission.id}", pole: :heroes, title: mission.title, on: day,
              seed: Mission::CATEGORIES.index(mission.category) || mission.id,
              href: ("/missions/#{mission.id}" if mission.member_visible?),
              to_collect: day > @today)
      end
    end

    def stamp(key:, pole:, title:, on:, seed:, href:, to_collect:)
      # Une même activité (même type) garde toujours la même plante ; la
      # légère inclinaison du tampon, elle, varie d'un tampon à l'autre.
      Stamp.new(key: key, pole: pole, title: title, on: on, plant: PLANTS[seed.to_i % PLANTS.size],
                tilt: (key.sum % 11) - 5, href: href, to_collect: to_collect)
    end

    # Les activités où un contact du membre (lien explicite ou même email, tous
    # hubs) est inscrit pour de bon.
    def attended_project_ids
      contact_ids = Contact.where("contacts.member_id = :id OR LOWER(contacts.email) = :email",
                                  id: member.id, email: member.email.to_s.downcase).select(:id)
      participant_ids = Participant.where(contact_id: contact_ids, status: LIVED_STATUSES).select(:id)
      Recording.active.where(recordable_type: "Participant", recordable_id: participant_ids).distinct.pluck(:bucket_id)
    end
  end
end
