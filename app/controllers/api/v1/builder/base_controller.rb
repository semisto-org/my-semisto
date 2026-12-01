module Api
  module V1
    module Builder
      # ISC-1154 (#1183) — la base des quatre contrôleurs du Builder par l'API.
      #
      # UNE SEULE chose y vit : comment on RÉSOUT une demande. Le projet builder
      # est global (D1) et vit dans un hub dont l'appelant n'est pas membre :
      # c'est `Recording.visible_to` — via l'exception nommée d'ISC-1133 — qui
      # l'ouvre, jamais une garde recopiée ici. Un 404 pour une demande hors
      # portée reste donc un vrai 404, produit par le même scope que l'écran.
      class BaseController < Api::V1::BaseController
        private

        def demande!(id)
          visible_recordings.active
                            .where(recordable_type: "BuilderRequest")
                            .find(id)
        end

        def demandes
          visible_recordings.active
                            .where(recordable_type: "BuilderRequest", bucket_id: Project.builder.id)
        end

        def builder_scope? = current_api_token.scope?(:builder, Current.hub)
      end
    end
  end
end
