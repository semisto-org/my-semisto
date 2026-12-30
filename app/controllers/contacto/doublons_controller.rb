module Contacto
  # 2026-10-22 (Michael : « pas mal de doublons parmi les contacts ») — les
  # fiches qui décrivent probablement la même personne, groupe par groupe
  # (`ContactDoublons`), et leur fusion en un geste. Même garde que la fusion
  # unitaire (#29) : grant Contacto, contacts du hub courant seulement, et
  # `Contact#merge_into!` pour chaque fiche absorbée.
  class DoublonsController < InterfaceController
    self.interface_key = "contacto"

    def index
      redirige_vers_react # les doublons sont en React (`/app/contacts/duplicates`)
    end

    # La fiche cochée « à garder » absorbe les fiches cochées « fusionner ».
    # Tout ou rien : une fusion refusée annule le groupe entier.
    def create
      gardee = current_hub.contacts.find(params.require(:garder_id))
      absorbees = current_hub.contacts.where(id: Array(params[:absorber_ids])).where.not(id: gardee.id).to_a
      return redirect_to(contacto_doublons_path, alert: t("contacto_doublons.rien_coche")) if absorbees.empty?

      Contact.transaction_rejouable { absorbees.each { |c| gardee.reload.merge_into!(c.reload, actor: Current.user) } }
      redirect_to contacto_doublons_path(anchor: "groupes"),
                  notice: t("contacto_doublons.fusionnes", count: absorbees.size, nom: gardee.display_name)
    rescue Contact::MergeError => e
      redirect_to contacto_doublons_path, alert: e.message
    end
  end
end
