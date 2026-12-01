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
      return render(:absent) unless @racine

      @coffre_lentille = @racine
      @dossier_formateurs = dossier_formateurs
      charger_ecran_du_coffre(dossier_demande || @racine)
    end

    private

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
