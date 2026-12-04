module MySemisto
  # ISC-273 — listes de covoiturage ANONYMISÉES d'une activité. On ne renvoie JAMAIS
  # d'email / nom complet / téléphone : chaque entrée expose uniquement le PRÉNOM
  # (premier mot du nom du contact), la localisation de départ et « contactable »
  # (un email est présent, donc le relais est possible). L'anonymisation est faite
  # ICI (niveau modèle) — la vue ne reçoit que des `Rider` déjà expurgés.
  #
  # Le champ `id` est l'id du Participant (pas une donnée personnelle) : il sert de
  # cible opaque au relais email (le contrôleur re-scope au bucket avant d'envoyer).
  module CarpoolingParticipants
    Rider = Struct.new(:id, :first_name, :city, :postal, :country, :contactable, keyword_init: true)

    # Le magasin du `rate_limit` du relais (API v2) : le cache de l'app, qu'un
    # test remplace par une mémoire (le cache de test est un null_store), comme
    # `ContactsListe::Cadence`.
    module Cadence
      class << self
        attr_accessor :backend

        def increment(...) = (backend || Rails.cache).increment(...)
      end
    end

    module_function

    # { drivers: [Rider…], seekers: [Rider…] } — participants de l'activité qui
    # proposent (offering) / cherchent (seeking) un covoiturage, MOINS le membre
    # courant. « none » exclu par construction.
    def for(activity, exclude: nil)
      grouped = active_participants(activity, exclude_id: exclude&.id).group_by(&:carpooling)
      {
        drivers: Array(grouped["offering"]).map { |p| to_rider(p) },
        seekers: Array(grouped["seeking"]).map { |p| to_rider(p) }
      }
    end

    # Le Participant cible du relais, re-scopé au bucket de l'activité (anti-fuite) ;
    # nil si l'id n'est pas un participant vivant de cette activité.
    def find_target(activity, participant_id)
      Recording.active
               .where(recordable_type: "Participant", bucket_id: activity.id, recordable_id: participant_id)
               .first&.recordable
    end

    # La cible du relais de l'API v2 : seulement un participant LISTÉ (qui
    # propose ou cherche un covoiturage), comme les listes de la fiche. Tout
    # autre id : nil, donc le même 404 que l'inconnu.
    def find_listed_target(activity, participant_id)
      target = find_target(activity, participant_id)
      target if target && %w[offering seeking].include?(target.carpooling)
    end

    def active_participants(activity, exclude_id: nil)
      scope = Recording.active
                       .where(recordable_type: "Participant", bucket_id: activity.id)
                       .joins("JOIN participants p ON p.id = recordings.recordable_id")
                       .where("p.carpooling IN ('offering', 'seeking')")
                       .order(:id)
                       .preload(recordable: :contact)
      scope = scope.where.not(recordable_id: exclude_id) if exclude_id
      scope.map(&:recordable)
    end

    def to_rider(participant)
      contact = participant.contact
      Rider.new(
        id: participant.id,
        first_name: anon_first_name(contact),
        city: participant.departure_city.presence,
        postal: participant.departure_postal_code.presence,
        country: participant.departure_country.presence,
        contactable: contact&.email.present?
      )
    end

    # Prénom = premier mot du nom du contact ; jamais l'email complet.
    def anon_first_name(contact)
      return I18n.t("my_semisto.academy.carpooling.someone") if contact.nil?

      (contact.first_name.presence || contact.nom_civil.to_s.split(/[\s@]/).first).to_s
    end
  end
end
