# La racine de Contacto atterrit sur la liste des contacts, refaite en React (v2,
# `/app/contacts`). La garde de grant héritée d'InterfaceController s'applique
# AVANT le redirect (sans grant contacto, refus vers la racine). L'écran v1
# `/contacto/contacts` reste en place (fiche, formulaires, doublons, fusion).
class Contacto::HomeController < InterfaceController
  self.interface_key = "contacto"

  def index
    redirect_to "/app/contacts"
  end
end
