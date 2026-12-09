module Academio
  # Phase 6b.2 — reporting NON financier d'Academio (ISC-242 famille), l'onglet
  # « Remplissage ». Une lentille d'AGRÉGATION sur les activités de formation du hub :
  # elle NE crée aucun modèle et se contente d'agréger l'existant.
  #
  # Grant-gated `academio` (hérite d'InterfaceController) + isolation hub stricte :
  # toutes les agrégations partent de `accessible_projects` (les activités du hub).
  #
  # Le calcul (formules documentées) vit dans `Academio::Remplissage`, que lit aussi
  # l'API v2 (`GET /api/v1/my/academy/reporting/remplissage`) : un seul calcul, un
  # seul taux par activité. Le financier est HORS PÉRIMÈTRE : il vit dans Argent
  # (`Academio::FinancesController`).
  class ReportingController < InterfaceController
    self.interface_key = "academio"

    def show
      return redirige_vers_react # le Remplissage est en React (`/app/academy/reporting/remplissage`)

      remplissage = Academio::Remplissage.new(hub_academy_projects)
      @activities = remplissage.activities
      @rows = remplissage.rows
      @totals = remplissage.totals
      @groups = remplissage.groups
    end

    private

    # Les projets `kind: academy`, actifs et non-template, du hub courant (ISC-204).
    # #893 — `hors_demo` : le REPORTING exclut les activités de démonstration (une
    # démo doit se VOIR au catalogue, elle ne doit pas se COMPTER ici).
    def hub_academy_projects
      accessible_projects.active.hors_demo.where(kind: "academy", is_template: false)
    end
  end
end
