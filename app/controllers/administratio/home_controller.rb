# Administratio — la racine de la lentille finances atterrit sur la VUE D'ENSEMBLE
# (les KPIs qui relient caisse, dépenses et recettes).
class Administratio::HomeController < Administratio::BaseController
  def index
    redirect_to administratio_overview_path
  end
end
