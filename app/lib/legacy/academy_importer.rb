module Legacy
  # Phase 6b.4 (ISC-226/227) — importe la chaîne Academy de l'ancienne app
  # (`~/code/terranova`) vers Terranova-2026, en étrangleur idempotent. Orchestre
  # cinq sous-importeurs (Legacy::Academy::*) dans l'ORDRE DE DÉPENDANCE — le
  # chaînage FK se fait exclusivement via LegacyRef, jamais par clé legacy :
  #
  #   1. training              → Project (kind: academy)   ← racine (crée bucket + outils)
  #   2. participant_category  → ParticipantCategory        ← besoin du projet
  #   3. training_session      → ScheduleEntry              ← besoin du projet
  #   4. training_registration → Participant (+ Contact)    ← besoin du projet ; fusion email
  #   5. training_attendance   → Attendance                 ← besoin registration + session
  #   6. session_feedback      → SessionFeedback (recordable) ← besoin de la séance ; auteur opt.
  #
  # SOUS-ENSEMBLE PRÊT : la chaîne cœur (cinq modèles ci-dessus) PLUS les retours de
  # séance (session_feedback → SessionFeedback, recordable, Phase 6b.2) et trois
  # référentiels hub-scopés (training_location → TrainingLocation, training_type →
  # TrainingType, livrés en 6b.2a ; holiday → TrainingHoliday, jours sans formation,
  # Phase 6b.2 — cibles NON recordables, cf. note de PR). Le reste d'Academy
  # (registration_pack, training_pack[_item], registration_item, training_document,
  # setting, idea_note) reste BLOQUÉ (couche Academio à compléter) — non touché ici.
  # Les référentiels sont autonomes (aucune FK vers training) : ordre libre, joués
  # en tête de chaîne.
  #
  # FORME DES LIGNES (pré-jointes, extraction hors périmètre — synthétique en test) :
  # chaque collection est un tableau de Hash mimant une ligne legacy (clé `:id` =
  # PK legacy). Un run cible un unique hub (l'ancienne app est mono-lab).
  #
  #   Legacy::AcademyImporter.new(hub: hub, creator: user).run(
  #     locations:, types:, holidays:, trainings:, categories:, sessions:, registrations:, attendances:, feedbacks:
  #   )
  #
  # INVARIANTS hérités de Legacy::Importer (par sous-importeur) : idempotence
  # (rejeu×2 = 0 doublon), enrich (ne remplit que les champs vides), FK cross-
  # domaine via LegacyRef + LegacyUnresolvedRef (healing au rejeu), Report par
  # table. Écriture via la spine (Recording.compose!) pour les recordables ;
  # directe (`.save!`, hub-scopée) pour les référentiels TrainingLocation/Type.
  class AcademyImporter
    attr_reader :hub, :creator, :location_importer, :type_importer, :holiday_importer,
                :training_importer, :category_importer,
                :session_importer, :registration_importer, :attendance_importer,
                :carpooling_importer, :feedback_importer, :document_importer,
                :pack_importer, :registration_pack_importer

    def initialize(hub:, creator:)
      @hub = hub
      @creator = creator
    end

    # Exécute la chaîne dans l'ordre de dépendance. Chaque sous-importeur est
    # rejouable indépendamment ; l'orchestrateur ne fait qu'ordonner. Retourne le
    # récap agrégé (Report par table) ; les instances restent accessibles pour les
    # tallies fins (compteurs, non résolus).
    def run(locations: [], types: [], holidays: [], trainings: [], categories: [], sessions: [], registrations: [], attendances: [], feedbacks: [], packs: [], registration_packs: [], documents: [])
      @location_importer     = Academy::TrainingLocationImporter.new(hub: hub, creator: creator).tap { |i| i.run(locations) }
      @type_importer         = Academy::TrainingTypeImporter.new(hub: hub, creator: creator).tap { |i| i.run(types) }
      # Jours sans formation (congés) — référentiel autonome (aucune FK) : joué en tête.
      @holiday_importer      = Academy::HolidayImporter.new(hub: hub, creator: creator).tap { |i| i.run(holidays) }
      @training_importer     = Academy::TrainingImporter.new(hub: hub, creator: creator).tap { |i| i.run(trainings) }
      @category_importer     = Academy::ParticipantCategoryImporter.new(hub: hub, creator: creator).tap { |i| i.run(categories) }
      @session_importer      = Academy::TrainingSessionImporter.new(hub: hub, creator: creator).tap { |i| i.run(sessions) }
      @registration_importer = Academy::TrainingRegistrationImporter.new(hub: hub, creator: creator).tap { |i| i.run(registrations) }
      @attendance_importer   = Academy::TrainingAttendanceImporter.new(hub: hub, creator: creator).tap { |i| i.run(attendances) }
      # Covoiturage (Phase 9.4) : enrichit les Participants DÉJÀ importés (mêmes
      # lignes `registrations`) — après le registration_importer (FK Participant).
      @carpooling_importer   = Academy::CarpoolingImporter.new.tap { |i| i.run(registrations) }
      # Les retours de séance dépendent des séances (FK requise) — joués en fin de chaîne.
      @feedback_importer     = Academy::SessionFeedbackImporter.new(hub: hub, creator: creator).tap { |i| i.run(feedbacks) }
      # Documents (Phase 9.4) : recordables dans le bucket de l'activité — besoin des
      # projets (trainings) + séances (LegacyRef) → joués après sessions/trainings.
      @document_importer     = Academy::TrainingDocumentImporter.new(hub: hub, creator: creator).tap { |i| i.run(documents) }
      # Packs (Phase 6b.2) : besoin des activités + de leurs tarifs (items) → après categories.
      @pack_importer         = Academy::TrainingPackImporter.new(hub: hub, creator: creator).tap { |i| i.run(packs) }
      # Sélections de packs : besoin des packs ET des participants (registrations) → tout à la fin.
      @registration_pack_importer = Academy::RegistrationPackImporter.new(hub: hub, creator: creator).tap { |i| i.run(registration_packs) }

      Rails.logger.info("[Legacy::AcademyImporter] #{summary}")
      summary
    end

    # Récap agrégé : Report (créés/enrichis/inchangés/non résolus) par table.
    def summary
      {
        locations:     location_importer&.report&.to_h,
        types:         type_importer&.report&.to_h,
        holidays:      holiday_importer&.report&.to_h,
        trainings:     training_importer&.report&.to_h,
        categories:    category_importer&.report&.to_h,
        sessions:      session_importer&.report&.to_h,
        registrations: registration_importer&.report&.to_h,
        attendances:   attendance_importer&.report&.to_h,
        carpooling:    carpooling_importer&.report&.to_h,
        feedbacks:     feedback_importer&.report&.to_h,
        documents:     document_importer&.report&.to_h,
        packs:         pack_importer&.report&.to_h,
        registration_packs: registration_pack_importer&.report&.to_h
      }
    end
  end
end
