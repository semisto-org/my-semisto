# ISC-239/240 (#131) — point d'entrée superadmin de l'impersonation, dans /network.
#
# Hérite de InterfaceController (interface_key = "network") : la garde superadmin
# est donc appliquée à `index` et `create`. Un non-superadmin ne peut JAMAIS
# atteindre ces actions (test négatif). La SORTIE, elle, vit hors de cette garde
# (ImpersonationsController racine) pour rester joignable par l'utilisateur
# impersoné depuis n'importe quelle page.
#
# ISC-1231→1234 (#1241) — LA CIBLE N'EST PLUS UN ADMIN DE HUB, C'EST N'IMPORTE QUI.
#
# Décision de Michael du 2026-09-15 : « En tant que superadmin, je dois pouvoir
# faire une impersonation de n'importe quel utilisateur ». Le périmètre
# provisoire de #130 (« jamais un simple membre ») est RENVERSÉ : la personne qui
# signale un problème est presque toujours un membre ordinaire, et c'est
# précisément son écran qu'on a besoin de voir. Le garde « admin du hub »
# disparaît ; trois refus subsistent, et ils sont chacun prouvés par un test :
# pas soi-même, pas un compte non humain (Nova, comptes IA — un chatbot n'est
# même pas un `User`), pas de cible sans adhésion dans le hub choisi. Le
# quatrième, l'empilement (#892), vit dans le concern `Authentication` parce que
# c'est le seul passage obligé.
class Network::ImpersonationsController < InterfaceController
  self.interface_key = "network"

  # v2 : le journal et la recherche vivent dans l'app React
  # (`/app/network/impersonations`, API `Api::V1::Network::ImpersonationsController`).
  # La garde superadmin d'`InterfaceController` passe AVANT : un non-superadmin
  # est toujours renvoyé à la racine, seul un superadmin est redirigé.
  def index
    q = params[:q].to_s.strip
    redirect_to q.present? ? "/app/network/impersonations?#{{ q: q }.to_query}" : "/app/network/impersonations"
  end

  # Démarre l'impersonation d'un utilisateur dans un hub où il a une adhésion.
  def create
    target = User.find(params[:user_id])
    hub = Hub.find(params[:hub_id])

    # Les trois refus (soi-même, compte non humain, sans adhésion dans ce hub)
    # sont écrits une fois, sur le modèle : l'API de l'app passe par le même.
    if (refusal = ImpersonationSession.refusal(superadmin: Current.user, target: target, hub: hub))
      redirect_to network_impersonations_path, alert: t("network.impersonation.#{refusal}") and return
    end

    # #892 — refus explicite plutôt qu'une trace : le concern lève, on le traduit.
    imp = begin
      start_impersonation!(target, hub)
    rescue Authentication::StackedImpersonation
      redirect_to root_path, alert: t("network.impersonation.already_impersonating") and return
    end
    redirect_to "/app", notice: t("network.impersonation.started", name: imp.target_user.display_name)
  end
end
