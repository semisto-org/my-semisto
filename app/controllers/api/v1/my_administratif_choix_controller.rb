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

      # v1 : « créer un fournisseur à la volée » depuis le formulaire (#390,
      # `Administratio::ContactSearchesController#create`) : une saisie libre
      # désigne une organisation du hub courant, éditable ensuite dans Contacto.
      def creer_contact
        libelle = params[:label].to_s.squish
        return render json: { error: { code: "invalid", messages: [ "Le nom est obligatoire." ] } }, status: :unprocessable_entity if libelle.blank?

        contact = current_hub.contacts.create!(kind: "organisation", organisation_name: libelle.first(200))
        render json: { contact: { cle: contact.id.to_s, libelle: contact.display_name.to_s } }, status: :created
      end

      def projets
        ventiles = params[:ventiles].presence_in(::Administratio::ChoixCherches::VENTILATIONS.keys)
        render json: { groupes: ::Administratio::ChoixCherches.projets(current_hub, params[:q], ventiles: ventiles) }
      end
    end
  end
end
