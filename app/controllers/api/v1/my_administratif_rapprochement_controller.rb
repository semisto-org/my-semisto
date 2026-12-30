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
    class MyAdministratifRapprochementController < Administratio::BaseController
      include ::Administratio::EcranV2

      def show
        render json: { administratif_rapprochement: cadre(structure_demandee, exercice_demande) }
      end
    end
  end
end
