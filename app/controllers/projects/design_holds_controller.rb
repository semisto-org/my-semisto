module Projects
  # #1061 (ISC-957) — METTRE UN CHANTIER EN VEILLE, ET LE RÉVEILLER.
  #
  # La veille est un drapeau à côté de la phase : le geste ne touche JAMAIS
  # `design_phase`. Le projet garde l'étape où il s'est arrêté et repart
  # exactement de là — c'est toute la décision de Michael, et c'est la raison
  # pour laquelle ce contrôleur n'écrit que deux colonnes.
  #
  # GARDE — `ensure_coordination_editor!`, la même que le passage de phase.
  # « La mise en veille est un geste de réunion » (Michael, 2026-09-02) : elle se
  # pose depuis la liste « Projets », l'écran qu'on ouvre en réunion
  # opérationnelle et où, depuis #1059, un coordinateur voit trente-sept
  # chantiers dont il n'est membre d'aucun. Exiger l'appartenance rendrait le
  # bouton mort sur presque chaque ligne — c'est-à-dire sur l'écran entier.
  # C'est une extension assumée d'ISC-950 (« deux gestes de coordination ») aux
  # décisions de CYCLE DE VIE, pas à l'écriture du chantier : la veille est la
  # sœur du passage de phase, pas celle du tracé sur le canvas.
  class DesignHoldsController < DesignBaseController
    def create
      return unless ensure_coordination_editor!(@design.id)

      @design.put_design_on_hold!(reason: params.dig(:project, :design_on_hold_reason),
                                  since: params.dig(:project, :design_on_hold_since).presence || Date.current)
      redirect_to return_location(@design), notice: t("conceptio.hold.done"), status: :see_other
    end

    def destroy
      return unless ensure_coordination_editor!(@design.id)

      @design.wake_design!
      redirect_to return_location(@design), notice: t("conceptio.hold.woken"), status: :see_other
    end
  end
end
