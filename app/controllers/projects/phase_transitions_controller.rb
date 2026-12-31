module Projects
  # 7b.4-V1 T5 (ISC-505, D1/D2/D3) — le passage de phase d'un design : un geste
  # explicite depuis la page de l'outil « Conception » (et depuis les listes de
  # la lentille, qui reviennent alors à leur liste via `return_to`).
  #
  # La transition est un recordable d'historique ; la dénormalisation suit sur la
  # spine (par construction) ; le gabarit de to-dos de la phase s'applique à
  # l'ENTRÉE, idempotent et additif.
  #
  # Epic #1014 — déplacé de `Conceptio::PhaseTransitionsController` : la garde est
  # l'appartenance au projet, plus le grant de la lentille (ISC-844).
  #
  # #1059 (ISC-950) — LE PASSAGE DE PHASE EST UN GESTE DE COORDINATION. C'est LA
  # décision qu'on prend en réunion opérationnelle en regardant Design Labs : un
  # porteur du grant fait avancer un chantier dont il n'est pas membre. Le rôle
  # Lecteur d'ISC-503, lui, refuse toujours — il a CHOISI de ne pas écrire.
  class PhaseTransitionsController < DesignBaseController
    def create
      return unless ensure_coordination_editor!(@design.id)

      to_phase = params.require(:phase_transition)[:to_phase]
      # #1170 (ISC-1072) — LA PORTE GOUVERNÉE. Depuis le 2026-09-09, écrire dans
      # un projet dont on n'est pas membre est refusé AU MODÈLE. Ce geste-ci est
      # l'exception qu'ISC-950 a explicitement ouverte trois jours plus tôt, et
      # sa règle est déjà appliquée juste au-dessus (`ensure_coordination_editor!`,
      # qui consulte `ConceptionWriteAccess`). On le déclare donc, plutôt que de
      # laisser deux décisions de Michael se contredire en silence.
      recording = ProjectWriteGuarded.action_governed_elsewhere do
        r = Recording.compose!(
          bucket: @design, creator: Current.user,
          recordable: PhaseTransition.new(from_phase: @design.design_phase.presence,
                                          to_phase: to_phase,
                                          note: params[:phase_transition][:note].presence),
          title: nil
        )
        r.record_event!(actor: Current.user, action: "created")
        @design.apply_design_phase_template!(to_phase, creator: Current.user)
        r
      end
      redirect_to return_location(@design), notice: t("conceptio.lifecycle.moved", phase: Project.design_phase_label(to_phase))
    rescue ActiveRecord::RecordInvalid
      redirect_to return_location(@design), alert: t("conceptio.lifecycle.invalid")
    end
  end
end
