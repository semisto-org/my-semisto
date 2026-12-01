module MySemisto
  # 7b.4-V1.x T4 (ISC-518, D8) — LES projets design d'un membre porteur, et rien
  # d'autre. La règle d'accès tient en une phrase : un membre voit un projet
  # design si un CONTACT de ce projet lui est rattaché (`contacts.member_id`).
  #
  # Résolue LIVE (comme les droits Academy) : retirer le porteur d'un projet lui
  # en ferme la porte à la requête suivante, sans job ni cache à invalider.
  class AccessibleDesigns
    def self.for(member) = new(member)

    def initialize(member)
      @member = member
    end

    def all
      return Project.none if contact_ids.empty?

      Project.where(kind: "design", status: "active", is_template: false)
             .where(id: ProjectHolder.where(contact_id: contact_ids).select(:project_id))
             .order(:name)
    end

    def any? = all.exists?

    # 404 plutôt que 403 (patron Academy) : un projet qu'on ne porte pas n'existe
    # pas pour ce membre — l'URL directe ne dit rien de son existence.
    def find(id) = all.find_by(id: id)

    private

    def contact_ids
      @contact_ids ||= @member ? Contact.where(member_id: @member.id).pluck(:id) : []
    end
  end
end
