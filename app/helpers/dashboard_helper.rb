# Présentation de la homepage / tableau de bord d'organisation.
# Mappe les données réelles (pôle, membres, événements) vers les tokens visuels
# du design Semisto « Humus & Prune » (cf. design « Projet et homepage »).
module DashboardHelper
  # Salutation selon l'heure locale de l'utilisateur.
  def dash_greeting(user = Current.user)
    hour = Time.use_zone(user&.timezone.presence || Time.zone.name) { Time.current.hour } rescue Time.current.hour
    case hour
    when 5..11  then t("ui.bonjour")
    when 12..17 then t("ui.bon_apres_midi")
    else             t("ui.bonsoir")
    end
  end

  # #1063 — `display_name` EST le prénom depuis que l'utilisateur porte deux
  # champs ; le découpage qui vivait ici n'avait plus rien à découper. Il reste
  # le repli, pour le cas où `display_name` a dû descendre sur le nom complet ou
  # sur l'adresse e-mail : « Bonjour sans-nom@… » n'est pas une salutation.
  def dash_first_name(user = Current.user)
    user.display_name.to_s.split(/[\s@]+/).first
  end

  # Couleur du pôle (bordure haute des cartes, pastille). Plum par défaut.
  POLE_HEX = {
    "design_lab" => "#6d7a00", # artichaud
    "academy"    => "#b01a19", # grenade
    "nursery"    => "#ef9b0d", # mangue
    "in_situ"    => "#234766" # myrtille
  }.freeze

  def pole_color(project)
    pole_color_of(project.pole)
  end

  # #1382 — la même couleur, lue sur le PÔLE lui-même (nil = sans pôle, prune) :
  # la pastille de filtre du calendrier du hub n'a pas de projet sous la main.
  # Une seule palette, un seul repli — `pole_color` passe par ici.
  def pole_color_of(pole)
    POLE_HEX[pole&.canonical_key] || "#5b5781"
  end

  # Fond doux du badge de pôle (même teinte, ~12 % d'opacité).
  def pole_soft_bg(project)
    hex = pole_color(project)
    r, g, b = hex[1..2].to_i(16), hex[3..4].to_i(16), hex[5..6].to_i(16)
    "rgba(#{r},#{g},#{b},0.12)"
  end

  def pole_label(project)
    project.pole&.label
  end

  # ── #1030 — L'ENCRE D'UN PÔLE, CALCULÉE POUR ÊTRE LUE ───────────────────────
  #
  # La pastille de projet du fil d'activité prend le fond doux de son pôle et
  # écrit dessus avec la couleur du pôle. C'est le vocabulaire déjà posé par
  # `my_tasks/_group` — et il est ILLISIBLE pour deux des quatre pôles : mangue
  # (#ef9b0d) sur son propre fond à 12 % mesure 2,03:1, très en dessous des
  # 4,5:1 d'AA. Une pastille jolie et illisible est un défaut, pas un choix.
  #
  # On assombrit donc l'encre vers le noir, par pas, jusqu'à ce que le rapport
  # passe. Le calcul est déterministe, il vaut pour un pôle dont la couleur
  # changera demain, et `background_tint_contrast_test` re-mesure les ratios
  # obtenus au lieu de les recopier.
  PILL_ALPHA = 0.12
  PILL_MIN_CONTRAST = 4.5

  def pole_ink(project)
    readable_ink(pole_color(project), PILL_ALPHA)
  end

  # L'encre lisible d'une teinte sur SON PROPRE fond doux posé sur du blanc.
  def readable_ink(hex, alpha = PILL_ALPHA)
    background = flatten_on_white(hex, alpha)
    ink = hex
    12.times do
      break if contrast_ratio(ink, background) >= PILL_MIN_CONTRAST

      ink = darken(ink, 0.12)
    end
    ink
  end

  # La couleur qu'un œil voit VRAIMENT derrière le texte : `rgba(r,g,b,alpha)`
  # composé sur une surface blanche. Sans cet aplatissement, le contraste se
  # calculerait contre une couleur qui n'est jamais rendue.
  def flatten_on_white(hex, alpha)
    r, g, b = hex_rgb(hex).map { |c| ((1 - alpha) * 255 + alpha * c).round }
    format("#%02x%02x%02x", r, g, b)
  end

  def darken(hex, amount)
    r, g, b = hex_rgb(hex).map { |c| (c * (1 - amount)).round.clamp(0, 255) }
    format("#%02x%02x%02x", r, g, b)
  end

  # Rapport de contraste WCAG 2.1 (luminance relative, linéarisation sRGB).
  def contrast_ratio(a, b)
    l1, l2 = [ relative_luminance(a), relative_luminance(b) ].minmax.reverse
    (l1 + 0.05) / (l2 + 0.05)
  end

  def relative_luminance(hex)
    r, g, b = hex_rgb(hex).map { |c| c / 255.0 }
                          .map { |c| c <= 0.03928 ? c / 12.92 : ((c + 0.055) / 1.055)**2.4 }
    (0.2126 * r) + (0.7152 * g) + (0.0722 * b)
  end

  def hex_rgb(hex)
    hex = hex.to_s
    return [ 91, 87, 129 ] unless hex.match?(/\A#\h{6}\z/)

    [ hex[1..2], hex[3..4], hex[5..6] ].map { |c| c.to_i(16) }
  end

  # Fond doux (~12 %) dérivé d'une couleur hex arbitraire — pour les pastilles
  # colorées (type d'activité, tag…) hors contexte projet/pôle.
  def hex_soft(hex, alpha = 0.12)
    hex = hex.to_s
    return "rgba(91,87,129,#{alpha})" unless hex.match?(/\A#\h{6}\z/)
    r, g, b = hex[1..2].to_i(16), hex[3..4].to_i(16), hex[5..6].to_i(16)
    "rgba(#{r},#{g},#{b},#{alpha})"
  end

  # Le vocabulaire d'avatar (couleur + initiales) vit avec le REGISTRE :
  # `shared/_avatar` et ses helpers `avatar_bg` / `avatar_initial`. Le doublon
  # qui vivait ici (`avatar_color` / `user_initials`) a nourri cinq vues qui
  # montraient des lettres à des gens qui avaient un visage — supprimé le
  # 2026-08-04, et `avatar_registry_lint_test` rougit s'il renaît.

  # « il y a 3 heures » — distance courte en français.
  def dash_time_ago(time)
    return "" unless time
    t("ui.il_y_a_x", duration: time_ago_in_words(time))
  end

  # Jeu d'icônes inline (style lucide), sans dépendance externe (CSP-safe).
  DASH_ICONS = {
    "search"      => %(<circle cx="11" cy="11" r="7"/><path d="m21 21-4.3-4.3"/>),
    "check-square" => %(<path d="m9 11 3 3L22 4"/><path d="M21 12v7a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h11"/>),
    "calendar"    => %(<rect x="3" y="4" width="18" height="18" rx="2"/><path d="M16 2v4M8 2v4M3 10h18"/>),
    "activity"    => %(<path d="M22 12h-4l-3 9L9 3l-3 9H2"/>),
    "plus"        => %(<path d="M12 5v14M5 12h14"/>),
    "minus"       => %(<path d="M5 12h14"/>),
    "folder-plus" => %(<path d="M12 10v6M9 13h6"/><path d="M20 20a2 2 0 0 0 2-2V8a2 2 0 0 0-2-2h-7.9a2 2 0 0 1-1.69-.9L9.6 3.9A2 2 0 0 0 7.93 3H4a2 2 0 0 0-2 2v13a2 2 0 0 0 2 2Z"/>),
    "folder"      => %(<path d="M20 20a2 2 0 0 0 2-2V8a2 2 0 0 0-2-2h-7.9a2 2 0 0 1-1.69-.9L9.6 3.9A2 2 0 0 0 7.93 3H4a2 2 0 0 0-2 2v13a2 2 0 0 0 2 2Z"/>),
    "droplet"     => %(<path d="M12 22a7 7 0 0 0 7-7c0-2-1-3.9-3-5.5s-3.5-4-4-6.5c-.5 2.5-2 4.9-4 6.5C6 11.1 5 13 5 15a7 7 0 0 0 7 7z"/>),
    "leaf"        => %(<path d="M11 20A7 7 0 0 1 9.8 6.1C15.5 5 17 4.48 19 2c1 2 2 4.18 2 8 0 5.5-4.78 10-10 10Z"/><path d="M2 21c0-3 1.85-5.36 5.08-6"/>),
    "clock"       => %(<circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/>),
    "star"        => %(<path d="M11.5 2.6 13.8 8l5.9.5-4.5 3.9 1.4 5.8L11.5 15 6 18.2l1.4-5.8L3 8.5 8.9 8z"/>),
    "users"       => %(<path d="M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2"/><circle cx="9" cy="7" r="4"/><path d="M22 21v-2a4 4 0 0 0-3-3.87M16 3.13a4 4 0 0 1 0 7.75"/>),
    "user"        => %(<circle cx="12" cy="8" r="4"/><path d="M4 21v-1a8 8 0 0 1 16 0v1"/>),
    "file-text"   => %(<path d="M14 3v4a1 1 0 0 0 1 1h4"/><path d="M17 21H7a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h7l5 5v11a2 2 0 0 1-2 2z"/><path d="M9 13h6M9 17h4"/>),
    # 2026-11-27 — « Dupliquer » une facture : deux feuilles décalées.
    "copy"        => %(<rect x="9" y="9" width="11" height="11" rx="2"/><path d="M5 15V6a2 2 0 0 1 2-2h8"/>),
    "rocket"      => %(<path d="M4.5 16.5c-1.5 1.26-2 5-2 5s3.74-.5 5-2c.71-.84.7-2.13-.09-2.91a2.18 2.18 0 0 0-2.91-.09z"/><path d="m12 15-3-3a22 22 0 0 1 2-3.95A12.88 12.88 0 0 1 22 2c0 2.72-.78 7.5-6 11a22.35 22.35 0 0 1-4 2z"/><path d="M9 12H4s.55-3.03 2-4c1.62-1.08 5 0 5 0"/>),
    "settings"    => %(<circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 1 1-2.83 2.83l-.06-.06a1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 0 1-4 0v-.09A1.65 1.65 0 0 0 9 19.4a1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 1 1-2.83-2.83l.06-.06a1.65 1.65 0 0 0 .33-1.82 1.65 1.65 0 0 0-1.51-1H3a2 2 0 0 1 0-4h.09A1.65 1.65 0 0 0 4.6 9a1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 1 1 2.83-2.83l.06.06a1.65 1.65 0 0 0 1.82.33H9a1.65 1.65 0 0 0 1-1.51V3a2 2 0 0 1 4 0v.09a1.65 1.65 0 0 0 1 1.51 1.65 1.65 0 0 0 1.82-.33l.06-.06a2 2 0 1 1 2.83 2.83l-.06.06a1.65 1.65 0 0 0-.33 1.82V9a1.65 1.65 0 0 0 1.51 1H21a2 2 0 0 1 0 4h-.09a1.65 1.65 0 0 0-1.51 1z"/>),
    "log-out"     => %(<path d="M9 21H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h4"/><path d="m16 17 5-5-5-5"/><path d="M21 12H9"/>),
    "bell"        => %(<path d="M6 8a6 6 0 0 1 12 0c0 7 3 9 3 9H3s3-2 3-9"/><path d="M10.3 21a1.94 1.94 0 0 0 3.4 0"/>),
    "bell-off"    => %(<path d="M8.7 3A6 6 0 0 1 18 8c0 7 3 9 3 9h-1M17 17H3s3-2 3-9a6 6 0 0 1 .8-3"/><path d="M10.3 21a1.94 1.94 0 0 0 3.4 0"/><path d="m2 2 20 20"/>),
    # #1018 — l'enveloppe, pour le journal des emails d'une formation.
    "mail"        => %(<rect x="2" y="4" width="20" height="16" rx="2"/><path d="m2 7 10 6 10-6"/>),
    "inbox"       => %(<path d="M3 13h5l1.5 3h5L16 13h5"/><path d="M3 13 6 5h12l3 8v6H3z"/>),
    # 2026-10-21 — « Récupérer les factures Peppol ».
    "refresh-cw"  => %(<path d="M21 12a9 9 0 0 0-15.5-6.3L3 8"/><path d="M3 3v5h5"/><path d="M3 12a9 9 0 0 0 15.5 6.3L21 16"/><path d="M16 16h5v5"/>),
    # Refonte, étape 6 — joindre un·e formateur·rice depuis le Jour J.
    "phone"       => %(<path d="M22 16.9v3a2 2 0 0 1-2.2 2 19.8 19.8 0 0 1-8.6-3.1 19.5 19.5 0 0 1-6-6A19.8 19.8 0 0 1 2.1 4.2 2 2 0 0 1 4.1 2h3a2 2 0 0 1 2 1.7c.1 1 .4 1.9.7 2.8a2 2 0 0 1-.5 2.1L8 9.9a16 16 0 0 0 6 6l1.3-1.3a2 2 0 0 1 2.1-.4c.9.3 1.8.6 2.8.7a2 2 0 0 1 1.7 2z"/>),
    "send"        => %(<path d="M22 2 11 13"/><path d="M22 2 15 22l-4-9-9-4 20-7Z"/>),
    # ── Icônes de lentilles (Academio / Contacto / Planto) ─────────────────
    "graduation"  => %(<path d="M22 10 12 5 2 10l10 5 10-5Z"/><path d="M6 12v5c0 1 2.7 3 6 3s6-2 6-3v-5"/>),
    "map-pin"     => %(<path d="M20 10c0 6-8 12-8 12s-8-6-8-12a8 8 0 0 1 16 0Z"/><circle cx="12" cy="10" r="3"/>),
    # Redesign 2026-10-24 — « Visio » dans « Mes événements ».
    "video"       => %(<rect x="2" y="6" width="13" height="12" rx="2"/><path d="M15 10l7-4v12l-7-4z"/>),
    "percent"     => %(<line x1="19" y1="5" x2="5" y2="19"/><circle cx="6.5" cy="6.5" r="2.5"/><circle cx="17.5" cy="17.5" r="2.5"/>),
    "tag"         => %(<path d="M12.6 2.6A2 2 0 0 0 11.2 2H4a2 2 0 0 0-2 2v7.2a2 2 0 0 0 .6 1.4l8.7 8.7a2.4 2.4 0 0 0 3.4 0l6.6-6.6a2.4 2.4 0 0 0 0-3.4z"/><circle cx="7.5" cy="7.5" r="1"/>),
    "lightbulb"   => %(<path d="M15 14c.2-1 .7-1.7 1.5-2.5 1-.9 1.5-2.2 1.5-3.5A6 6 0 0 0 6 8c0 1 .2 2.2 1.5 3.5.8.8 1.3 1.5 1.5 2.5"/><path d="M9 18h6"/><path d="M10 22h4"/>),
    "sun"         => %(<circle cx="12" cy="12" r="4"/><path d="M12 2v2M12 20v2M4.9 4.9l1.4 1.4M17.7 17.7l1.4 1.4M2 12h2M20 12h2M6.3 17.7l-1.4 1.4M19.1 4.9l-1.4 1.4"/>),
    # Congés Academy — un palmier (lucide « tree-palm ») : le soleil se lisait « météo ».
    # 2026-10-28 — l'anniversaire d'un membre, sur le calendrier du hub.
    "cake"        => %(<path d="M20 21v-8a2 2 0 0 0-2-2H6a2 2 0 0 0-2 2v8"/><path d="M4 16s.5-1 2-1 2.5 2 4 2 2.5-2 4-2 2.5 2 4 2 2-1 2-1"/><path d="M2 21h20"/><path d="M7 8v3M12 8v3M17 8v3"/><path d="M7 4h.01M12 4h.01M17 4h.01"/>),
    "palm-tree"   => %(<path d="M13 8c0-2.76-2.46-5-5.5-5S2 5.24 2 8h2l1-1 1 1h4"/><path d="M13 7.14A5.82 5.82 0 0 1 16.5 6c3.04 0 5.5 2.24 5.5 5h-3l-1-1-1 1h-3"/><path d="M5.89 9.71c-2.15 2.15-2.3 5.47-.35 7.43l4.24-4.25.7-.7.71-.71 2.12-2.12c-1.95-1.96-5.27-1.8-7.42.35"/><path d="M11 15.5c.5 2.5-.17 4.5-1 6.5h4c2-5.5-.5-12-1-14"/>),
    "layers"      => %(<path d="M12.8 2.2a2 2 0 0 0-1.6 0L2.6 6.1a1 1 0 0 0 0 1.8l8.6 3.9a2 2 0 0 0 1.6 0l8.6-3.9a1 1 0 0 0 0-1.8Z"/><path d="m22 17.6-9.2 4.2a2 2 0 0 1-1.6 0L2 17.6"/><path d="m22 12.6-9.2 4.2a2 2 0 0 1-1.6 0L2 12.6"/>),
    "bar-chart"   => %(<path d="M3 3v18h18"/><path d="M8 17v-5M13 17V8M18 17v-3"/>),
    "target"      => %(<circle cx="12" cy="12" r="10"/><circle cx="12" cy="12" r="6"/><circle cx="12" cy="12" r="2"/>),
    "package"     => %(<path d="M21 8a2 2 0 0 0-1-1.7l-7-4a2 2 0 0 0-2 0l-7 4A2 2 0 0 0 3 8v8a2 2 0 0 0 1 1.7l7 4a2 2 0 0 0 2 0l7-4A2 2 0 0 0 21 16Z"/><path d="M3.3 7 12 12l8.7-5"/><path d="M12 22V12"/>),
    "sprout"      => %(<path d="M7 20h10"/><path d="M10 20c5.5-2.5.8-6.4 3-10"/><path d="M9.5 9.4c1.1.8 1.8 2.2 2.3 3.7-2 .4-3.5.4-4.8-.3-1.2-.6-2.3-1.9-3-4.2 2.8-.5 4.4 0 5.5.8Z"/><path d="M14.1 6a7 7 0 0 0-1.1 4c1.9-.1 3.3-.6 4.3-1.4 1-1 1.6-2.3 1.7-4.6-2.7.1-4 1-4.9 2Z"/>),
    "id-card"     => %(<rect x="2" y="4" width="20" height="16" rx="2"/><circle cx="8" cy="10" r="2"/><path d="M13 9h4M13 13h4M6 15.5a2.5 2.5 0 0 1 4 0"/>),
    "building"    => %(<rect x="4" y="2" width="16" height="20" rx="2"/><path d="M9 22v-4h6v4"/><path d="M8 6h.01M12 6h.01M16 6h.01M8 10h.01M12 10h.01M16 10h.01M8 14h.01M12 14h.01M16 14h.01"/>),
    "leaf-2"      => %(<path d="M2 22c1.25-1.25 2.5-2.5 3.5-4"/><path d="M20.9 3.1C15 4 4 8 4 16c0 2 1 3 2 3 8 0 12-11 12.9-15.9a1 1 0 0 0-1-1Z"/>),
    "grid"        => %(<rect x="3" y="3" width="7" height="7" rx="1"/><rect x="14" y="3" width="7" height="7" rx="1"/><rect x="3" y="14" width="7" height="7" rx="1"/><rect x="14" y="14" width="7" height="7" rx="1"/>),
    "arrow-right" => %(<path d="M5 12h14M13 6l6 6-6 6"/>),
    # Chevron : l'affordance d'un DÉPLIAGE (il pivote), là où arrow-right dit « aller
    # ailleurs ». Sans lui, dash_icon retombait silencieusement sur « activity » — un
    # gribouillis inexplicable en tête des sections repliables.
    "chevron-right" => %(<path d="m9 18 6-6-6-6"/>),
    # 2026-10-28 — « Déplacer » une tâche de « Mes tâches » : un dossier dans
    # lequel on fait entrer quelque chose.
    "folder-input"  => %(<path d="M2 9V5a2 2 0 0 1 2-2h3.9a2 2 0 0 1 1.69.9l.81 1.2a2 2 0 0 0 1.67.9H20a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2v-1"/><path d="M2 13h10"/><path d="m9 16 3-3-3-3"/>),
    "chevron-down"  => %(<path d="m6 9 6 6 6-6"/>),
    # 2026-11-01 — le menu « Colonnes » des tableaux Recettes / Dépenses.
    "chevron-up"    => %(<path d="m18 15-6-6-6 6"/>),
    "columns"       => %(<rect width="18" height="18" x="3" y="3" rx="2"/><path d="M9 3v18"/><path d="M15 3v18"/>),
    "grip-vertical" => %(<circle cx="9" cy="12" r="1"/><circle cx="9" cy="5" r="1"/><circle cx="9" cy="19" r="1"/><circle cx="15" cy="12" r="1"/><circle cx="15" cy="5" r="1"/><circle cx="15" cy="19" r="1"/>),
    "external-link" => %(<path d="M15 3h6v6"/><path d="M10 14 21 3"/><path d="M18 13v6a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2h6"/>),
    "x"             => %(<path d="M18 6 6 18"/><path d="m6 6 12 12"/>),
    # 2026-11-27 : l'icône de tête des tableaux Administratif : le panneau latéral.
    "panel-right"   => %(<rect width="18" height="18" x="3" y="3" rx="2"/><path d="M15 3v18"/>),
    "link"        => %(<path d="M10 13a5 5 0 0 0 7.5.5l3-3a5 5 0 0 0-7-7l-1.5 1.4"/><path d="M14 11a5 5 0 0 0-7.5-.5l-3 3a5 5 0 0 0 7 7l1.5-1.4"/>),
    "shopping-cart" => %(<circle cx="8" cy="21" r="1"/><circle cx="19" cy="21" r="1"/><path d="M2.5 3H5l2.4 12.4a2 2 0 0 0 2 1.6h8.7a2 2 0 0 0 2-1.6L23 6H6"/>),
    # ── #741 — les glyphes qui manquaient à la My Bar ──────────────────────
    #
    # « Mes notes » et « Brouillons » partageaient `file-text` : deux accès
    # DIFFÉRENTS sous le même dessin, ce qui passait tant que le libellé était
    # écrit à côté et devient un piège dès qu'il n'y a plus que l'icône.
    # Le pad des notes est un CARNET (sa reliure le distingue d'une page) ; un
    # brouillon est une chose en cours d'écriture, donc un CRAYON.
    "notebook"    => %(<path d="M4 4a2 2 0 0 1 2-2h13a1 1 0 0 1 1 1v18a1 1 0 0 1-1 1H6a2 2 0 0 1-2-2Z"/><path d="M4 8h4M4 12h4M4 16h4"/><path d="M10 2v20"/>),
    "pencil"      => %(<path d="M21.2 6.2a2.7 2.7 0 0 0-3.8-3.8l-1.3 1.3 3.8 3.8z"/><path d="m14.9 5.1-11 11L3 21l4.9-.9 11-11z"/>),
    "trash"       => %(<path d="M3 6h18"/><path d="M19 6v14a2 2 0 0 1-2 2H7a2 2 0 0 1-2-2V6"/><path d="M8 6V4a2 2 0 0 1 2-2h4a2 2 0 0 1 2 2v2"/>),
    "message-circle" => %(<path d="M7.9 20A9 9 0 1 0 4 16.1L3 21z"/>),
    # ── #883 — LE SIGNET, écrit UNE fois ────────────────────────────────────
    #
    # Michael, 2026-08-24 : « utilise l'icône "Bookmark" au lieu d'une étoile
    # pour les bookmarks, il faut rester cohérent avec ce qu'on a ailleurs ».
    #
    # Le geste s'appelait « Bookmark » partout, mais se dessinait de DEUX façons :
    # un signet, écrit en SVG inline dans `shared/_perma_toolbar`, et une ÉTOILE
    # sur l'onglet de la My Bar. Deux symboles pour un même geste apprennent
    # qu'il s'agit de deux choses.
    #
    # Le tracé entre donc au REGISTRE, d'où sa duplication devient impossible :
    # la barre du bas et la barre permanente rendent maintenant le même
    # `dash_icon("bookmark")`. (L'étoile, elle, garde son sens propre ailleurs —
    # elle épingle un PROJET en favori, ce qui n'est pas marquer une page.)
    "bookmark"    => %(<path d="M6 4h12a1 1 0 0 1 1 1v15l-7-4-7 4V5a1 1 0 0 1 1-1Z"/>),
    # #884 — le carton d'archive : un couvercle, une caisse, une poignée.
    # `nav_icon` a déjà un glyphe « trash » ; ARCHIVER n'est pas JETER, et les
    # deux gestes ne doivent surtout pas se ressembler — l'un range, l'autre
    # défait.
    "archive"     => %(<rect x="2.5" y="3.5" width="19" height="4.5" rx="1"/><path d="M4.5 8v11a1 1 0 0 0 1 1h13a1 1 0 0 0 1-1V8"/><path d="M10 12h4"/>),
    "lock"        => %(<rect x="4" y="10.5" width="16" height="10" rx="2"/><path d="M8 10.5V7a4 4 0 0 1 8 0v3.5"/>),
    "paperclip"   => %(<path d="m21.4 11.1-9.2 9.2a6 6 0 0 1-8.5-8.5l9.2-9.2a4 4 0 0 1 5.7 5.7l-9.2 9.2a2 2 0 0 1-2.8-2.8l8.5-8.5"/>),
    "check"       => %(<path d="M20 6 9 17l-5-5"/>),
    # Refonte, étape 6 — la Saison : vue liste, et un conflit de date.
    "list"        => %(<path d="M8 6h13M8 12h13M8 18h13M3 6h.01M3 12h.01M3 18h.01"/>),
    "alert-triangle" => %(<path d="m21.73 18-8-14a2 2 0 0 0-3.48 0l-8 14A2 2 0 0 0 4 21h16a2 2 0 0 0 1.73-3"/><path d="M12 9v4M12 17h.01"/>)
  }.freeze

  # Le raccourci du menu de saut, écrit comme le clavier de la personne le
  # montre : ⌘ sur Mac, Ctrl ailleurs. « Cmd+J » sur un PC serait une touche qui
  # n'existe pas. Sans indice d'agent, on retombe sur la forme neutre.
  def jump_shortcut_label
    mac = request&.user_agent.to_s.match?(/Mac OS X|Macintosh/)
    mac ? "⌘J" : "Ctrl+J"
  end

  def dash_icon(name, size: 18, stroke: 1.9, css: "")
    paths = DASH_ICONS[name.to_s] || DASH_ICONS["activity"]
    raw %(<svg class="#{css}" width="#{size}" height="#{size}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="#{stroke}" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">#{paths}</svg>)
  end

  # #824 — le pictogramme d'un dossier : son emoji quand il en porte un, la
  # chemise générique sinon. L'emoji reste du contenu saisi par une personne,
  # donc échappé (`tag.span` échappe son contenu) — il n'entre jamais en HTML.
  def folder_glyph(folder, size: 18)
    return dash_icon("folder", size: size) if folder.icon.blank?

    tag.span(folder.icon, class: "leading-none", style: "font-size: #{size}px", aria: { hidden: true })
  end

  # La couleur d'un dossier, avec le repli du design quand elle n'est pas posée.
  def folder_color(folder)
    folder.color.to_s.start_with?("#") ? folder.color : "#5b5781"
  end
end
