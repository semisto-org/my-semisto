module MySemisto
  # 2026-10-28 (Michael) — L'ESPACE FORMATEUR : les activités Academy qu'un membre
  # a données ou donnera, TOUS HUBS confondus.
  #
  # Un membre est formateur d'une activité (`Project kind: academy`) quand un de
  # ses CONTACTS (lien `contacts.member_id` OU même email) figure parmi :
  #   - les animateurs de l'activité (`Project#facilitator_ids`), OU
  #   - les animateurs d'une de ses séances (`ScheduleEntry#facilitator_ids`) —
  #     un formateur invité pour une seule journée d'un parcours long l'est aussi.
  #
  # Même résolution que `AccessibleActivities` et `ActivityRights`, qui lisent
  # d'ailleurs leurs « formateurs » ici : une seule définition du mot.
  class TrainerActivities
    def self.for(member) = new(member)

    def initialize(member)
      @member = member
    end

    def relation
      return Project.none if @member.nil? || project_ids.empty?

      Project.where(id: project_ids)
    end

    def any? = project_ids.any?

    # Non ordonnées : l'écran les range en « À venir » / « Passées ».
    def all
      relation.includes(:training_type, :training_location).to_a
    end

    def find(id)
      relation.find_by(id: id)
    end

    def include?(project) = project.present? && project_ids.include?(project.id)

    # Les hubs où le membre forme : ceux dont l'Espace formateur montre les
    # ressources partagées.
    def hub_ids
      return [] if project_ids.empty?

      Project.where(id: project_ids).distinct.pluck(:hub_id)
    end

    def project_ids
      @project_ids ||= (activity_facilitator_ids | session_facilitator_ids)
    end

    def contact_ids
      return [] if @member.nil?

      @contact_ids ||= Contact
        .where("contacts.member_id = :id OR LOWER(contacts.email) = :email",
               id: @member.id, email: @member.email.to_s.downcase)
        .pluck(:id)
    end

    private

    def academy_projects
      Project.where(kind: "academy", is_template: false).where.not(status: "trashed")
    end

    # jsonb `@>` : `facilitator_ids` contient l'id d'un Contact du membre.
    def activity_facilitator_ids
      return [] if contact_ids.empty?

      # Durcissement : un contact n'anime que dans SON hub (cf. AccessibleActivities).
      paires = Contact.where(id: contact_ids).pluck(:id, :hub_id)
      clauses = paires.map { "(projects.hub_id = ? AND projects.facilitator_ids @> ?::jsonb)" }.join(" OR ")
      academy_projects.where(clauses, *paires.flat_map { |id, hub_id| [ hub_id, id.to_s ] }).pluck(:id)
    end

    def session_facilitator_ids
      return [] if contact_ids.empty?

      # Durcissement : une séance ne compte que si le contact est du hub de son
      # projet (paires contact, hub), comme pour les animateur·rices d'activité.
      paires = Contact.where(id: contact_ids).pluck(:id, :hub_id)
      paires.group_by(&:last).flat_map do |hub_id, des_contacts|
        ids = des_contacts.map(&:first)
        entry_ids = ScheduleEntry.where(ids.map { "schedule_entries.facilitator_ids @> ?::jsonb" }.join(" OR "), *ids.map(&:to_s)).select(:id)
        bucket_ids = Recording.active.where(recordable_type: "ScheduleEntry", recordable_id: entry_ids).distinct.pluck(:bucket_id)
        bucket_ids.empty? ? [] : academy_projects.where(id: bucket_ids, hub_id: hub_id).pluck(:id)
      end.uniq
    end
  end
end
