# L'icône d'un lien Google dans la Messagerie : une feuille à coin plié (un
# dossier pour un dossier), à la couleur du service et marquée de son glyphe.
# Dessinée ici plutôt que copiée des logos officiels — même choix que les
# monogrammes de `CloudLink::SERVICES` : reconnaissable, sans embarquer de
# marques déposées dans le dépôt.
module LinkPreviewsHelper
  GOOGLE_COULEURS = { "document" => "#4285f4", "tableur" => "#0f9d58", "presentation" => "#f4b400",
                      "formulaire" => "#7248b9", "dessin" => "#db4437", "fichier" => "#5f6368",
                      "dossier" => "#5f6368" }.freeze

  GOOGLE_GLYPHES = {
    "document" => '<path d="M8 12h8M8 15h8M8 18h5" stroke="#fff" stroke-width="1.4" stroke-linecap="round"/>',
    "tableur" => '<path d="M7.5 11.5h9v7h-9zM7.5 15h9M12 11.5v7" stroke="#fff" stroke-width="1.3" fill="none"/>',
    "presentation" => '<rect x="7.5" y="12" width="9" height="6" rx=".8" stroke="#fff" stroke-width="1.4" fill="none"/>',
    "formulaire" => '<path d="M10 12.5h6M10 15.5h6M10 18.5h6" stroke="#fff" stroke-width="1.3" stroke-linecap="round"/>' \
                    '<circle cx="8" cy="12.5" r=".8" fill="#fff"/><circle cx="8" cy="15.5" r=".8" fill="#fff"/><circle cx="8" cy="18.5" r=".8" fill="#fff"/>',
    "dessin" => '<path d="M8 18.5l2.5-6 3 4 1.5-2 2 4z" fill="#fff"/>',
    "fichier" => '<path d="M8 13h8M8 16h8" stroke="#fff" stroke-width="1.4" stroke-linecap="round"/>'
  }.freeze

  def google_drive_icon(genre, css: "h-10 w-10")
    couleur = GOOGLE_COULEURS.fetch(genre, GOOGLE_COULEURS["fichier"])
    forme = if genre == "dossier"
      %(<path d="M2.5 6.5a2 2 0 0 1 2-2h5l2 2.5h8a2 2 0 0 1 2 2v9.5a2 2 0 0 1-2 2h-15a2 2 0 0 1-2-2z" fill="#{couleur}"/>)
    else
      %(<path d="M6 2h8.5L20 7.5V20a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2z" fill="#{couleur}"/>) +
        %(<path d="M14.5 2v4a1.5 1.5 0 0 0 1.5 1.5h4z" fill="#fff" fill-opacity=".45"/>) + GOOGLE_GLYPHES.fetch(genre, "")
    end
    tag.svg(forme.html_safe, viewBox: "0 0 24 24", class: css, aria: { hidden: true }, data: { testid: "link-preview-google-icon", genre: genre })
  end
end
