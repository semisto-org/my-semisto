module MySemisto
  # ISC-275 — trombinoscope OPT-IN d'une activité : nom / email / téléphone des
  # participants, exposés SEULEMENT si l'activité a `share_participant_directory`.
  # Contrairement au covoiturage (anonymisé, ISC-273), ici l'admin a explicitement
  # ouvert l'annuaire des participants → coordonnées complètes assumées.
  module ActivityParticipants
    Person = Struct.new(:name, :email, :phone, keyword_init: true)

    module_function

    # Les participants VIVANTS de l'activité (spine), triés par nom d'affichage.
    def for(activity)
      Recording.active
               .where(recordable_type: "Participant", bucket_id: activity.id)
               .preload(recordable: :contact)
               .map(&:recordable)
               .map { |p| to_person(p.contact) }
               .compact
               .sort_by { |person| person.name.to_s.downcase }
    end

    def to_person(contact)
      return nil if contact.nil?

      Person.new(name: contact.civil_name, email: contact.email.presence, phone: contact.phone.presence)
    end
  end
end
