module Conceptio
  # 2026-10-28 (Michael) — « La vue Design Lab du reporting doit être déplacée
  # dans le Design Labs Dashboard. » L'écran qui vivait sous Finances › Design
  # Lab (ISC-1532 / ISC-1533) devient l'onglet « Reporting » de la lentille :
  # le portefeuille des projets de design, de leur devis à leur encaissement, et
  # le temps qu'ils ont demandé.
  #
  # Même calcul qu'avant (`Financio::DesignPortfolio`), sur la structure par
  # défaut du hub — celle qu'ouvrait Finances sans paramètre : les projets de
  # design sont ceux de Semisto ASBL.
  class ReportingController < BaseController
    def show
      scope = Financio::Scope.new(hub: current_hub, structure: Structure.default_for(current_hub))
      @portfolio = Financio::DesignPortfolio.new(scope)
      @reference_rate_cents = Financio::Settings.reference_hourly_rate_cents(current_hub)
    end
  end
end
