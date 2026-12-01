# v2 — sert l'app React (frontend/, construite dans public/app) sous /app.
# Son HTML vit HORS de public/ (build/spa/spa.html) : tout ce qui est dans
# public/ est servi sans connexion par le serveur de fichiers de Rails.
#
# Toutes les adresses /app/* rendent le même HTML : c'est React Router qui lit
# le chemin. Le HTML passe par la connexion (concern Authentication) : sans
# session, on arrive sur l'écran de connexion, qui ramène ici ensuite. Les
# fichiers construits (JS, CSS, polices) sont publics, ils ne portent aucune
# donnée ; les données ne sortent que par /api/v1, derrière la session.
class SpaController < ApplicationController
  class_attribute :html_path, default: Rails.root.join("build/spa/spa.html")

  def show
    if html_path.exist?
      response.headers["Cache-Control"] = "no-cache"
      render html: html_path.read.html_safe, layout: false
    else
      render plain: "L'app web n'est pas construite : lance `npm run build` dans frontend/.", status: :service_unavailable
    end
  end
end
