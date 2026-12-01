# L'accueil d'Academio. L'écran « Aujourd'hui » (2026-10-15) a été retiré le
# 2026-10-28 (Michael) : la lentille s'ouvre sur « Activités », là où l'on vient
# voir les sessions. La racine reste, pour les liens et la barre latérale.
class Academio::HomeController < InterfaceController
  self.interface_key = "academio"

  def index
    redirect_to academio_activities_path
  end
end
