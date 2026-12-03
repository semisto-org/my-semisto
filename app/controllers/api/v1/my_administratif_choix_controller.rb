module Api
  module V1
    # v2 : les listes cherchées d'Administratif (Client, Fournisseur, Projet),
    # pour les cellules, les formulaires et le filtre « Projet ventilé » des
    # Dépenses et des Recettes. Ce que l'écran proposait en entier, dans le
    # hub courant seulement, mais à la demande (`Administratio::ChoixCherches`).
    #
    # Même garde que les écrans : le scope `administratio`.
    class MyAdministratifChoixController < Administratio::BaseController
      def contacts
        render json: { contacts: ::Administratio::ChoixCherches.contacts(current_hub, params[:q]) }
      end

      def projets
        ventiles = params[:ventiles].presence_in(::Administratio::ChoixCherches::VENTILATIONS.keys)
        render json: { groupes: ::Administratio::ChoixCherches.projets(current_hub, params[:q], ventiles: ventiles) }
      end
    end
  end
end
