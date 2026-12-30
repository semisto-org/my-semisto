# Administratio — la racine de la lentille finances atterrit sur la VUE D'ENSEMBLE
# (les KPIs qui relient caisse, dépenses et recettes), refaite en React (v2).
class Administratio::HomeController < Administratio::BaseController
  def index
    redirect_to "/app/administration"
  end
end
