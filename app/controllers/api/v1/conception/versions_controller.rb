module Api
  module V1
    module Conception
      # Parité interface ↔ API — LES VERSIONS DU PLAN (ISC-504, D9). Jumeau de
      # `Conception::VersionsController` : une version NOMMÉE est une prise de vue
      # de la scène (`DesignVersion.capture!`) — `POST /recordings` composerait
      # une version VIDE, sans snapshot. La restauration pose d'abord son FILET
      # (l'état courant devient une version auto « Avant restauration ») puis
      # applique (`DesignVersion#restaurer!`) : rien n'est perdu. Le renommage
      # passe par `PATCH /recordings/{id}` (`title`).
      class VersionsController < BaseController
        def create
          design = hub_design_projects.find(params[:design_id])
          return unless ensure_editor!(design.id)

          recording = DesignVersion.capture!(
            concept_recording_of(design), kind: "named", creator: Current.user,
            name: params[:name].presence || I18n.t("conceptio.editor.versions.default_name",
                                                   date: I18n.l(Date.current, format: :long)),
            note: params[:note].presence
          )
          render_recording(recording, status: :created)
        end

        def restore
          recording = design_recording!("DesignVersion", params[:id])
          return unless ensure_editor!(recording.bucket_id)

          design = recording.bucket
          recording.recordable.restaurer!(
            concept_recording_of(design), actor: Current.user,
            filet_name: I18n.t("conceptio.editor.versions.before_restore_name",
                               date: I18n.l(Time.current, format: :short))
          )
          broadcast!(design.id, kind: "restored",
                                payload: { "name" => recording.title, "by" => Current.user.display_name })
          render_recording(recording)
        end
      end
    end
  end
end
