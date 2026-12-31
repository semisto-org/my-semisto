module Api
  module V1
    module Plant
      # Phase 7 — base des endpoints du catalogue botanique GLOBAL (Planto).
      # Lecture ouverte : tout token valide (aucun scope hub requis, aucune
      # isolation hub — la donnée est globale par construction). On NEUTRALISE
      # donc la garde `set_api_hub` héritée (qui exigerait un hub).
      #
      # ÉCRITURE (ISC-225) : réservée au scope `planto` (interface GLOBALE, sans hub —
      # cf. `InterfaceGrant::GLOBAL_INTERFACES`). La SUPPRESSION l'est aussi : gérer un
      # référentiel à distance, c'est aussi pouvoir retirer un doublon d'import.
      class BaseController < Api::V1::BaseController
        MAX_PER_PAGE = 200

        skip_before_action :set_api_hub
        # `if:` plutôt que `only:` : les contrôleurs de relecture (propositions,
        # documentation) n'ont pas ces trois actions, et Rails refuse un `only:`
        # qui nomme une action absente (`raise_on_missing_callback_actions`).
        before_action -> { require_scope!(:planto) }, if: -> { action_name.in?(%w[create update destroy]) }
        # Refonte, étape 8 — la base est gelée (`Plant::FreezeSwitch`) : toute écriture,
        # fiches, annexes, propositions et documentation, est refusée en le
        # disant, avec l'adresse de la base qui fait foi. La lecture reste.
        before_action :refuse_if_frozen, unless: -> { request.get? || request.head? }

        private

        def refuse_if_frozen
          return if performed? || !::Plant::FreezeSwitch.active?
          render_error("catalogue_gele", :forbidden, designer_url: ::Plant::FreezeSwitch::DESIGNER_URL)
        end

        # Supprimer une fiche encore utilisée casserait le travail d'autrui — une
        # palette de membre, un lot de pépinière, une palette de projet design. On
        # refuse en DISANT qui la retient, plutôt que de détruire ou de taire.
        def destroy_record!(record, usages)
          held_by = usages.filter_map { |label, count| "#{label}: #{count}" if count.positive? }
          if held_by.any?
            return render_error("in_use", :conflict, used_by: held_by)
          end

          record.destroy!
          head :no_content
        end

        # Le catalogue dépasse le millier de fiches : un index qui rend tout est un
        # piège pour le client autant que pour le serveur. Pagination bornée, et
        # l'enveloppe dit toujours où l'on en est.
        def paginate(scope)
          per_page = (params[:per_page].presence || 100).to_i.clamp(1, MAX_PER_PAGE)
          page = [ params[:page].to_i, 1 ].max
          total = scope.count
          [ scope.offset((page - 1) * per_page).limit(per_page),
            { page: page, per_page: per_page, total: total, pages: [ (total / per_page.to_f).ceil, 1 ].max } ]
        end

        # Champs écrivables d'une fiche botanique, DÉRIVÉS DU SCHÉMA : toute colonne
        # (hors id/timestamps) est écrivable par la routine d'audit du catalogue. Les
        # colonnes `jsonb` se permettent selon leur forme — défaut `[]` → tableau,
        # défaut `{}` → hash libre — pour que la fiche reste complète sans lister à la
        # main soixante champs qui dériveraient du modèle.
        def record_params(model)
          columns = model.columns_hash.except("id", "created_at", "updated_at")
          json_keys, scalar_keys = columns.keys.partition { |key| columns[key].type == :jsonb }
          array_keys, hash_keys = json_keys.partition { |key| columns[key].default.to_s.start_with?("[") }

          params.permit(
            *scalar_keys,
            *array_keys.map { |key| { key => [] } },
            *hash_keys.map { |key| { key => {} } }
          )
        end
      end
    end
  end
end
