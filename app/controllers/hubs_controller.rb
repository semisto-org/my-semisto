class HubsController < ApplicationController
  # List the hubs the current user belongs to (hub picker).
  def index
    @hubs = Current.user.hubs.order(:name)
    # v2 (2026-12) : le choix du hub est un écran de l'app (`/app/hubs`, il pose le hub de la session et
    # relit tout). `?ancienne=1` et la prise d'identité gardent la page v1 (les bancs système la prennent comme
    # porte pour choisir leur hub). Une personne sans aucun hub garde aussi la page v1 : l'écran de l'app a besoin
    # d'un hub pour lire `me`, et la page v1 sait dire « Aucun hub ».
    return if @hubs.empty?

    redirige_ecran_du_hub_vers_react
  end

  # Switch the active hub. Only hubs the user is a member of are accepted
  # (membership lookup = isolation guard).
  def switch
    membership = Current.user.memberships.find_by(hub_id: params[:id])
    session[:hub_id] = membership.hub_id if membership
    redirect_to root_path
  end
end
