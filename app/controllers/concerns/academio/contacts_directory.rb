module Academio
  # 2026-10-06 — ce que partagent l'annuaire de l'Academy et la liste des
  # participants : les participants des activités du hub, la pagination, et les
  # trois indicateurs d'une ligne (membre de l'ASBL, dernière visite sur My
  # Semisto, nombre de commentaires), calculés en lot — jamais une requête par
  # ligne.
  module ContactsDirectory
    extend ActiveSupport::Concern

    PER_PAGE = 60

    private

    # Les inscriptions des activités Academy du hub (projets kind academy, hors
    # gabarits), mêmes projets que la liste des activités. Une inscription à la
    # corbeille ne compte pas.
    def academy_participants
      Participant.joins(:recording)
                 .merge(Recording.active)
                 .where(recordings: { bucket_id: academy_projects.select(:id) })
    end

    def academy_projects
      accessible_projects.active.where(kind: "academy", is_template: false)
    end

    # Refonte, étape 6 — l'historique d'une personne compte aussi les sessions
    # archivées : on vient justement y chercher le passé.
    def people_history
      @people_history ||= Academio::PeopleHistory.new(
        accessible_projects.where(kind: "academy", is_template: false, status: %w[active archived])
      )
    end

    # Le périmètre de la fiche vue depuis l'Academy, celui de la v1.
    def academy_contacts
      current_hub.contacts.where(id: current_hub.contacts.etiquetes(Contact::ACADEMY_TAG).select(:id))
                 .or(current_hub.contacts.where(id: academy_participants.select(:contact_id)))
                 .or(current_hub.contacts.where(id: people_history.facilitations.keys))
    end

    def paginate_contacts(scope)
      @total_count = scope.count
      @pages = [ (@total_count.to_f / PER_PAGE).ceil, 1 ].max
      @page  = params[:page].to_i.clamp(1, @pages)
      @contacts = scope.limit(PER_PAGE).offset((@page - 1) * PER_PAGE).to_a
      load_row_indicators(@contacts)
    end

    # Le membre EFFECTIF d'un contact est celui qui lui est relié, ou à défaut
    # celui qui porte son e-mail (même règle que Contacto, `contact_effective_member`).
    def load_row_indicators(contacts)
      emails = contacts.select { |c| c.member_id.nil? && c.email.present? }.map { |c| c.email.downcase }.uniq
      @members_by_email = Member.index_by_any_email(emails) # 2026-10-21 — et les adresses secondaires
      members = contacts.filter_map { |c| c.member || (c.email.present? && @members_by_email[c.email.downcase]) || nil }
      @asbl_member_ids = MemberEnrollment.where(member_id: members.map(&:id)).distinct.pluck(:member_id).to_set

      recording_ids = Recording.where(recordable_type: "Contact", recordable_id: contacts.map(&:id))
                               .pluck(:id, :recordable_id).to_h
      counts = Recording.active.where(recordable_type: "Comment", parent_id: recording_ids.keys)
                        .group(:parent_id).count
      @comments_by_contact = counts.to_h { |recording_id, n| [ recording_ids[recording_id], n ] }
    end
  end
end
