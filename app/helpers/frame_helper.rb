# Refonte, étape 3 — le cadre unique (voir `Cadre`). Le même partial sert dans
# l'app (layouts `application` et `interface`) et dans le portail My Semisto.
module FrameHelper
  # Les tracés Lucide des entrées. Ceux de l'espace membre sont ceux du portail.
  ICON_FRAME = MySemistoHelper::MY_SEMISTO_NAV_ICONS.merge(
    membership:    "M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2 M9 11a4 4 0 1 0 0-8 4 4 0 0 0 0 8z M16 11l2 2 4-4",
    projets:       "M20 20a2 2 0 0 0 2-2V8a2 2 0 0 0-2-2h-7.9a2 2 0 0 1-1.69-.9L9.6 3.9A2 2 0 0 0 7.93 3H4a2 2 0 0 0-2 2v13a2 2 0 0 0 2 2Z",
    messagerie:    "M7.9 20A9 9 0 1 0 4 16.1L2 22Z",
    agenda:        "M8 2v4 M16 2v4 M3 10h18 M5 4h14a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2z",
    heures:        "M12 22a10 10 0 1 0 0-20 10 10 0 0 0 0 20z M12 6v6l4 2",
    activite:      "M22 12h-4l-3 9L9 3l-3 9H2",
    playbook:      "M2 3h6a4 4 0 0 1 4 4v14a3 3 0 0 0-3-3H2z M22 3h-6a4 4 0 0 0-4 4v14a3 3 0 0 1 3-3h7z",
    academio:      MySemistoHelper::MY_SEMISTO_NAV_ICONS[:academy],
    financio:      MySemistoHelper::MY_SEMISTO_NAV_ICONS[:semos],
    administratio: "M6 22V4a2 2 0 0 1 2-2h8a2 2 0 0 1 2 2v18Z M6 12H4a2 2 0 0 0-2 2v6a2 2 0 0 0 2 2h2 M18 9h2a2 2 0 0 1 2 2v9a2 2 0 0 1-2 2h-2 M10 6h4 M10 10h4 M10 14h4 M10 18h4",
    contacto:      MySemistoHelper::MY_SEMISTO_NAV_ICONS[:directory],
    network:       "M12 22a10 10 0 1 0 0-20 10 10 0 0 0 0 20z M2 12h20 M12 2a15.3 15.3 0 0 1 4 10 15.3 15.3 0 0 1-4 10 15.3 15.3 0 0 1-4-10 15.3 15.3 0 0 1 4-10z",
    conceptio:     MySemistoHelper::MY_SEMISTO_NAV_ICONS[:design],
    planto:        MySemistoHelper::MY_SEMISTO_NAV_ICONS[:database],
    sondages:      "M9 11l3 3L22 4 M21 12v7a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h11",
    # 2026-10-28 — l'interrupteur « Membre / Hub » : une personne, une grille.
    espace_membre: "M19 21v-2a4 4 0 0 0-4-4H9a4 4 0 0 0-4 4v2 M12 11a4 4 0 1 0 0-8 4 4 0 0 0 0 8z",
    hub:           "M3 3h7v7H3z M14 3h7v7h-7z M14 14h7v7h-7z M3 14h7v7H3z",
    # 2026-10-28 — « Outils d'équipe » : une clé à molette.
    outils_equipe: "M14.7 6.3a1 1 0 0 0 0 1.4l1.6 1.6a1 1 0 0 0 1.4 0l3.77-3.77a6 6 0 0 1-7.94 7.94l-6.91 6.91a2.12 2.12 0 0 1-3-3l6.91-6.91a6 6 0 0 1 7.94-7.94l-3.76 3.76z"
  ).freeze

  # Dans le portail, la personne est le membre connecté (et son compte) ; dans
  # l'app, l'utilisateur courant. Sur l'hôte dédié My Semisto, les adresses de
  # l'app ne répondent pas : le cadre ne s'y allume jamais.
  # Rendu par le portail ? (`my_semisto_path` ne suffit pas à le dire : Rails
  # définit aussi un helper de route de ce nom, qui n'a rien à voir.)
  def frame_in_portal? = respond_to?(:current_member)

  # Sous-chemin du portail → adresse, selon l'hôte dans le portail ; dans l'app,
  # toujours sous « /my ».
  def portal_frame(sub)
    return my_semisto_path(sub) if frame_in_portal?
    "/my#{sub}".chomp("/").presence || "/my"
  end

  def user_frame
    return Current.user unless frame_in_portal?
    return nil if on_dedicated_host?
    current_member&.user
  end

  def frame_active?
    return @frame_active if defined?(@frame_active)
    @frame_active = Frame.actif?(user_frame)
  end

  # Refonte, étape 5 — l'écran courant est-il dans le cadre (tous, sauf
  # `Frame::OUTSIDE_FRAME`) ?
  # Seulement dans l'app : le portail n'a pas d'en-tête à replier.
  def full_frame?
    return @full_frame if defined?(@full_frame)
    @full_frame = !frame_in_portal? && frame_active? && Frame.screen_entry?(controller_path)
  end

  def navigation_frame
    @navigation_frame ||= begin
      user = user_frame
      hub = Current.hub || (user && (user.memberships.find_by(hub_id: session[:hub_id]) || user.memberships.order(:created_at, :id).first)&.hub)
      Frame::Navigation.new(user: user, member: user&.member, hub: hub, portail: method(:portal_frame), mode: mode_frame)
    end
  end

  # 2026-10-28 (Michael) — le mode de la barre suit la page : l'espace membre
  # sur le portail, le hub partout ailleurs (`Frame::Navigation::MODES`).
  def mode_frame = frame_in_portal? ? :membre : :hub

  def icon_frame(key, size: 16)
    paths = ICON_FRAME.fetch(key.to_sym)
    content_tag(:svg, width: size, height: size, viewBox: "0 0 24 24", fill: "none",
                stroke: "currentColor", "stroke-width": "2",
                "stroke-linecap": "round", "stroke-linejoin": "round", "aria-hidden": "true") do
      safe_join(paths.split(" M").each_with_index.map { |d, i| tag.path(d: i.zero? ? d : "M#{d}") })
    end
  end
end
