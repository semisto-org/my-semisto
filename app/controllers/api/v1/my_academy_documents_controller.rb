module Api
  module V1
    # v2 : l'onglet « Documents » de l'Academy (`/app/academy/documents`), jumeau
    # de `::Academio::DocumentsController` : le coffre Docs et fichiers du projet
    # « maison » du pôle Academy. Cette porte ne dit que lequel ; l'écran le lit
    # ensuite comme l'onglet Documents de ce projet (`/vaults/:id`), sous le même
    # contrôle d'accès.
    #
    # Sans projet, sans coffre ou sans accès, la réponse le dit (`absence`) au
    # lieu d'un 404, comme la page v1 : l'onglet est dans la barre de toute la
    # coordination.
    class MyAcademyDocumentsController < Academio::BaseController
      def show
        projet = Current.hub.poles.find_by(canonical_key: "academy")&.projet_maison
        absence, racine_id = racine_du_coffre(projet)
        render json: AcademyDocumentsResource.new(
          { projet: projet, absence: absence, racine_id: racine_id,
            dossier_formateurs_id: (dossier_formateurs_id if racine_id),
            peut_ecrire: racine_id.present? && projet.writable_by?(Current.user) }
        ).serialize
      end

      # Le dossier « Espace formateur » naît à l'ouverture de l'onglet par quelqu'un qui peut écrire dans le projet
      # (la v1 le créait en rendant la page ; une lecture de l'API, elle, n'écrit pas). Idempotent : s'il existe, il est rendu
      # tel quel. Sans coffre lisible : 404 ; sans droit d'écriture sur le projet : 403 `read_only_project` ; en prise d'identité :
      # 403 `impersonation_refused` (le dossier porterait le nom de la personne imitée).
      def dossier_formateurs
        return render_error("impersonation_refused", :forbidden, message: I18n.t("academio.documents.impersonation_refused")) if Current.impersonation

        projet = Current.hub.poles.find_by(canonical_key: "academy")&.projet_maison
        _absence, racine_id = racine_du_coffre(projet)
        return render_not_found unless racine_id
        return render_error("read_only_project", :forbidden) unless projet.writable_by?(Current.user)

        ressources = ::MySemisto::TrainerResources.new(Current.hub)
        existant = ressources.folder
        dossier = existant || ressources.ensure!(creator: Current.user)
        render json: { dossier_formateurs_id: dossier.id }, status: (existant ? :ok : :created)
      end

      private

      def racine_du_coffre(projet)
        return [ :no_project, nil ] unless projet

        outil = projet.tools.visible.where(kind: "vault").ordered.first
        return [ :no_vault, nil ] unless outil&.root_recording_id
        return [ :no_access, nil ] unless openable_recordings.where(recordable_type: "Vault").exists?(id: outil.root_recording_id)

        [ nil, outil.root_recording_id ]
      end

      # Le dossier « Espace formateur » (`MySemisto::TrainerResources`), s'il
      # existe : l'écran l'annonce quand on y entre. Une lecture ne le crée pas
      # (la v1 le fait naître à l'ouverture de l'onglet par quelqu'un qui écrit).
      def dossier_formateurs_id
        MySemisto::TrainerResources.new(Current.hub).folder&.id
      end
    end
  end
end
