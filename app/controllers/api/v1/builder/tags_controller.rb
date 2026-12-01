module Api
  module V1
    module Builder
      # ISC-1154 (#1183) — LES ÉTIQUETTES PAR L'API.
      #
      # `PUT` et non `POST` : le verbe dit le geste. On REMPLACE l'ensemble des
      # étiquettes d'une demande — c'est ce qu'un agent veut faire après avoir
      # relu un triage — et un POST aurait laissé croire à un ajout, avec la
      # question « et pour retirer ? » sans réponse.
      #
      # `index` reste en lecture ouverte (scope `projecto`) : proposer une
      # complétion ne demande aucun pouvoir. L'ÉCRITURE, elle, demande le grant.
      class TagsController < BaseController
        before_action -> { require_scope!(:builder) }, only: %i[update rename destroy]
        before_action -> { require_scope!(:projecto) }, only: %i[index]

        rescue_from BuilderRequest::NotABuilder, with: :not_a_builder

        def index
          # `id` voyage avec le nom : c'est lui qu'on donne à `PATCH`/`DELETE
          # /builder/tags/{id}` (un nom dans un chemin se casse au premier accent).
          comptes = Tag.where(hub_id: Hub.product!.id)
                       .left_joins(:builder_request_tags)
                       .group("tags.id", "tags.name").order("tags.name")
                       .count("builder_request_tags.id")
          render json: { tags: comptes.map { |(id, nom), nombre| { id: id, name: nom, requests_count: nombre } } }
        end

        def update
          recording = demande!(params[:id])
          noms = recording.recordable.retag!(params[:tags], by: Current.user)
          render json: { recording_id: recording.id, tags: noms }
        end

        # ISC-1150 — RENOMMER un mot du vocabulaire, comme l'écran `/builder/tags` :
        # espaces resserrés, un nom vide ou déjà pris est un 422 `rename_failed`.
        def rename
          tag = tag!(params[:id])
          nom = params[:name].to_s.strip.squeeze(" ")
          return render_error("rename_failed", :unprocessable_content) if nom.blank? || !tag.update(name: nom)

          render json: { tag: { id: tag.id, name: tag.name } }
        rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique
          render_error("rename_failed", :unprocessable_content)
        end

        # SUPPRIMER DÉTACHE : les demandes ne bougent pas, elles perdent le mot.
        # La réponse dit le prix payé (`detached`), que l'écran annonce avant.
        def destroy
          tag = tag!(params[:id])
          detaches = tag.builder_request_tags.count
          tag.destroy!
          render json: { deleted: tag.id, detached: detaches }
        end

        private

        # Les tags du HUB PRODUIT, jamais ceux du hub courant (D1) : un id d'un
        # tag CRM d'un hub est un 404 ici.
        def tag!(id) = Tag.where(hub_id: Hub.product!.id).find(id)

        def not_a_builder = render_error("insufficient_scope", :forbidden, required: "builder")
      end
    end
  end
end
