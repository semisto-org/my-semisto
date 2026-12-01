module PermaToolbarHelper
  # Déclare la barre permanente de l'écran (cf. shared/_perma_toolbar).
  #
  # Elle est rendue par le LAYOUT, entre l'en-tête et le contenu, pour être
  # collante et vivre hors du panneau blanc. Une vue la déclare, elle ne la
  # place pas — sinon chaque écran choisirait sa hauteur et son fond, et la
  # « barre permanente » ne serait permanente que de nom.
  #
  #   perma_toolbar crumbs: [ [ projet.name, project_path(projet) ] ],
  #                 recording: @document,
  #                 management: { url: document_url(@document) },
  #                 actions: capture { link_to "Modifier", … }
  # `management:` = écran d'ITEM (le ··· complet de la spine).
  # `link_url:`   = écran d'OUTIL (le ··· ne porte que « Copier le lien » + les
  #                 gestes propres à l'outil, passés en `menu_items:`).
  # `menu:`       = l'écran fournit son ··· déjà rendu (cas de l'événement).
  # `left:`       = remplace le fil (page d'un projet : avatars, « Inviter », santé).
  # `project:`    = #1170 — la page d'un PROJET n'a pas de `recording` ; sans lui,
  #                 la barre ne saurait pas qu'elle est en lecture seule et
  #                 continuerait d'offrir le ··· des réglages.
  # `tab_tool:`  = 2026-10-28 — l'outil d'un écran qui n'a pas de racine
  #                 (le Reporting) : l'en-tête du projet et ses onglets se posent
  #                 sous la barre. Les écrans d'outil à racine n'ont rien à
  #                 passer : la racine (`recording.tool_instance`) suffit.
  def perma_toolbar(crumbs: [], recording: nil, management: nil, actions: nil, menu: nil,
                    link_url: nil, menu_items: nil, left: nil, project: nil, tab_tool: nil)
    barre = render("shared/perma_toolbar",
      crumbs: crumbs, recording: recording, management: management, actions: actions,
      menu: menu, link_url: link_url, menu_items: menu_items, left: left, project: project)
    content_for :perma_toolbar, barre + project_tabs_header(tab_tool || recording&.tool_instance)
  end

  # Les onglets du projet en tête de la page d'un de ses outils. Pas sur un
  # projet Academy (une session a son propre espace, sans page de projet), ni
  # sur le Builder (sa lentille est son écran).
  def project_tabs_header(tool)
    projet = tool&.project
    return "".html_safe unless projet && !projet.academy? && !projet.builder?

    render("projects/header", project: projet, current: tool, read_only: lecture_seule?(projet))
  end

  # Le fil d'ancêtres d'un recording : projet › outil › … , comme chez eux, où la
  # carte affiche « Making a Podcast › Card Table › Episode Ideas ». Le titre de
  # la page courante n'y figure jamais — la barre sert à remonter.
  #
  # On remonte TOUTE la chaîne, pas seulement la racine : la page d'un événement
  # est un Document dont l'ancêtre utile est l'événement, pas le calendrier. Sauter
  # les intermédiaires ferait perdre le chemin du retour.
  def recording_crumbs(recording, extra: [])
    ancestors = []
    node = recording.parent
    while node
      ancestors.unshift(node)
      node = node.parent
    end
    # ISC-598 — la todolist SYSTÈME des tâches libres est cachée en tant que
    # liste : une tâche libre se lit « Projet › To-dos › tâche », comme chez
    # eux — elle n'est « dans » aucune liste.
    ancestors.reject! { |a| a.recordable_type == "Todolist" && a.recordable.loose? }
    crumbs = [ [ recording.bucket.name, project_path(recording.bucket) ] ]
    crumbs += ancestors.map { |a| [ a.title, EverythingHelper::DEEP_LINKED_TYPES[a.recordable_type] ? everything_item_path(a) : nil ] }
    crumbs + extra
  end
end
