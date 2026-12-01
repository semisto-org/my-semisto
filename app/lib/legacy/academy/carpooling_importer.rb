module Legacy
  module Academy
    # Phase 9.4 — covoiturage d'une inscription legacy → `Participant`.
    #
    # `TrainingRegistrationImporter` importe l'inscription en `Participant` mais
    # laisse EXPLICITEMENT le covoiturage hors périmètre (couche Academio). Ce
    # volet complète le Participant DÉJÀ importé avec les colonnes covoiturage —
    # il n'en crée jamais un nouveau ni son LegacyRef (ceux de l'inscription font
    # foi). Il consomme la MÊME collection `registrations` (SELECT * → colonnes
    # `carpooling`, `departure_city/postal_code/country` présentes).
    #
    #   academy_training_registrations.carpooling            → carpooling (none/seeking/offering)
    #   academy_training_registrations.departure_city        → departure_city
    #   academy_training_registrations.departure_postal_code → departure_postal_code
    #   academy_training_registrations.departure_country     → departure_country
    #
    # Le Participant est résolu via LegacyRef("academy_training_registrations", id) —
    # jamais par clé legacy. Inscription pas encore importée (Participant absent) →
    # compté `unresolved` (compteur seulement, PAS de LegacyUnresolvedRef : la FK
    # training de l'inscription est déjà loggée par son importeur ; le covoiturage
    # se pose naturellement au rejeu, une fois le Participant présent — healing).
    #
    # ÉCRITURE « remplit les trous » (le membre a pu éditer via le portail) :
    #   • carpooling : posé seulement si legacy ≠ "none" ET Participant encore au
    #     défaut "none" (indistinguable d'un non-renseigné) ;
    #   • departure_* : posé seulement si legacy présent ET colonne 2026 vide.
    # Idempotent : rejeu = inchangé.
    class CarpoolingImporter < Legacy::Importer
      def legacy_table = "academy_training_registrations"
      def target_class = Participant

      private

      # Cible = Participant existant (résolu par LegacyRef) ; jamais de création.
      def import_row(row)
        participant = LegacyRef.for(legacy_table, row.fetch(:id))&.new_record
        unless participant
          report.unresolved += 1 # Participant pas encore importé → rejouable (healing)
          return
        end

        changes = carpooling_changes(participant, row)
        if changes.empty?
          report.unchanged += 1
        else
          participant.update!(changes)
          report.enriched += 1
        end
      end

      def carpooling_changes(participant, row)
        changes = {}
        carpooling = row[:carpooling].to_s
        if Participant::CARPOOLINGS.include?(carpooling) && carpooling != "none" && participant.carpooling == "none"
          changes[:carpooling] = carpooling
        end
        %i[departure_city departure_postal_code departure_country].each do |col|
          value = row[col]
          changes[col] = value if value.present? && participant.public_send(col).blank?
        end
        changes
      end

      # Redéfini par import_row ; jamais appelé.
      def attributes(_row) = {}
    end
  end
end
