# ISC-1164 (#1184) — LE TABLEAU DE BORD DES BÂTISSEURS.
#
# Le SEUL écran de la lentille fermé en lecture : les délais de réponse et les
# demandes sans réponse sont un miroir du travail de l'équipe, pas une
# information pour qui a déposé un bug. Tout le reste du Builder est ouvert.
#
# Le contrôleur ne calcule rien — `BuilderDashboard` s'en charge, et se teste
# sans requête HTTP.
class Builder::DashboardController < Builder::BaseController
  before_action :require_builder_grant!

  def index
    @tableau = BuilderDashboard.new(scope: demandes)
  end

  private

  def demandes
    visible_recordings.active
                      .where(recordable_type: "BuilderRequest", bucket_id: builder_project.id)
  end
end
