module Legacy
  module Academy
    # Phase 6b.2 — `academy/session_feedback` → `SessionFeedback` (recordable).
    #
    # Un retour « à chaud » sur une séance : note 1–5, commentaire, recommandation.
    # C'est un recordable project-scopé rattaché à la SÉANCE notée (parent = le
    # Recording de la ScheduleEntry ; bucket = le projet de cette séance), résolue
    # via LegacyRef — jamais par clé legacy.
    #
    #   academy_session_feedbacks.session_id       → ScheduleEntry (via LegacyRef) — REQUISE
    #   academy_session_feedbacks.contact_id        → Contact (auteur, via LegacyRef) — OPTIONNELLE
    #   academy_session_feedbacks.rating            → rating (note 1–5)
    #   academy_session_feedbacks.comment           → comment
    #   academy_session_feedbacks.would_recommend   → would_recommend
    #
    # HEALING : la séance non résolue → création différée (loggée), reconstruite au
    # rejeu (le propre de l'étrangleur). L'auteur (contact) est OPTIONNEL : posé au
    # rejeu via `after_import_row` quand le domaine CRM est importé — le retour n'est
    # jamais bloqué faute d'auteur (la valeur, note+commentaire, est préservée d'abord).
    #
    # La soumission par le membre (auteur lié systématiquement, unicité séance ×
    # participant) est la Phase 9 (My Semisto) — HORS PÉRIMÈTRE.
    class SessionFeedbackImporter < BaseImporter
      def legacy_table = "academy_session_feedbacks"
      def target_class = SessionFeedback

      private

      # Enrichissables au rejeu (la prod vivante fait foi). `.presence` sur le
      # commentaire évite un enrich spurious quand le legacy porte "" (colonne
      # default ""). `would_recommend` (booléen) n'est pas enrichi (false.blank?
      # est vrai en Ruby) — posé uniquement à la création.
      def attributes(row) = { rating: row[:rating], comment: row[:comment].presence }.compact

      # ISC-229/270 — « crée si absent » : au premier import, si un avis SIGNÉ existe
      # déjà pour cette séance × auteur (soumission portail du membre, index unique),
      # on le RÉUTILISE (LegacyRef pointé dessus) au lieu d'en créer un doublon qui
      # violerait l'unicité. N'agit que quand séance ET auteur sont résolus ; sinon
      # nil → création (auteur posé plus tard par after_import_row).
      def match_existing(row)
        return nil if row[:contact_id].blank?
        entry = LegacyRef.for("academy_training_sessions", row[:session_id])&.new_record
        contact = LegacyRef.for("contacts", row[:contact_id])&.new_record
        return nil unless entry && contact
        SessionFeedback.find_by(schedule_entry: entry, contact: contact)
      end

      def build_record(_attrs, row)
        entry = resolve!(row, fk_column: "session_id", legacy_table: "academy_training_sessions", legacy_id: row[:session_id])
        return nil unless entry # séance pas encore importée → différé (loggé), rejouable

        Recording.compose!(
          bucket: entry.recording.bucket, creator: creator, parent: entry.recording,
          recordable: SessionFeedback.new(
            schedule_entry: entry,
            rating: row[:rating], comment: row[:comment].to_s, would_recommend: row[:would_recommend]
          ),
          title: "Retour — #{entry.recording.title}"
        ).recordable
      end

      # Auteur optionnel, posé/réparé au rejeu quand le Contact CRM est résolu.
      # Non bloquant : un retour sans auteur connu reste valide (auteur = nil).
      # Garde d'unicité (ISC-270) : on ne rebinde pas l'auteur si un AUTRE avis signé
      # existe déjà pour cette séance × auteur (soumission portail) — sinon l'index
      # unique lèverait. Le retour interne reste alors sans auteur (non bloquant).
      def after_import_row(feedback, row, _ref)
        return if feedback.contact_id.present? || row[:contact_id].blank?
        contact = resolve!(row, fk_column: "contact_id", legacy_table: "contacts", legacy_id: row[:contact_id])
        return unless contact
        return if SessionFeedback.where(schedule_entry_id: feedback.schedule_entry_id, contact_id: contact.id)
                                 .where.not(id: feedback.id).exists?
        feedback.update!(contact: contact)
      end
    end
  end
end
