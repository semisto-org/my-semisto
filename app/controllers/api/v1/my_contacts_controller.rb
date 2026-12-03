module Api
  module V1
    # v2 (C1) : la liste de la lentille Contacts en React (`/app/contacts`).
    #
    #   GET /my/contacts             la liste, comme `Contacto::ContactsController#index`
    #   GET /my/contacts/export      la même liste en CSV, tout le filtre
    #   GET /my/contacts/doublons    les groupes de doublons (C3, `Contacto::DoublonsController#index`)
    #   GET /my/contacts/fusion      le choix et la comparaison (C3, `Contacto::MergesController#new`)
    #   POST /my/contacts/fusion     une fiche gardée absorbe une ou plusieurs fiches (C3)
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

      def doublons
        render json: { contacts_doublons: fusion.doublons_json }
      end

      def comparaison
        render json: { contacts_fusion: fusion.comparaison_json(contact_id: params[:contact_id].presence, q: params[:q]) }
      end

      # Définitif, et tout ou rien : la confirmation se demande à l'écran, avant
      # l'appel. Même garde que la v1 : la lentille Contacto du hub, rien de plus.
      def fusionner
        gardee, noms = fusion.fusionner!(garder_id: params.require(:garder_id), absorber_ids: params[:absorber_ids], actor: Current.user)
        render json: {
          message: I18n.t("contacto_doublons.fusionnes", count: noms.size, nom: gardee.display_name),
          absorbees: noms,
          gardee: fusion.fiche(gardee, ContactDoublons.liens_par_contact([ gardee.id ])[gardee.id])
        }
      rescue ContactsFusion::RienACocher
        render_error("nothing_to_merge", :unprocessable_content, message: I18n.t("contacts_fusion.rien_coche"))
      rescue Contact::MergeError => e
        render_error("merge_refused", :unprocessable_content, message: e.message)
      end

      private

      def fusion
        @fusion ||= ContactsFusion.new(hub: Current.hub)
      end

      def liste
        @liste ||= ContactsListe.new(hub: Current.hub, user: Current.user, params: params)
      end
    end
  end
end
