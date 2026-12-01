# Phase 6.1 — la racine de Contacto atterrit directement sur la liste des contacts
# (le vrai contenu de la lentille CRM), comme /network atterrit sur les hubs. Plus
# de squelette « Bientôt disponible ». La garde de grant héritée d'InterfaceController
# s'applique AVANT le redirect (sans grant contacto → refus vers la racine).
class Contacto::HomeController < InterfaceController
  self.interface_key = "contacto"

  def index
    redirect_to contacto_contacts_path
  end
end
