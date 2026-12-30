# Administratio · Comptoir (8.3b) — les VENTES au comptoir : saisie rapide (produits +
# quantités → total live → valider), liste, fiche et CORRECTION (2026-10-21). Une
# vente validée génère sa/ses recette(s) et le mouvement de caisse (si espèces) via
# le modèle ; corrigée, elle les met à jour. Hub-scopé, grant-gated.
#
# 2026-11-01 (Michael) — tableau « façon Airtable » : colonnes choisies par
# personne, sans pagination, total en pied. Une vente s'ouvre dans le panneau
# latéral et s'y corrige (Administratio::DrawerEditing) ; la date, le moyen de
# paiement et la note se corrigent aussi depuis leur cellule (`champ`).
class Administratio::SalesController < Administratio::BaseController
  include Administratio::DrawerEditing

  CHAMPS_EN_LIGNE = %w[sold_at payment_method note].freeze

  before_action :set_products, only: %i[new create edit update]
  before_action :set_sale, only: %i[show edit update destroy champ]
  before_action :set_contacts, only: %i[new create edit update]

  def index
    # La liste est en React (`/app/administration/sales`) : l'exercice est retenu par la
    # session (concern `Exercice`), la vente ouverte est une vente du hub.
    redirige_vers_react(record: current_hub.shop_sales.find_by(id: params[:piece])&.id)
  end

  # La date, le moyen de paiement ou la note, depuis sa cellule. Mêmes règles que
  # la correction : la recette et la caisse suivent (`resync!`), un exercice
  # clôturé fige la vente.
  def champ
    field = params[:field].to_s
    return head :unprocessable_entity unless CHAMPS_EN_LIGNE.include?(field)
    message = locked_message if @sale.fiscal_locked?
    message ||= t("administratio.sales.tableau.note_fiche") if field == "note" && @sale.note.to_s.include?("\n")
    if message.nil?
      valeur = params[:value].to_s.strip
      valeur = (valeur.presence && Date.iso8601(valeur) rescue :invalide) if field == "sold_at"
      if valeur == :invalide || !@sale.update(field => valeur)
        detail = valeur == :invalide ? t("errors.messages.invalid") : @sale.errors.messages_for(field.to_sym).to_sentence.presence || @sale.errors.full_messages.to_sentence
        message = "#{t("administratio.sales.tableau.colonnes.#{field}")} : #{detail}"
        @sale.reload
      end
    end
    erreur = ({ field: field, message: message, valeur: params[:value] } if message)
    flux = [ turbo_stream.replace(helpers.dom_id(@sale, :rangee), partial: "rangee",
                                  locals: { sale: @sale, courante: params[:courante].present?, enregistre: (field unless erreur), erreur: erreur }) ]
    flux << turbo_stream.update("liste-annonce", t("administratio.liste.en_ligne.enregistre")) unless erreur
    render turbo_stream: flux, status: (erreur ? :unprocessable_entity : :ok)
  end

  # La fiche d'une vente est le tiroir React (`/app/administration/sales?record=`) ; le
  # panneau (Turbo Frame) reste servi.
  def show
    return redirige_vers_react(id: @sale.id) unless turbo_frame_request?
    load_revenues
  end

  # « Nouvelle vente » est le tiroir de la liste React (`?piece=nouvelle`). Un échec de `create` rend toujours le
  # formulaire v1.
  def new
    return if !turbo_frame_request? && redirige_vers_react

    @sale = current_hub.shop_sales.new(sold_at: Date.current, payment_method: "cash")
  end

  def create
    current_hub.shop_sales.create!(sale_params)
    redirect_to administratio_sales_path, notice: t("flash.administratio_sales.created")
  rescue ActiveRecord::RecordInvalid => e
    @sale = e.record
    render :new, status: :unprocessable_entity
  end

  # « Corriger » est le tiroir en mode `modifier`. Une vente d'un exercice clôturé n'a pas de formulaire : la
  # fiche (elle aussi au tiroir) dit pourquoi.
  def edit
    return redirect_to(administratio_sale_path(@sale), alert: locked_message) if @sale.fiscal_locked?

    redirige_vers_react(id: @sale.id) unless turbo_frame_request?
  end

  def update
    if @sale.update(sale_update_params)
      if drawer_request?
        load_revenues
        return render_drawer_saved(@sale, "administratio/sales/show")
      end
      redirect_to administratio_sale_path(@sale), notice: t("flash.administratio_sales.updated")
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    if @sale.destroy
      redirect_to administratio_sales_path, notice: t("flash.administratio_sales.deleted")
    else
      redirect_to administratio_sale_path(@sale), alert: @sale.errors.full_messages.to_sentence
    end
  end

  private

  def set_sale
    @sale = current_hub.shop_sales.find(params[:id])
  end

  def load_revenues
    @revenues = @sale.revenues.includes(:reconciled_transactions).order(:id)
  end

  def rangee_locals(sale) = { sale: sale }

  def set_products
    @products = current_hub.shop_products.active.ordered
  end

  def set_contacts
    @contacts = current_hub.contacts.order(:organisation_name, :last_name, :first_name)
  end

  def locked_message
    year = @sale.closed_fiscal_year
    t("activerecord.errors.messages.fiscal_year_closed", label: year.label, structure: year.structure.name)
  end

  def sale_params
    without_label_if_contact(params.require(:sale).permit(
      :sold_at, :payment_method, :customer_label, :contact_id, :note,
      items_attributes: %i[shop_product_id quantity]
    ))
  end

  # La correction touche aussi le libellé, le prix TTC et le taux de chaque ligne,
  # et retire des lignes.
  def sale_update_params
    without_label_if_contact(params.require(:sale).permit(
      :sold_at, :payment_method, :customer_label, :contact_id, :note,
      items_attributes: %i[id shop_product_id product_name quantity unit_price_euros vat_rate _destroy]
    ))
  end

  # L'acheteur est l'un OU l'autre : « vente comptoir » (un nom en texte, au plus)
  # ou un contact. Le choix (`buyer`) efface l'autre champ ; sans choix, un
  # contact présent l'emporte sur le nom.
  def without_label_if_contact(permitted)
    if params[:buyer] == "comptoir"
      permitted[:contact_id] = nil
    elsif params[:buyer] == "contact" || permitted[:contact_id].present?
      permitted[:customer_label] = nil
    end
    permitted
  end
end
