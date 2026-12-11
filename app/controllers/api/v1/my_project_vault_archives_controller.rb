module Api
  module V1
    # v2 : « Télécharger en zip » sur une sélection d'un coffre « Docs & fichiers »
    # (v1 `vault_items#bulk` avec `bulk_action=download`, `VaultBulk#download`).
    #
    # Mêmes règles que la v1 : un lecteur télécharge ce qu'il lit (aucune garde
    # d'écriture), la sélection est relue depuis les enfants actifs du dossier
    # (un id d'un autre dossier, projet ou hub ne rejoint jamais le lot), l'archive
    # précédente part avant la reconstruction et la demande est horodatée pour que
    # l'écran dise « en préparation ». L'archive se prépare en arrière-plan
    # (VaultZipJob) ; le lien signé se lit ensuite dans `GET /vaults/{id}` (`view.archive`).
    class MyProjectVaultArchivesController < BaseController
      include ProjectHubResolution

      before_action -> { require_scope!(:projecto) }

      # POST /my/projects/:project_id/vaults/:id/archive { ids: [] }
      def create
        in_project_hub do |project, hub|
          dossier = CoffresDuProjet.new(project, hub).dossier!(params[:id])
          lot = VaultBulk.new(vault: dossier, actor: Current.user, scope: visible_recordings)
          selection = lot.selection(Array(params[:ids]))
          next render_error("empty_selection", :unprocessable_content) if selection.empty?

          vue = dossier.recordable
          vue.archive.purge if vue.archive.attached?
          # `update_column` : l'horodatage de la demande n'est pas une écriture sur le
          # projet. `update!` passerait par la garde d'écriture du modèle (ISC-1072) et
          # refuserait un lecteur, alors que ce geste lui est ouvert, comme le zip du
          # dossier entier (« un lecteur télécharge ce qu'il lit »).
          vue.update_column(:archive_requested_at, Time.current)
          lot.call("download", selection)
          render json: { bulk_action: "download", count: selection.size, archive: { state: "preparing" } }, status: :accepted
        end
      end
    end
  end
end
