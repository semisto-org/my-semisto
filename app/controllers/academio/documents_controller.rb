module Academio
  # 2026-10-08 (Michael) — les DOCUMENTS de l'Academy dans la lentille : le coffre
  # Docs & Files du projet « maison » du pôle Academy (`Pole#projet_maison`),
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
      @projet = current_hub.poles.find_by(canonical_key: "academy")&.projet_maison
      @racine = racine_du_coffre(@projet)
      @dossier = dossier_demande if @racine
      # v2 (2026-12) : le coffre du pôle est l'écran React `/app/academy/documents` (mêmes dossiers, tris, filtres, gestes
      # que le coffre d'un projet ; y compris la page « absent », que l'écran dit lui-même). Redirigé APRÈS la garde (la
      # lentille `academio`, le coffre par `visible_recording!`) et AVANT `dossier_formateurs`, qui écrit : l'écran React
      # le fait naître par son propre geste. Un dossier que l'écran React ne lit pas (corbeille, hors coffre visible) reste servi par la v1.
      return if redirige_vers_l_ecran_react

      return render(:absent) unless @racine

      @coffre_lentille = @racine
      @dossier_formateurs = dossier_formateurs
      charger_ecran_du_coffre(@dossier || @racine)
    end

    private

    # `?ancienne=1` (sondes des lentilles, bancs), la prise d'identité et un cadre Turbo gardent la page v1. Le dossier
    # est celui que la garde a retrouvé sous la racine (jamais l'id de la requête) ; sans lui, la racine. Tri, type et
    # extension sont bornés comme le fait `VaultsController#show`.
    def redirige_vers_l_ecran_react
      return false if turbo_frame_request? || (@dossier && !recording_du_coffre_lisible_en_react?(@dossier))

      tri = VaultOrdering.normalize(params[:sort])
      type = params[:type] if VaultScreen::TYPES.include?(params[:type])
      extension = params[:file_type].to_s.downcase[/\A[a-z0-9]{1,12}\z/]
      redirige_ecran_du_hub_vers_react(id: @dossier&.id, sort: (tri unless tri == VaultOrdering::DEFAULT), type: type, file_type: extension)
    end

    # 2026-10-28 — le dossier « Espace formateur », partagé avec les
    # formateur·rices dans My Semisto (`MySemisto::TrainerResources`). Il naît
    # ici, là où l'équipe range ses documents, dès que quelqu'un qui peut écrire
    # dans le projet ouvre l'onglet.
    def dossier_formateurs
      ressources = MySemisto::TrainerResources.new(current_hub)
      return ressources.folder unless @projet.writable_by?(Current.user)

      ressources.ensure!(creator: Current.user)
    end

    # Pose `@absence` (:no_project, :no_vault, :no_access) quand il n'y a rien à
    # montrer : la page vide dit laquelle des trois, et donc quoi faire.
    def racine_du_coffre(projet)
      return absent(:no_project) unless projet

      outil = projet.tools.visible.where(kind: "vault").ordered.first
      return absent(:no_vault) unless outil&.root_recording_id

      visible_recording!("Vault", outil.root_recording_id)
    rescue ActiveRecord::RecordNotFound
      absent(:no_access)
    end

    def absent(raison)
      @absence = raison
      nil
    end

    # `?dossier=` — un sous-dossier du MÊME coffre, jamais un autre : on remonte
    # ses parents jusqu'à la racine. Un id étranger retombe sur la racine.
    def dossier_demande
      return nil if params[:dossier].blank? || params[:dossier].to_s == @racine.id.to_s

      dossier = visible_recording!("Vault", params[:dossier])
      dossier if sous_la_racine?(dossier)
    rescue ActiveRecord::RecordNotFound
      nil
    end

    def sous_la_racine?(dossier)
      parent = dossier.parent
      while parent
        return true if parent.id == @racine.id

        parent = parent.parent
      end
      false
    end
  end
end
