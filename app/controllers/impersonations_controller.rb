# ISC-240 (#131) — SORTIE d'impersonation, au niveau racine (hors garde /network).
#
# Le bandeau permanent poste ici (DELETE /impersonation) : la sortie doit être
# joignable depuis N'IMPORTE QUELLE page pendant l'impersonation, y compris
# par l'utilisateur impersoné (qui n'est pas superadmin). D'où un contrôleur
# racine gouverné par la seule authentification, jamais par la garde superadmin.
class ImpersonationsController < ApplicationController
  # Termine l'impersonation courante et revient à la session superadmin.
  def destroy
    if impersonating?
      target_name = Current.impersonation.target_user.display_name
      if stop_impersonation!
        redirect_to network_impersonations_path, notice: t("network.impersonation.ended", name: target_name)
      else
        # Session superadmin d'origine introuvable : on a nettoyé et déconnecté.
        redirect_to new_session_path, notice: t("network.impersonation.ended_logged_out")
      end
    else
      redirect_to root_path
    end
  end

  # ISC-1364 (#1321) — REPLIER / DÉPLIER le bandeau.
  #
  # Michael, 2026-09-19 : « on pourrait permettre de masquer le bandeau et on
  # n'aurait plus qu'un élément léger en bordure de page qui rouvre le bandeau
  # complet au clic. » Le besoin d'ISC-239 reste entier — on ne doit jamais
  # oublier qu'on agit au nom d'un autre — ce qui tombe, c'est qu'il faille
  # 40 px de hauteur pour le dire : repliée, la languette est `fixed`, donc elle
  # ne prend AUCUNE hauteur dans le flux et l'éditeur garde son dernier pixel.
  #
  # La bascule est un PATCH idempotent en session, pas un toggle JS : la page
  # suivante arrive déjà dans le bon état (cf. `impersonation_banner_collapsed?`).
  # `format.turbo_stream` AVANT `format.html` — Turbo double sinon la visite du
  # `button_to` et brûle le flash.
  def banner
    if impersonating?
      session[:impersonation_banner_collapsed] = !session[:impersonation_banner_collapsed].present?
    end

    respond_to do |format|
      format.turbo_stream do
        render turbo_stream: turbo_stream.replace("impersonation-banner",
                                                  partial: "shared/impersonation_banner")
      end
      format.html { redirect_back fallback_location: root_path }
    end
  end
end
