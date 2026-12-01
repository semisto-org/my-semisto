module Api
  module V1
    module Academio
      # ISC-436 — la lentille la plus riche de l'app gagne sa surface API.
      # Tout passe par le grant `academio` (jeton ∩ droits réels, ISC-372).
      class BaseController < Api::V1::BaseController
        before_action { require_scope!(:academio) }

        private

        # La même définition qu'à l'écran : projets academy accessibles, actifs,
        # hors gabarits.
        def hub_academy_projects
          accessible_projects.active.where(kind: "academy", is_template: false)
        end

        # Un participant du hub, joint par son recording (le hub-scope de la spine).
        # Les participants des projets qu'on peut ouvrir et modifier — pas tout le
        # hub : une session Academy est fermée aux non-invités.
        def hub_participants
          Participant.joins(:recording).where(recordings: { bucket_id: accessible_projects.select(:id) })
        end
      end
    end
  end
end
