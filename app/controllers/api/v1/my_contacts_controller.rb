module Api
  module V1
    # v2 (C1) : la liste de la lentille Contacts en React (`/app/contacts`).
    #
    #   GET /my/contacts             la liste, comme `Contacto::ContactsController#index`
    #   GET /my/contacts/export      la même liste en CSV, tout le filtre
    #
    # LA GARDE EST CELLE DE LA v1 : le scope `contacto`, croisé avec le grant
    # Contacto du hub à chaque requête. Tout se lit dans le hub courant. Une ligne
    # porte ce que l'écran v1 montre à la même personne, rien de plus
    # (`ContactsListe`) ; l'export reprend le filtre et les colonnes de la liste.
    class MyContactsController < BaseController
      before_action { require_scope!(:contacto) }

      def index
        render json: { contacts_liste: liste.as_json }
      end

      def export
        send_data liste.to_csv, filename: liste.nom_fichier, type: "text/csv; charset=utf-8", disposition: "attachment"
      end

      private

      def liste
        @liste ||= ContactsListe.new(hub: Current.hub, user: Current.user, params: params)
      end
    end
  end
end
