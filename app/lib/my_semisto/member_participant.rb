module MySemisto
  # ISC-270/272 — le Participant du MEMBRE dans une activité, résolu AU NIVEAU MODÈLE
  # et scopé au bucket de l'activité (spine « Tout est un Recording »). Le contact est
  # apparié comme partout dans le portail : lien CRM explicite (`contacts.member_id`)
  # OU même email (insensible à la casse), tous hubs confondus — mais restreint aux
  # Participants VIVANTS de CETTE activité.
  #
  # Sert de socle à deux écritures membre : la soumission d'avis (l'auteur = ce
  # contact) et le covoiturage (les colonnes vivent sur ce Participant).
  module MemberParticipant
    module_function

    # Le Participant (recordable) du membre dans l'activité, ou nil s'il n'est pas
    # inscrit. Le premier si (cas limite) plusieurs contacts appariés.
    def for(member, activity)
      return nil if member.nil? || activity.nil?

      cids = contact_ids(member)
      return nil if cids.empty?

      Recording.active
               .where(recordable_type: "Participant", bucket_id: activity.id)
               .joins("JOIN participants p ON p.id = recordings.recordable_id")
               .where("p.contact_id IN (?)", cids)
               .order(:id)
               .first&.recordable
    end

    # Contacts du membre, tous hubs confondus (lien CRM OU même email).
    def contact_ids(member)
      Contact
        .where("contacts.member_id = :id OR LOWER(contacts.email) = :email",
               id: member.id, email: member.email.to_s.downcase)
        .pluck(:id)
    end
  end
end
