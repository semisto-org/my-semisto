# Administratio · Comptoir (8.3b) — les PRODUITS du comptoir : CRUD simple, prix TTC,
# TVA (config hub), stock. Hub-scopé, grant-gated `administratio`.
#
# 2026-11-01 (Michael) — tableau « façon Airtable » : colonnes choisies par
# personne, sans pagination, totaux en pied (stock et sa valeur). Un produit
# s'ouvre et se modifie dans le panneau latéral (Administratio::DrawerEditing) ;
# chaque cellule se corrige aussi en ligne (`champ`).
class Administratio::ProductsController < Administratio::BaseController
  include Administratio::DrawerEditing

  CHAMPS_EN_LIGNE = %w[name sku price_euros vat_rate stock_quantity stock_kind active].freeze
  MONTANT = /\A\d+([.,]\d{1,2})?\z/
  ENTIER = /\A-?\d+\z/

  before_action :set_product, only: %i[edit update destroy champ]

  def index
    # La liste est en React (`/app/administration/products`) ; le produit ouvert est un produit du hub.
    redirige_vers_react(record: current_hub.shop_products.find_by(id: params[:piece])&.id)
  end

  # « Nouveau produit » est le tiroir de la liste React (`?piece=nouveau`). Un échec de `create` rend toujours le
  # formulaire v1.
  def new
    return if !turbo_frame_request? && redirige_vers_react

    @product = current_hub.shop_products.new(vat_rate: current_hub.default_vat_rate, active: true, stock_kind: "owned")
  end

  def create
    current_hub.shop_products.create!(product_params)
    redirect_to administratio_products_path, notice: t("flash.administratio_products.created")
  rescue ActiveRecord::RecordInvalid => e
    @product = e.record
    render :new, status: :unprocessable_entity
  end

  # « Modifier » est le tiroir du produit (`?piece=`) ; le panneau (Turbo Frame) reste servi.
  def edit
    redirige_vers_react(id: @product.id) unless turbo_frame_request?
  end

  def update
    @product.update!(product_params)
    return render_drawer_saved(@product, "administratio/products/edit") if drawer_request?
    redirect_to administratio_products_path, notice: t("flash.administratio_products.updated")
  rescue ActiveRecord::RecordInvalid => e
    @product = e.record
    render :edit, status: :unprocessable_entity
  end

  # Une cellule du tableau : le nom, la référence, le prix TTC, le taux, le stock,
  # son type ou l'état actif. Mêmes validations que le formulaire.
  def champ
    field = params[:field].to_s
    return head :unprocessable_entity unless CHAMPS_EN_LIGNE.include?(field)
    brut = params[:value].to_s.strip
    message = case field
    when "price_euros" then t("administratio.liste.en_ligne.montant_invalide") unless brut.gsub(/[[:space:]€]/, "").match?(MONTANT)
    when "stock_quantity" then t("administratio.products.tableau.entier_invalide") unless brut.gsub(/[[:space:]]/, "").match?(ENTIER)
    end
    if message.nil?
      valeur = case field
      when "price_euros" then brut.gsub(/[[:space:]€]/, "")
      when "stock_quantity" then brut.gsub(/[[:space:]]/, "")
      when "active" then brut == "true"
      else brut
      end
      unless @product.update(field => valeur)
        attribut = field == "price_euros" ? :price_cents : field.to_sym
        message = @product.errors.messages_for(attribut).to_sentence.presence || @product.errors.full_messages.to_sentence
        @product.reload
      end
    end
    erreur = ({ field: field, message: "#{t("administratio.products.tableau.colonnes.#{field}")} : #{message}", valeur: params[:value] } if message)
    flux = [ turbo_stream.replace(helpers.dom_id(@product, :rangee), partial: "rangee",
                                  locals: { product: @product, courante: params[:courante].present?, enregistre: (field unless erreur), erreur: erreur }) ]
    flux << turbo_stream.update("liste-annonce", t("administratio.liste.en_ligne.enregistre")) unless erreur
    render turbo_stream: flux, status: (erreur ? :unprocessable_entity : :ok)
  end

  def destroy
    @product.destroy!
    redirect_to administratio_products_path, notice: t("flash.administratio_products.deleted")
  rescue ActiveRecord::InvalidForeignKey, ActiveRecord::RecordNotDestroyed
    redirect_to administratio_products_path, alert: t("flash.administratio_products.blocked")
  end

  private

  def set_product
    @product = current_hub.shop_products.find(params[:id])
  end

  def rangee_locals(product) = { product: product }

  def product_params
    params.require(:shop_product).permit(:name, :sku, :description, :price_euros, :vat_rate, :stock_quantity, :stock_kind, :active)
  end
end
