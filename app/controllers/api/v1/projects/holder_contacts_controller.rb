module Api
  module V1
    module Projects
      # Parité interface ↔ API — CORRIGER LA FICHE DU PORTEUR depuis son projet,
      # sans le grant `contacto` (#1179, ISC-1124→1128).
      #
      # Jumeau de `Projects::HolderContactsController#update`, et il inclut le
      # MÊME concern d'écriture (`ContactAttributesWritable` : liste blanche des
      # champs, étiquettes, organisations liées) — l'API ne redéfinit ni
      # `contact_params` ni `sync_associations!`. Le contact modifiable est celui
      # du PORTEUR résolu depuis le design (`project_holders.find`), jamais un
      # `contact_id` de la requête : le porteur d'un autre projet tombe en 404.
      # Corps attendu : `contact: { first_name:, …, tag_list:, organisation_ids: [] }`.
      class HolderContactsController < DesignBaseController
        include ContactAttributesWritable

        def update
          return unless ensure_editor!

          @contact = @design.project_holders.find(params[:holder_id]).contact
          @contact.assign_attributes(contact_params)
          return render_invalid(ActiveRecord::RecordInvalid.new(@contact)) unless @contact.save

          sync_associations!(@contact)
          @contact.record_update_event!(actor: Current.user, source: "conceptio.holder")
          render_design
        end
      end
    end
  end
end
