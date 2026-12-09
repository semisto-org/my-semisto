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
      render html: avec_flash(html_path.read).html_safe, layout: false
    else
      render plain: "L'app web n'est pas construite : lance `npm run build` dans frontend/.", status: :service_unavailable
    end
  end

  private

  # Le message qu'un geste serveur laisse à la page suivante (le flash de la v1,
  # par exemple « Tu as repris ton identité… » après une prise d'identité),
  # quand cette page est une page de l'app : React le lit une fois, l'affiche
  # et l'annonce (`MessageDeNavigation`). Lire le flash ici le consomme, comme
  # le ferait une page v1.
  def avec_flash(html)
    metas = { "flash-notice" => flash[:notice].presence, "flash-alert" => flash[:alert].presence }
                .select { |_nom, texte| texte.is_a?(String) }
    return html if metas.empty?
    # La forme bloc : en chaîne, le remplacement de `sub` lirait les barres
    # obliques inverses comme des références arrière, et un nom les porterait dans la page.
    balises = metas.map { |nom, texte| %(<meta name="#{nom}" content="#{ERB::Util.html_escape(texte)}">) }.join
    html.sub("</head>") { "#{balises}</head>" }
  end
end
