# 2026-11-01 (Michael) : les colonnes des tableaux Recettes et Dépenses se
# masquent et se réordonnent, et le choix est retenu par personne
# (`Administratio::TableColumns`).
#
#   PATCH  /administratio/table-columns/:table   order[], hidden[]
#   DELETE /administratio/table-columns/:table   retour aux colonnes par défaut
#
# Le menu « Colonnes » applique le geste à l'écran tout de suite et l'envoie
# ici en arrière-plan (204). Sans JavaScript, le formulaire revient à la liste.
class Administratio::TableColumnsController < Administratio::BaseController
  before_action :set_table

  def update
    order = Array(params[:order]).map(&:to_s)
    # Le menu sans JavaScript envoie les cases COCHÉES (`visible[]`) ; le geste
    # en JavaScript, les masquées (`hidden[]`).
    hidden = params.key?(:visible) ? order - Array(params[:visible]).map(&:to_s) : Array(params[:hidden])
    Administratio::TableColumns.save!(Current.user, @table, order: order, hidden: hidden)
    respond_to do |format|
      format.json { head :no_content }
      format.any { redirect_to return_to }
    end
  end

  def destroy
    Administratio::TableColumns.reset!(Current.user, @table)
    respond_to do |format|
      format.json { head :no_content }
      format.any { redirect_to return_to }
    end
  end

  private

  def set_table
    @table = params[:table].to_s
    head :not_found unless Administratio::TableColumns::TABLES.key?(@table)
  end

  def return_to
    case @table
    when "expenses" then administratio_expenses_path
    when "transactions" then administratio_transactions_path
    when "suppliers" then administratio_suppliers_path
    when "sales_invoices" then administratio_sales_invoices_path
    when "mileage_claims" then administratio_mileage_claims_path
    when "sales" then administratio_sales_path
    when "products" then administratio_products_path
    when "subsidies" then administratio_subsidies_path
    when "members" then administratio_members_path
    when "volunteers" then administratio_volunteers_path
    else administratio_revenues_path
    end
  end
end
