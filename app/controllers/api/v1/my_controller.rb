module Api
  module V1
    # ISC-410 — les vues du matin : mes timesheets, mes bookmarks. Les mêmes
    # règles que l'écran (time_tracking du projet respecté, ordre du marque-page).
    class MyController < BaseController
      def timesheets
        recordings = visible_recordings.where(recordable_type: "Timesheet")
          .preload(:recordable, :bucket).order(created_at: :desc)
          .select { |r| r.recordable.user_id == Current.user.id && r.bucket&.time_tracking_enabled? }
        render json: {
          timesheets: recordings.map { |r|
            t = r.recordable
            # #1242 — `beyond_package` : les heures facturables passées AU-DELÀ
            # du forfait du client. Elles restent comptées dans `billable` (le
            # drapeau qualifie, il n'exclut pas) et dans `total_hours` ; c'est un
            # total séparé, jamais une soustraction.
            { id: r.id, project: r.bucket&.name, project_id: r.bucket_id, worked_on: t.worked_on,
              hours: t.hours.to_f, billable: t.billable, beyond_package: t.beyond_package,
              description: t.description, phase: t.phase }
          },
          total_hours: recordings.sum { |r| r.recordable.hours.to_f }
        }
      end

      def bookmarks
        ids = Bookmark.where(user: Current.user, bookmarkable_type: "Recording").order(created_at: :desc).pluck(:bookmarkable_id)
        recordings = visible_recordings.where(id: ids).preload(:bucket, :parent, :recordable).index_by(&:id).values_at(*ids).compact
        render json: {
          bookmarks: recordings.map { |r|
            # `type_label` : le nom du type en français (« Message », « Commentaire »),
            # pour l'écran v2 « Signets » ; `title` peut manquer (un commentaire).
            # `lien` : chemin React relatif à `/app` quand l'écran existe (sinon null → porte /ouvrir).
            { id: r.id, type: r.recordable_type, type_label: type_label(r), title: r.title, project: r.bucket&.name, project_id: r.bucket_id,
              lien: LienV2.app_path(r) }
          }
        }
      end

      private

      def type_label(recording)
        recording.recordable_type.safe_constantize&.model_name&.human&.upcase_first || recording.recordable_type
      end
    end
  end
end
