module MySemisto
  # P.2 — panier SERVEUR (jamais localStorage) + checkout.
  #   show     → page panier : lignes, quantités +/−, total, puis formulaire de
  #              commande (point de retrait, coordonnées, date souhaitée, notes).
  #   add      → depuis carte/fiche : ajoute un lot → Turbo Stream (badge nav +
  #              confirmation inline discrète), ou redirect en fallback non-Turbo.
  #   update   → quantité d'une ligne (1–200, capée au stock platform).
  #   remove   → retire une ligne.
  #   checkout → crée le Nursery::Order (via NurseryCheckout), envoie les 2 emails,
  #              vide le panier ; 422 + messages FR si validations en échec.
  class NurseryCartController < BaseController
    before_action :require_asbl_member!
    before_action :load_cart

    def show
      @pickup_points = MySemisto::NurseryCheckout.pickup_points
    end

    def add
      # Réseau Semisto : SEULS les lots au catalogue membre (sites `semisto`) sont
      # ajoutables — un lot partenaire (ou hors statut) → 404. La garde dure est au
      # modèle (Nursery::CartItem) ; on borne ici la même définition pour l'UX.
      batch = Nursery::StockBatch.in_member_catalog.find_by(id: params[:stock_batch_id])
      return head(:not_found) if batch.nil?

      @item = @cart.add(batch, [ params.fetch(:quantity, 1).to_i, 1 ].max)
      respond_to do |format|
        format.turbo_stream
        format.html { redirect_back fallback_location: my_semisto_nursery_path, notice: t("my_semisto.nursery.cart.added") }
      end
    end

    # Stepper du CATALOGUE / de la FICHE : fixe la quantité d'un lot au panier (0 =
    # retirer) SANS quitter la liste. Turbo Stream : rafraîchit le stepper (quantité
    # capée), la barre panier sticky et les badges de nav ; fallback HTML sinon.
    def set
      @batch = Nursery::StockBatch.in_member_catalog.find_by(id: params[:stock_batch_id])
      return head(:not_found) if @batch.nil?

      @previous = @cart.quantity_for(@batch.id) # avant : pilote la stratégie de stream
      @item = @cart.set(@batch, params[:quantity])
      @quantity = @item.quantity.to_i
      respond_to do |format|
        format.turbo_stream
        format.html { redirect_back fallback_location: my_semisto_nursery_path }
      end
    end

    def update
      item = @cart.cart_items.find(params[:id])
      item.update(quantity: params[:quantity].to_i)
      redirect_to my_semisto_nursery_cart_path
    end

    def remove
      @cart.cart_items.find(params[:id]).destroy
      redirect_to my_semisto_nursery_cart_path, notice: t("my_semisto.nursery.cart.removed")
    end

    def checkout
      result = MySemisto::NurseryCheckout.new(member: current_member, cart: @cart, params: checkout_params).call
      if result.success?
        redirect_to my_semisto_nursery_order_path(result.order), notice: t("my_semisto.nursery.checkout.placed")
      else
        @pickup_points = MySemisto::NurseryCheckout.pickup_points
        flash.now[:alert] = result.errors.to_sentence
        render :show, status: :unprocessable_entity
      end
    end

    private

    def load_cart
      @cart = Nursery::Cart.for(current_member)
    end

    def checkout_params
      params.permit(:customer_name, :customer_email, :customer_phone,
                    :pickup_site_id, :desired_pickup_on, :notes)
    end
  end
end
