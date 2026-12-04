# ISC-201/237 — racine de /network (superadmin). Pas de squelette « Bientôt
# disponible » : on atterrit directement sur la liste des hubs (le vrai contenu
# réseau). La garde superadmin héritée d'InterfaceController s'applique AVANT le
# redirect (un non-superadmin est renvoyé à la racine ; seul un superadmin est
# redirigé vers la table des hubs).
class Network::HomeController < InterfaceController
  self.interface_key = "network"

  def index
    redirect_to "/app/network/hubs"
  end
end
