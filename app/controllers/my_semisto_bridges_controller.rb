# Refonte, étape 2 (Michael, 2026-10-15) — LA CONNEXION UNIQUE.
#
# Une personne connectée à Terranova entre dans My Semisto sans se reconnecter :
# son `User` porte déjà son `Member` (ISC-208). Le pont hérite de
# l'ApplicationController, donc de TOUTE l'authentification de l'app (session,
# prise d'identité) : c'est elle qui décide qui l'on est, jamais le portail.
# Le portail, lui, reste sur sa propre session (cookie dédié) — le pont se
# contente de l'ouvrir.
#
# Une prise d'identité dans l'app reste une prise d'identité dans le portail :
# elle ne marque pas de visite (#1179) et passe le gate comme celle de l'annuaire.
class MySemistoBridgesController < ApplicationController
  include MySemistoRouting
  include MySemistoSessionCookies

  skip_before_action :set_current_hub

  def show
    member = Current.user&.member
    unless member && (impersonating? || member.portal_reachable?)
      return redirect_to root_path, alert: t("my_semisto.bridge.not_reachable")
    end

    sign_in_member(member, impersonation: impersonating?)
    redirect_to retour_sur
  end

  private

  # Même garde anti open-redirect que la connexion du portail (ISC-210.7) :
  # un chemin du portail, jamais un hôte externe.
  def retour_sur
    raw = params[:retour].to_s
    portail = my_semisto_path("/")
    return portail unless raw == "/my" || (raw.start_with?("/my/", "/my?") && !raw.include?(".."))

    raw
  end
end
