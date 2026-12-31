module Api
  module V1
    # v2 : l'écran Rapprochement d'Administratif (`/app/administration/reconciliation`).
    # La file, ses propositions notées, les vues écartés et rapprochés et la
    # recherche d'une autre pièce passent par l'API du rapprochement
    # (`Api::V1::Administratio::ReconciliationController`, A6) ; les gestes
    # (rapprocher, défaire, écarter, remettre, payer une note km, encaisser
    # une inscription) restent sous `/administratio/transactions/:id/…`. Ce
    # contrôleur ne donne que la coquille de l'écran : barre, structure et
    # exercice retenu comme en v1.
    #
    # Même garde que les autres écrans : le scope `administratio`.
    class MyAdministrationReconciliationController < Administratio::BaseController
      include ::Administratio::ScreenV2

      def show
        render json: { administration_reconciliation: framed(requested_structure, requested_fiscal_year) }
      end
    end
  end
end
