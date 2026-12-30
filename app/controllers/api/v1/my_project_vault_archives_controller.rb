module Api
  module V1
    # v2 : « Télécharger en zip » sur une sélection d'un coffre « Docs & fichiers »
    # (v1 `vault_items#bulk` avec `bulk_action=download`, `VaultBulk#download`).
    #
    # Mêmes règles que la v1 : le geste demande le droit d'écrire (v1 #1204 : la
    # sélection est cachée au lecteur, et `vaults#download` est gardé), donc 403
    # `read_only_project` pour un lecteur. La sélection est relue depuis les enfants actifs du dossier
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
          next render_read_only_project unless project.writable_by?(Current.user)

          folder = CoffresDuProjet.new(project, hub).dossier!(params[:id])
          batch = VaultBulk.new(vault: folder, actor: Current.user, scope: visible_recordings)
          selection = batch.selection(Array(params[:ids]))
          next render_error("empty_selection", :unprocessable_content) if selection.empty?

          view = folder.recordable
          view.archive.purge if view.archive.attached?
          view.update!(archive_requested_at: Time.current)
          batch.call("download", selection)
          render json: { bulk_action: "download", count: selection.size, archive: { state: "preparing" } }, status: :accepted
        end
      end
    end
  end
end
