module Api
  module V1
    module HubSettings
      # Les PARAMÈTRES DU HUB par l'API — le miroir de `::HubSettings::BaseController`.
      #
      # Même garde que l'écran : ADMINS du hub courant, partout (`require_admin`
      # côté web, `require_api_admin!` ici → 403 `forbidden`). Le hub est celui
      # du jeton (ou de `X-Hub-Id`) : tout se cherche DANS `current_hub`, si bien
      # qu'un id d'un autre hub est un 404, jamais une écriture.
      #
      # Chaque contrôleur de ce namespace appelle la MÊME méthode de modèle que
      # son écran — aucune règle n'est réécrite ici, seules les réponses changent
      # (JSON au lieu d'une redirection, refus nommés au lieu d'un flash).
      class BaseController < Api::V1::BaseController
        before_action { require_scope!(:projecto) }
        before_action :require_api_admin!

        private

        def boolean(value) = ActiveModel::Type::Boolean.new.cast(value)

        # Les champs d'une ressource, envoyés À PLAT (`{ "name": … }`) ou
        # ENVELOPPÉS (`{ "group": { "name": … } }`) — les deux formes passent,
        # l'enveloppe l'emportant. On ne s'en remet pas à l'enveloppe automatique
        # de Rails (`wrap_parameters`) : elle ne prend que les COLONNES du modèle,
        # si bien qu'un champ rich text comme `body` resterait à plat et serait
        # perdu en silence.
        def attrs(key, *fields)
          a_plat = params.permit(*fields)
          enveloppe = params[key].respond_to?(:permit) ? params[key].permit(*fields) : {}
          a_plat.merge(enveloppe)
        end

        def user_json(user)
          { id: user.id, name: user.full_name, first_name: user.first_name,
            last_name: user.last_name, email: user.email_address }
        end
      end
    end
  end
end
