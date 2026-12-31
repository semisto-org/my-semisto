module Api
  module V1
    # v2 : les Produits du comptoir en React (`/app/administration/products`) :
    # la liste (tout le catalogue du hub, stock et valeur en pied), l'édition
    # d'une cellule, la création, la modification et la suppression depuis le
    # tiroir. Le jumeau de l'écran v1 `Administratio::ProductsController`.
    #
    # Même garde que la lentille v1 : le scope `administratio`
    # d'`Api::V1::Administratio::BaseController` (jeton ∩ grant réel dans ce
    # hub, relu à chaque requête). Tout se cherche dans
    # `current_hub.shop_products` : un produit d'un autre hub est un 404.
    class MyAdministratifProduitsController < Administratio::BaseController
      include ::Administratio::EcranV2

      # La liste blanche de la v1 (`ProductsController::CHAMPS_EN_LIGNE`).
      CHAMPS = %w[name sku price_euros vat_rate stock_quantity stock_kind active].freeze
      ENTIER = /\A-?\d+\z/

      def index
        view = ::Administratio::ProduitsVue.new(hub: current_hub, user: Current.user)
        render json: { administratif_produits: cadre(structure_demandee, exercice_demande).merge(view.as_json) }
      end

      def create
        product = current_hub.shop_products.new(stock_kind: "owned", active: true, vat_rate: current_hub.default_vat_rate)
        product.assign_attributes(produit_params)
        product.save!
        render json: { produit: ::Administratio::ProduitsVue.ligne(product) }, status: :created
      rescue ActiveRecord::RecordInvalid => e
        refus_produit(e.record)
      end

      def update
        product = trouver
        product.update!(produit_params)
        render json: { produit: ::Administratio::ProduitsVue.ligne(product) }
      rescue ActiveRecord::RecordInvalid => e
        refus_produit(e.record)
      end

      # Les lignes de vente gardent le nom, le prix et le taux du produit (figés à
      # la vente) et le lâchent ; un refus de la base reste un 422 `blocked`,
      # comme l'alerte de la v1.
      def destroy
        trouver.destroy!
        head :no_content
      rescue ActiveRecord::InvalidForeignKey, ActiveRecord::RecordNotDestroyed
        render_error("blocked", :unprocessable_content, messages: [ I18n.t("flash.administratio_products.blocked") ])
      end

      # UNE cellule (v1 `PATCH /administratio/products/:id/champ`) : la même liste
      # blanche, les mêmes validations que le formulaire ; un stock se tape en
      # nombre entier, un prix en montant lisible (jamais lu 0).
      def champ
        product = trouver
        field = params[:field].to_s
        return render_error("invalid", :unprocessable_content, field: field, messages: [ "Champ non modifiable" ]) unless CHAMPS.include?(field)
        value = params[:value].to_s.strip
        value = value.gsub(/[[:space:]]/, "") if field == "stock_quantity"
        if field == "stock_quantity" && !value.match?(ENTIER)
          product.errors.add(:stock_quantity, I18n.t("administratio.products.tableau.entier_invalide"))
          return refus_produit(product, field: field)
        end
        value = value == "true" if field == "active"
        product.update!(field => value)
        render json: { ligne: ::Administratio::ProduitsVue.ligne(product) }
      rescue ActiveRecord::RecordInvalid => e
        refus_produit(e.record, field: field)
      end

      private

      def trouver = current_hub.shop_products.find(params[:id])

      # Les champs du formulaire v1 (`product_params`) ; le prix en euros saisis.
      # Un stock se tape en entier : « 12,5 » est refusé, pas lu 12.
      def produit_params
        attrs = params.permit(:name, :sku, :description, :price_euros, :vat_rate, :stock_quantity, :stock_kind, :active).to_h
        attrs["stock_quantity"] = attrs["stock_quantity"].to_s.gsub(/[[:space:]]/, "") if attrs.key?("stock_quantity")
        attrs
      end

      # 422 `invalid` avec les messages, le champ fautif et son message nommé.
      def refus_produit(product, field: nil)
        fields = product.errors.to_hash.transform_keys { |k| k.to_s == "price_cents" ? "price_euros" : k.to_s }
        messages = field ? [ message(product, field) ] : product.errors.full_messages
        render_error("invalid", :unprocessable_content, messages: messages, field: field, champs: fields)
      end

      def message(product, field)
        own = product.errors.messages_for(field.to_sym) + (field == "price_euros" ? product.errors.messages_for(:price_cents) : [])
        return product.errors.full_messages.to_sentence if own.empty?
        "#{I18n.t("administratio.products.tableau.colonnes.#{field}")} : #{own.to_sentence}"
      end
    end
  end
end
