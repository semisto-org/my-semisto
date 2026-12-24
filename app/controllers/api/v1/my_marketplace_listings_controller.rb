module Api
  module V1
    # v2 : la page d'une annonce (`/app/marketplace/:id`), et publier, corriger,
    # retirer, remettre en ligne la sienne (`/app/marketplace/new`, `/:id/edit`).
    # Jumeau de `MySemisto::MarketplaceController` (show, new/create,
    # edit/update, archive, republish), garde pour garde :
    #   · réservé aux membres de l'association (`require_asbl_member!`) ;
    #   · lire : les hubs où le membre adhère ; archivée = l'auteur seul ; retirée
    #     par la modération = l'auteur ou un modérateur de son hub (`MarketplaceListingPage`) ;
    #   · corriger : l'auteur, ou un admin du hub (le badge tient alors, et la
    #     case « jardin-forêt » ne lui est pas demandée) ;
    #   · publier, retirer, remettre en ligne : l'auteur seul ;
    #   · écrire : jamais en prise d'identité (comme la v1), et
    #     seulement depuis l'écran (`require_screen!`) : un jeton Bearer lit, il
    #     ne publie pas, comme le dit déjà l'API marketplace en lecture.
    # Les règles de l'annonce (prix, unité, lieu, stock, case « jardin-forêt »,
    # retour en relecture quand le titre ou le type change) restent celles du
    # modèle. Les photos arrivent par l'envoi direct (`POST /direct_uploads`),
    # et leur contenu est relu : une photo doit en être une.
    class MyMarketplaceListingsController < BaseController
      # v2 : ouvert à la session du portail (espace membre), voir BaseController.
      serves_member_session!

      before_action -> { require_scope!(:projecto) }
      before_action :set_page
      before_action :require_writer!, only: %i[create update archive republish]
      before_action :set_editable_listing, only: %i[edit update]
      before_action :set_own_listing, only: %i[archive republish]

      def show
        listing = @page.readable(params[:id])
        return render_error("not_found", :not_found) unless listing
        render json: { marketplace_listing_page: @page.show_json(listing) }
      end

      def new
        render json: { marketplace_listing_form: @page.form_json }
      end

      def edit
        render json: { marketplace_listing_form: @page.form_json(@listing) }
      end

      def create
        hub = @page.hubs.find { _1.id == params[:hub_id].to_i } || @page.default_hub
        listing = MarketplaceListing.new(listing_params.merge(member: @member, hub: hub, status: "published"))
        save(listing, :created, "published")
      end

      def update
        @listing.edited_by_admin = !@listing.authored_by?(@member)
        @listing.assign_attributes(listing_params)
        save(@listing, :ok, @listing.edited_by_admin ? "updated_by_admin" : "updated")
      end

      def archive
        @listing.update!(status: "archived")
        render json: { marketplace_listing: { id: @listing.id, status: @listing.status, message: I18n.t("marketplace.flash.archived") } }
      end

      def republish
        return render_error("invalid", :unprocessable_content, message: @listing.errors.full_messages.to_sentence) unless @listing.update(status: "published")
        render json: { marketplace_listing: { id: @listing.id, status: @listing.status, message: I18n.t("marketplace.flash.republished") } }
      end

      private

      def set_page
        return if performed?
        @member = current_member
        return render_error("not_a_member", :forbidden) unless @member&.asbl_member?
        @page = MarketplaceListingPage.new(@member)
      end

      def require_writer!
        return if performed?
        require_screen!
        return if performed?
        render_error("impersonation_refused", :forbidden, message: I18n.t("marketplace.impersonation_refused")) if impersonating?
      end

      def set_editable_listing
        return if performed?
        @listing = @page.editable(params[:id])
        render_error("not_found", :not_found) unless @listing
      end

      def set_own_listing
        return if performed?
        @listing = @page.own(params[:id])
        render_error("not_found", :not_found) unless @listing
      end

      # La description arrive en HTML de l'éditeur ; ActionText l'assainit.
      def listing_params = params.permit(*MarketplaceListing::EDITABLE_ATTRIBUTES)

      def save(listing, status, flash_key)
        blobs = photo_blobs
        return if performed?
        removed = []
        ActiveRecord::Base.transaction do
          removed = remove_photos(listing) if listing.persisted?
          listing.photos.attach(blobs) if blobs.any?
          raise ActiveRecord::Rollback unless listing.errors.empty? && listing.save
        end
        if listing.errors.any?
          return render_error("invalid", :unprocessable_content,
                              message: listing.errors.full_messages.to_sentence,
                              fields: listing.errors.to_hash(true).transform_keys { field_name(_1) })
        end
        # Les fichiers des photos retirées ne partent qu'une fois l'annonce enregistrée.
        removed.each(&:purge_later)
        render json: { marketplace_listing: { id: listing.id, message: I18n.t("marketplace.flash.#{flash_key}") } }, status: status
      end

      # Une photo envoyée doit être une image : on relit ses premiers octets
      # plutôt que de croire le type annoncé à la réservation, ni le nom du
      # fichier (Marcel s'y rabattrait quand les octets ne disent rien).
      def photo_blobs
        Array(params[:photos]).compact_blank.map do |signed_id|
          blob = ApiDirectUpload.blob_for!(signed_id, **upload_owner, hub: current_hub, purpose: "marketplace_photo")
          head = blob.service.download_chunk(blob.key, 0...4096)
          sniffed = Marcel::MimeType.for(StringIO.new(head))
          unless MarketplaceListing::PHOTO_TYPES.include?(sniffed)
            render_error("invalid", :unprocessable_content, message: photo_error(:not_an_image),
                                                            fields: { photos: [ photo_error(:not_an_image) ] })
            return []
          end
          blob.update!(content_type: sniffed) if blob.content_type != sniffed
          blob
        end
      rescue ApiDirectUpload::Refused => e
        render_error(e.code, :unprocessable_content)
        []
      end

      def photo_error(key)
        MarketplaceListing.new.errors.full_message(:photos, I18n.t("activerecord.errors.models.marketplace_listing.attributes.photos.#{key}"))
      end

      # Détache les photos cochées (dans la transaction) et rend leurs blobs.
      def remove_photos(listing)
        ids = Array(params[:remove_photo_ids]).compact_blank.map(&:to_i)
        return [] if ids.empty?
        attachments = listing.photos_attachments.where(id: ids).includes(:blob).to_a
        attachments.each(&:delete)
        listing.photos_attachments.reset
        attachments.map(&:blob)
      end

      # Les erreurs du modèle, nommées comme les champs du formulaire.
      def field_name(attribute)
        { price_semos_cents: :price_semos, donation_cents: :donation_euros }.fetch(attribute.to_sym, attribute.to_sym)
      end
    end
  end
end
