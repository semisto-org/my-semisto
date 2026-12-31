module Academio
  # 2026-10-08 (Michael) — les DOCUMENTS de l'Academy dans la lentille : le coffre
  # Docs & Files du projet « maison » du pôle Academy (`Pole#home_project`),
  # rendu avec l'écran de toujours (`vaults/_screen`). Aucun modèle, aucune copie :
  # un lien cloud posé dans le projet apparaît ici, et inversement, parce que ce
  # sont LES MÊMES recordings.
  #
  # L'accès reste celui du projet : le coffre s'obtient par `visible_recording!`,
  # et l'écriture par `lecture_seule?` comme dans le projet. Sans projet, sans
  # coffre ou sans accès, la page le dit au lieu de répondre 404 — l'onglet est
  # dans la barre de toute la coordination.
  class DocumentsController < InterfaceController
    include VaultScreen

    self.interface_key = "academio"

    def show
      @projet = current_hub.poles.find_by(canonical_key: "academy")&.home_project
      @root = vault_root(@projet)
      @dossier = requested_folder if @root
      # v2 (2026-12) : le coffre du pôle est l'écran React `/app/academy/documents` (mêmes dossiers, tris, filtres, gestes
      # que le coffre d'un projet ; y compris la page « absent », que l'écran dit lui-même). Redirigé APRÈS la garde (la
      # lentille `academio`, le coffre par `visible_recording!`) et AVANT `trainers_folder`, qui écrit : l'écran React
      # le fait naître par son propre geste. Un dossier que l'écran React ne lit pas (corbeille, hors coffre visible) reste servi par la v1.
      return if redirects_to_react_screen

      return render(:absent) unless @root

      @lens_vault = @root
      @trainers_folder = trainers_folder
      load_vault_screen(@dossier || @root)
    end

    private

    # `?ancienne=1` (sondes des lentilles, bancs) et un cadre Turbo gardent la page v1. Le dossier
    # est celui que la garde a retrouvé sous la racine (jamais l'id de la requête) ; sans lui, la racine. Tri, type et
    # extension sont bornés comme le fait `VaultsController#show`.
    def redirects_to_react_screen
      return false if turbo_frame_request? || (@dossier && !vault_recording_readable_in_react?(@dossier))

      sort = VaultOrdering.normalize(params[:sort])
      type = params[:type] if VaultScreen::TYPES.include?(params[:type])
      extension = params[:file_type].to_s.downcase[/\A[a-z0-9]{1,12}\z/]
      redirects_hub_screen_to_react(id: @dossier&.id, sort: (sort unless sort == VaultOrdering::DEFAULT), type: type, file_type: extension)
    end

    # 2026-10-28 — le dossier « Espace formateur », partagé avec les
    # formateur·rices dans My Semisto (`MySemisto::TrainerResources`). Il naît
    # ici, là où l'équipe range ses documents, dès que quelqu'un qui peut écrire
    # dans le projet ouvre l'onglet.
    def trainers_folder
      resources = MySemisto::TrainerResources.new(current_hub)
      return resources.folder unless @projet.writable_by?(Current.user)

      resources.ensure!(creator: Current.user)
    end

    # Pose `@absence` (:no_project, :no_vault, :no_access) quand il n'y a rien à
    # montrer : la page vide dit laquelle des trois, et donc quoi faire.
    def vault_root(project)
      return absent(:no_project) unless project

      tool = project.tools.visible.where(kind: "vault").ordered.first
      return absent(:no_vault) unless tool&.root_recording_id

      visible_recording!("Vault", tool.root_recording_id)
    rescue ActiveRecord::RecordNotFound
      absent(:no_access)
    end

    def absent(reason)
      @absence = reason
      nil
    end

    # `?dossier=` — un sous-dossier du MÊME coffre, jamais un autre : on remonte
    # ses parents jusqu'à la racine. Un id étranger retombe sur la racine.
    def requested_folder
      return nil if params[:dossier].blank? || params[:dossier].to_s == @root.id.to_s

      folder = visible_recording!("Vault", params[:dossier])
      folder if under_root?(folder)
    rescue ActiveRecord::RecordNotFound
      nil
    end

    def under_root?(folder)
      parent = folder.parent
      while parent
        return true if parent.id == @root.id

        parent = parent.parent
      end
      false
    end
  end
end
