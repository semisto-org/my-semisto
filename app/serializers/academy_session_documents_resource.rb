# v2 : l'onglet « Documents » d'une session Academy (`GET /api/v1/my/academy/sessions/:id/documents`),
# d'après l'écran v1 `training_documents/index` : les documents GÉNÉRAUX d'abord,
# puis une section par séance dans l'ordre CHRONOLOGIQUE ; une séance sans
# document ne fait pas de section, et les documents d'une séance qui n'est plus
# visible (corbeille) retombent dans « Généraux » plutôt que de disparaître.
# Dans chaque groupe, du plus récent au plus ancien (`TrainingDocuments.for`).
class AcademySessionDocumentsResource
  class << self
    def call(page, scope:, read_only:)
      list = page.list
      activity = page.activity
      documents = TrainingDocuments.for(activity)
      sessions = chronological_sessions(scope, activity)
      {
        academy_session_documents: {
          id: list.id,
          entete: { session: AcademySessionResource.session(page), onglets: AcademySessionResource.onglets(page, false),
                    reglages: "/app/academy/sessions/#{list.id}/reglages" },
          can_write: !read_only,
          total: documents.size,
          max_bytes: [ TrainingDocument::MAX_FILE_BYTES, ApiDirectUpload::MAX_BYTES ].min,
          sessions: read_only ? [] : sessions.map { |rec| { id: rec.recordable_id, label: helpers.training_document_session_option(rec) } },
          groups: groups(documents, sessions)
        }
      }
    end

    # Les séances de l'activité que la personne voit, dans l'ordre de la page de
    # l'outil (même requête que `TrainingDocumentsController#chronological_sessions`).
    def chronological_sessions(scope, activity)
      scope.active
           .where(recordable_type: "ScheduleEntry", bucket_id: activity.id)
           .joins("JOIN schedule_entries se ON se.id = recordings.recordable_id")
           .order(Arel.sql("se.starts_at ASC NULLS LAST, recordings.id ASC"))
           .preload(:recordable)
           .to_a
    end

    def groups(documents, sessions)
      by_session = documents.group_by(&:schedule_entry_id)
      general = by_session.delete(nil) || []
      orphans = by_session.except(*sessions.map(&:recordable_id)).values.flatten
      general = (general + orphans).sort_by { |d| -d.uploaded_at.to_i }

      g = []
      g << group("general", I18n.t("training.documents.general_title"), nil, general) if general.any?
      sessions.each do |rec|
        docs = by_session[rec.recordable_id]
        g << group("session-#{rec.recordable_id}", rec.title, helpers.training_document_session_dates(rec), docs) if docs
      end
      g
    end

    def group(key, title, dates, documents)
      { key: key, title: title, dates: dates, documents: documents.map { |d| document(d) } }
    end

    def document(d)
      blob = d.file.attached? ? d.file.blob : nil
      {
        recording_id: d.recording.id,
        name: d.name,
        origin: d.uploaded_by,
        origin_label: I18n.t("training.documents.uploaded_by.#{d.uploaded_by}"),
        bytes: blob&.byte_size,
        uploaded_on: d.uploaded_at&.to_date&.iso8601,
        download_url: blob && Rails.application.routes.url_helpers.rails_blob_path(d.file, disposition: "attachment", only_path: true)
      }
    end

    def helpers = ApplicationController.helpers
  end
end
