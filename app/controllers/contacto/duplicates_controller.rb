module Contacto
  # 2026-10-22 (Michael : « pas mal de doublons parmi les contacts ») — les
  # fiches qui décrivent probablement la même personne, groupe par groupe
  # (`ContactDuplicates`), et leur fusion en un geste. Même garde que la fusion
  # unitaire (#29) : grant Contacto, contacts du hub courant seulement, et
  # `Contact#merge_into!` pour chaque fiche absorbée.
  class DuplicatesController < InterfaceController
    self.interface_key = "contacto"

    def index
      redirects_to_react # les doublons sont en React (`/app/contacts/duplicates`)
    end

    # La fiche cochée « à garder » absorbe les fiches cochées « fusionner ».
    # Tout ou rien : une fusion refusée annule le groupe entier.
    def create
      kept = current_hub.contacts.find(params.require(:keep_id))
      absorbed = current_hub.contacts.where(id: Array(params[:absorbed_ids])).where.not(id: kept.id).to_a
      return redirect_to(contacto_duplicates_path, alert: t("contacto_doublons.rien_coche")) if absorbed.empty?

      Contact.replayable_transaction { absorbed.each { |c| kept.reload.merge_into!(c.reload, actor: Current.user) } }
      redirect_to contacto_duplicates_path(anchor: "groupes"),
                  notice: t("contacto_doublons.fusionnes", count: absorbed.size, name: kept.display_name)
    rescue Contact::MergeError => e
      redirect_to contacto_duplicates_path, alert: e.message
    end
  end
end
