module Api
  module V1
    module Projects
      # #1159 — LE PASSAGE DE PHASE PAR L'API, ET PAR LA MÊME PORTE QU'À L'ÉCRAN.
      #
      # `PATCH /projects/{id}` acceptait `design_phase` en attribut brut : la
      # phase changeait sans transition composée, sans note, sans événement
      # d'activité et sans gabarit de to-dos. L'historique du chantier avait donc
      # des trous, et personne ne pouvait dire d'où venait le saut. Depuis #1159
      # cette porte-là refuse (422 `use_phase_transitions`) et celle-ci fait les
      # QUATRE gestes de `Projects::PhaseTransitionsController#create`.
      class PhaseTransitionsController < DesignBaseController
        def create
          return unless ensure_coordination_editor!

          to_phase = params.require(:to_phase)
          # #1170 (ISC-1072) — porte gouvernée, comme à l'écran : ISC-950 ouvre
          # CE geste au porteur du grant `conceptio` non membre du projet, et
          # `ensure_coordination_editor!` vient de le vérifier. L'API et l'écran
          # déclarent la même exception, au même endroit de leur geste.
          ProjectWriteGuarded.action_governed_elsewhere do
            recording = Recording.compose!(
              bucket: @design, creator: Current.user,
              recordable: PhaseTransition.new(from_phase: @design.design_phase.presence,
                                              to_phase: to_phase,
                                              note: params[:note].presence),
              title: nil
            )
            recording.record_event!(actor: Current.user, action: "created")
            @design.apply_design_phase_template!(to_phase, creator: Current.user)
          end

          render_design(status: :created)
        end
      end
    end
  end
end
