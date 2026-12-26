# v2 — sert l'app React (frontend/, construite dans public/app) sous /app.
# Son HTML vit HORS de public/ (build/spa/spa.html) : tout ce qui est dans
# public/ est servi sans connexion par le serveur de fichiers de Rails.
#
# Toutes les adresses /app/* rendent le même HTML : c'est React Router qui lit
# le chemin. Le HTML passe par la connexion (concern Authentication) : sans
# session, on arrive sur l'écran de connexion, qui ramène ici ensuite. Les
# fichiers construits (JS, CSS, polices) sont publics, ils ne portent aucune
# donnée ; les données ne sortent que par /api/v1, derrière la session.
#
# v2 : LA SESSION DU PORTAIL ENTRE AUSSI. Une personne arrivée par le lien
# magique de My Semisto (cookie `my_semisto_session`, parfois sans `User`) ouvre
# l'app « membre seulement » : sans session d'équipe valide, elle ne reçoit le
# HTML que pour l'accueil unique et la profondeur membre (`MemberApiToken::ECRANS`),
# et toute autre adresse la ramène à `/app`. Ce n'est qu'un confort : la
# frontière est dans l'API (`member_session_only`), pas dans ce HTML.
class SpaController < ApplicationController
  class_attribute :html_path, default: Rails.root.join("build/spa/spa.html")

  # The version of the deployed frontend: a digest of the built HTML, which names
  # its JS and CSS by content hash. It changes when the screens change, not on a
  # deploy that only touches the server. Nil when the app is not built. The page
  # carries the one it was opened with (`app-version`), and /api/v1/health gives
  # the deployed one: when they differ, React offers to reload (`UpdateNotice`).
  def self.build_version
    Digest::SHA256.file(html_path).hexdigest.first(12) if html_path.exist?
  end

  # Le portail est lu à la place de la session d'équipe, jamais en plus d'elle.
  skip_before_action :require_authentication
  before_action :require_spa_session

  def show
    if html_path.exist?
      response.headers["Cache-Control"] = "no-cache"
      render html: avec_metas(html_path.read).html_safe, layout: false
    else
      render plain: "L'app web n'est pas construite : lance `npm run build` dans frontend/.", status: :service_unavailable
    end
  end

  private

  def require_spa_session
    portail = MemberApiToken.from_cookies(cookies)
    # Une prise d'identité du portail passe avant la session d'équipe de l'admin :
    # l'app s'ouvre sur l'espace de la personne, en lecture seule, jamais sur le sien.
    # Sauf pendant une prise d'identité d'équipe : sa session est déjà celle de la personne.
    prise_du_portail = portail&.impersonation? && cookies.signed[:impersonation_id].blank?
    return if !prise_du_portail && resume_session
    return request_authentication unless portail

    # React lit ce marqueur AVANT de connaître la personne : il choisit la
    # barre (membre ou équipe) sans afficher une seconde les menus d'équipe.
    @session_membre_seule = true
    return if MemberApiToken.ecran?(request.path)

    redirect_to "/app"
  end

  # Le message qu'un geste serveur laisse à la page suivante (le flash de la v1,
  # par exemple « Tu as repris ton identité… » après une prise d'identité),
  # quand cette page est une page de l'app : React le lit une fois, l'affiche
  # et l'annonce (`MessageDeNavigation`). Lire le flash ici le consomme, comme
  # le ferait une page v1.
  def avec_metas(html)
    deplacement = flash[:task_moved]
    deplacement = nil unless deplacement.is_a?(Hash) && deplacement["text"].is_a?(String)
    # Le compte rendu d'un geste de « Mes tâches » (déplacer une tâche, ranger un rappel : `flash[:task_moved]`,
    # un Hash que la v1 rend dans sa page) passe par les mêmes deux messages : l'écran React ne le perd pas.
    notice = flash[:notice].presence || (deplacement["text"].presence if deplacement && !deplacement["refused"])
    alerte = flash[:alert].presence || (deplacement["text"].presence if deplacement && deplacement["refused"])
    metas = { "app-version" => self.class.build_version, "flash-notice" => notice, "flash-alert" => alerte,
              "session-kind" => (@session_membre_seule ? "member_only" : nil) }
                .select { |_nom, texte| texte.is_a?(String) }
    return html if metas.empty?
    # La forme bloc : en chaîne, le remplacement de `sub` lirait les barres
    # obliques inverses comme des références arrière, et un nom les porterait dans la page.
    balises = metas.map { |nom, texte| %(<meta name="#{nom}" content="#{ERB::Util.html_escape(texte)}">) }.join
    html.sub("</head>") { "#{balises}</head>" }
  end
end
