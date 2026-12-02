module ApplicationHelper
  include RecordingRouting

  # Durcissement : l'adresse d'un lien saisi par quelqu'un, seulement si elle
  # est http(s) ; sinon nil, et l'écran écrit le texte au lieu d'un lien
  # (`javascript:` ne devient jamais un href). Cf. UrlWeb.
  def lien_web(url) = UrlWeb.sure(url)

  # Pôle/fruit accent colour per project kind (Semisto Design System).
  POLE_HEX = {
    "design"  => "#6d7a00", # artichaud (darkened for contrast)
    "academy" => "#b01a19", # grenade
    "circle"  => "#5b5781", # prune / plum
    "hq"      => "#234766"  # myrtille
  }.freeze

  def pole_hex(kind) = POLE_HEX[kind.to_s] || "#5b5781"

  # Classe d'un item de menu ••• (cf. `shared/_overflow_menu`). `danger:` pour les
  # actions destructives (corbeille…). État de survol hors @layer (spécificité).
  # #739 — le PERMALIEN d'un commentaire : la page de son porteur, à l'ancre de
  # la ligne (`/todos/12#comment_34`). C'est ce que « Copier le lien » du ···
  # met dans le presse-papier — le geste qui manquait le plus, comme sur la
  # ligne de chat (#576) : sans lui, pointer un commentaire précis dans un fil
  # de six mois était impossible.
  #
  # La table des porteurs vit dans `RecordingRouting` (#782), incluse ici : en
  # tenir une seconde, elle divergerait au premier type commentable ajouté.
  def comment_anchor(comment) = "comment_#{comment.id}"

  def comment_permalink(comment) = comment_parent_url(comment)

  # #782 — dans la corbeille du projet, un commentaire jeté se lisait
  # « Comment · Comment » : ni son contenu, ni ce à quoi il répondait, donc rien
  # pour décider de le restaurer. On rend son EXTRAIT et le titre de son porteur.
  # Seul le commentaire est traité ici — traduire tous les `recordable_type`
  # affichés bruts est un autre chantier, explicitement hors de #782.
  COMMENT_EXCERPT = 60

  def trashed_recording_title(recording)
    return recording.title.presence || recording.recordable_type unless recording.recordable_type == "Comment"

    excerpt = recording.recordable.body.to_plain_text.squish.truncate(COMMENT_EXCERPT)
    excerpt.presence || t("ui.corbeille_commentaire")
  end

  def trashed_recording_kind(recording)
    return recording.recordable_type unless recording.recordable_type == "Comment"

    porteur = recording.parent&.title.presence
    porteur ? t("ui.corbeille_commentaire_sur", porteur: porteur) : t("ui.corbeille_commentaire")
  end

  # #740 — la phrase du bloc d'abonnés, ADAPTÉE au type. « Accomplir » ne veut
  # rien dire d'un message ou d'un document — Basecamp ne l'y écrit pas non plus,
  # et une phrase qui promet une complétion sur un document est fausse. Une tâche
  # a donc sa phrase ; tout le reste partage celle du commentaire.
  #
  # La table est ici et pas dans la vue : le bloc se rend sur sept écrans, et un
  # `if recordable_type == "Todo"` recopié sept fois divergerait au premier type
  # qui gagne une complétion.
  SUBSCRIPTION_SENTENCES = { "Todo" => "ui.abonnement_phrase_todo" }.freeze

  def subscription_sentence_key(recording)
    SUBSCRIPTION_SENTENCES.fetch(recording.recordable_type, "ui.abonnement_phrase_defaut")
  end

  # #742 — la couleur d'accent de l'interface Projecto. Les écrans existants
  # l'écrivent en dur (`accent: "#5b5781"`, quatre fois) ; le garde
  # `echelle_visuelle_lint_test` compte les vues qui le font, et son remède est
  # un helper. Le nouvel écran passe donc par ici. Les quatre autres restent en
  # dur — les convertir ferait BAISSER le compte, mais c'est un autre chantier
  # que celui de cette PR.
  PROJECTO_ACCENT = "#5b5781".freeze

  def projecto_accent = PROJECTO_ACCENT

  # #817 — la pastille de service d'un lien cloud. Un MONOGRAMME sur la couleur de
  # marque, pas le logo officiel : embarquer des marques déposées dans le dépôt est
  # une décision de licence et de design. Reconnaissable, cohérent d'un service à
  # l'autre, et remplaçable par de vrais logos sans toucher aux appelants.
  # `nil` quand le service est inconnu — une carte sans badge plutôt qu'un badge
  # « Autre » qui n'apprend rien.
  def cloud_service_badge(cloud_link, size: 18)
    config = cloud_link.service_config
    return nil unless config

    libelle = cloud_link.service_label
    content_tag(:span, config[:mark],
                class: "inline-flex flex-none items-center justify-center rounded font-bold leading-none text-white",
                style: "width: #{size}px; height: #{size}px; background-color: #{config[:color]}; font-size: #{(size * 0.5).round}px",
                title: libelle, "aria-label": libelle, data: { testid: "cloud-service-badge", service: cloud_link.effective_service })
  end

  def overflow_menu_item_class(danger: false)
    base = "flex w-full items-center gap-2 px-3 py-1.5 text-left text-sm transition hover:bg-loam-50"
    danger ? "#{base} text-danger-500 hover:text-danger-700" : "#{base} text-loam-700"
  end

  # « Vu en ligne » d'une personne de l'app interne : temps relatif FR (via
  # rails-i18n) quand `last_seen_at` est posé, sinon « jamais ». Alimente l'écran
  # Personnes & rôles. Le temps relatif se lit « il y a 3 jours » (préfixe dans la
  # clé i18n), « moins d'une minute »… selon la distance.
  def last_seen_label(user)
    return t("ui.personne_jamais_vu") if user.last_seen_at.blank?

    t("ui.personne_vu_en_ligne", time: time_ago_in_words(user.last_seen_at))
  end

  # Rôles HUB pour les <select> (libellés FR), réutilisés par l'écran Personnes
  # du projet (#52) et l'invitation. Ordre : membre d'abord (valeur par défaut).
  def role_options
    [ [ t("ui.pp_role_member"), "member" ], [ t("ui.pp_role_admin"), "admin" ] ]
  end

  # #253 — nombre d'heures en FR : séparateur de milliers (espace fine insécable),
  # suppression du « .0 » inutile, virgule décimale si non entier. Ex. 3847.0 → « 3 847 h »,
  # 2.5 → « 2,5 h », 0 → « 0 h ».
  #
  # DEUX décimales et non une (2026-09-21) : le pas de saisie des heures est le
  # QUART d'heure (`step: "0.25"` dans le tiroir, dans la modale de pointage et
  # dans l'écran d'édition), et l'arrondi au dixième écrivait « 3,3 h » pour
  # 3 h 15 — un chiffre que personne n'a tapé, au-dessus du vrai, sur la surface
  # même où l'on vient vérifier ce qu'on a pointé. Vu en relisant le total d'un
  # événement après correction (ISC-1459). Les zéros de queue ne reviennent pas
  # pour autant : `2.50.round(2)` VAUT 2.5, rendu « 2,5 ».
  def hours_label(hours)
    n = hours.to_f
    value =
      if (n % 1).zero?
        number_with_delimiter(n.to_i, delimiter: " ")
      else
        number_with_delimiter(n.round(2), delimiter: " ", separator: ",")
      end
    "#{value} h"
  end

  # #248 — libellé FR d'une valeur d'enum affichée en vue (jamais la valeur brute
  # anglaise). Familles sous `enums.*` (checkins_frequency, project_kind…). La valeur
  # POST/DB reste l'enum ; seul l'affichage est traduit. Fallback humanize si clé absente.
  def enum_label(family, value)
    return "" if value.blank?

    t("enums.#{family}.#{value}", default: value.to_s.humanize)
  end

  # Card-column pastille palette (ISC-131.2). Inline hex avoids Tailwind purging
  # dynamic, user-chosen colour classes. Keys mirror CardColumn::COLORS.
  # Muted, earthy register (Humus & Prune) — sits with Loam/Plum, never Tailwind-loud.
  COLUMN_HEX = {
    "gray" => "#9b9384", "red" => "#b0453c", "orange" => "#c17a3a", "amber" => "#c2992f",
    "green" => "#5a8f57", "teal" => "#4f8a7e", "blue" => "#4f6f93", "indigo" => "#6a6592",
    "purple" => "#8a6a93", "pink" => "#b56b86"
  }.freeze

  def card_column_hex(color) = COLUMN_HEX[color.to_s]

  # Projects visible to the current user in the current hub, most-recent first.
  # Visibility mirrors ProjectsController#visible? (all_access OR member OR admin).
  # Used by the header jump-menu. Hub-scoped — no inter-hub leak.
  def menu_projects(limit: 6)
    return [] unless current_hub && Current.user
    # Vitesse (2026-10-19) — la visibilité en SQL (`accessible_to`, la règle
    # unique) et la limite dans la requête. Le filtre se faisait en Ruby sur
    # TOUS les projets actifs du hub, avec `p.members` chargé projet par projet
    # pour un membre non admin : une requête par projet, sur chaque page.
    @menu_projects ||= {}
    @menu_projects[limit] ||= Project.accessible_to(Current.user, current_hub).active.where(is_template: false)
      .with_attached_icon # ISC-596 — la pastille du menu vérifie l'attachement : préchargé, pas une requête par ligne
      .order(updated_at: :desc)
      .limit(limit).to_a
  end

  # Minimal inline SVG icons (no emoji) for the jump-menu tiles & tool tiles.
  NAV_ICONS = {
    "activity"   => %(<path d="M3 17l5-6 4 3 7-9"/><path d="M16 5h4v4"/>),
    "projects"   => %(<rect x="3" y="3" width="7" height="7" rx="1.5"/><rect x="14" y="3" width="7" height="7" rx="1.5"/><rect x="3" y="14" width="7" height="7" rx="1.5"/><rect x="14" y="14" width="7" height="7" rx="1.5"/>),
    "calendar"   => %(<rect x="3" y="4" width="18" height="17" rx="2"/><path d="M3 9h18M8 2v4M16 2v4"/>),
    "reports"    => %(<path d="M12 3a9 9 0 1 0 9 9h-9z"/><path d="M12 3v9h9"/>),
    "everything" => %(<circle cx="12" cy="12" r="9"/><path d="M3 12h18M12 3c2.5 2.5 2.5 15 0 18M12 3c-2.5 2.5-2.5 15 0 18"/>),
    "message_board" => %(<path d="M21 11.5a8.5 8.5 0 0 1-12.3 7.6L3 21l1.9-5.7A8.5 8.5 0 1 1 21 11.5z"/>),
    "todoset"    => %(<path d="M9 6h11M9 12h11M9 18h11"/><path d="M4 6l1 1 1.5-1.5M4 12l1 1 1.5-1.5M4 18l1 1 1.5-1.5"/>),
    "card_table" => %(<rect x="3" y="4" width="5" height="16" rx="1.5"/><rect x="10" y="4" width="5" height="10" rx="1.5"/><rect x="17" y="4" width="4" height="13" rx="1.5"/>),
    "vault"      => %(<path d="M4 4h10l6 6v10a0 0 0 0 1 0 0H4z"/><path d="M14 4v6h6"/>),
    "campfire"   => %(<path d="M12 3c2 3-1 4 0 6 2-1 3-3 3-3 2 3 2 6 0 9a6 6 0 0 1-6 0c-2-3-2-7 1-9 1 2 2 0 2-3z"/>),
    "questionnaire" => %(<circle cx="12" cy="12" r="9"/><path d="M9.5 9a2.5 2.5 0 1 1 3.5 2.3c-.8.4-1 .8-1 1.7M12 17h.01"/>),
    "schedule"   => %(<circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/>),
    "participant_list" => %(<circle cx="9" cy="8" r="3"/><path d="M3 20a6 6 0 0 1 12 0M16 6a3 3 0 0 1 0 6M21 20a5 5 0 0 0-4-4.9"/>),
    "palette"    => %(<path d="M12 3a9 9 0 1 0 0 18c1.7 0 1.5-2 2.5-2.5 1.5-.8 4.5.5 4.5-3A9 9 0 0 0 12 3z"/><circle cx="7.5" cy="11" r="1"/><circle cx="12" cy="7.5" r="1"/><circle cx="16" cy="10" r="1"/>),
    "plan"       => %(<path d="M9 3 3 6v15l6-3 6 3 6-3V3l-6 3-6-3z"/><path d="M9 3v15M15 6v15"/>),
    "reporting"  => %(<path d="M4 20V10M10 20V4M16 20v-7M22 20H2"/>),
    "inbox"      => %(<path d="M3 13h5l1.5 3h5L16 13h5"/><path d="M3 13 6 5h12l3 8v6H3z"/>),
    "external_link" => %(<path d="M14 4h6v6M20 4l-9 9M19 14v5H5V5h5"/>),
    # 2026-10-07 — la carte du Semisto Designer : un terrain et l'arbre qu'on y
    # plante.
    "designer_map" => %(<path d="M4 18 3 9l7-4 10 3 1 9-8 3z"/><path d="M12 15v-3"/><circle cx="12" cy="10" r="2.5"/>),
    # 2026-10-27 — la rétrospective : une flèche qui revient sur ses pas.
    "retrospective" => %(<path d="M3 12a9 9 0 1 0 3-6.7"/><path d="M3 4v5h5"/><path d="M12 8v4l3 2"/>),
    "bell"       => %(<path d="M6 9a6 6 0 0 1 12 0c0 5 2 6 2 6H4s2-1 2-6z"/><path d="M10 20a2 2 0 0 0 4 0"/>),
    "bell_off"   => %(<path d="M9 5a6 6 0 0 1 9 4c0 3 .6 4.6 1.3 5.5M5.4 8.6C5.1 9 5 9.5 5 10c0 5-2 5-2 5h13M10 20a2 2 0 0 0 4 0"/><path d="M3 3l18 18"/>),
    "comment"    => %(<path d="M21 15a2 2 0 0 1-2 2H8l-5 4V5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2z"/>),
    # 2026-11-04 — « Garder de côté » dans la Messagerie : le signet de la My Bar.
    "bookmark"   => %(<path d="M6 4h12a1 1 0 0 1 1 1v15l-7-4-7 4V5a1 1 0 0 1 1-1Z"/>),
    "lock"       => %(<rect x="5" y="11" width="14" height="10" rx="2"/><path d="M8 11V7a4 4 0 0 1 8 0v4"/>),
    "globe"      => %(<circle cx="12" cy="12" r="9"/><path d="M3 12h18"/><path d="M12 3c2.5 2.6 2.5 15.4 0 18M12 3c-2.5 2.6-2.5 15.4 0 18"/>),
    "share"      => %(<circle cx="18" cy="5" r="2.5"/><circle cx="6" cy="12" r="2.5"/><circle cx="18" cy="19" r="2.5"/><path d="M8.2 13.3l7.6 4.4M15.8 6.3l-7.6 4.4"/>),
    "template"   => %(<rect x="5" y="4" width="14" height="17" rx="2"/><rect x="9" y="2.5" width="6" height="3" rx="1"/><path d="M9 11h6M9 15h6"/>),
    "trash"      => %(<path d="M4 7h16M9 7V5a1 1 0 0 1 1-1h4a1 1 0 0 1 1 1v2M6 7l1 13a1 1 0 0 0 1 1h8a1 1 0 0 0 1-1l1-13M10 11v6M14 11v6"/>),
    "compass"    => %(<circle cx="12" cy="12" r="9"/><path d="M15.5 8.5l-2.2 4.8-4.8 2.2 2.2-4.8z"/>),
    "key"        => %(<circle cx="7.5" cy="15.5" r="5.5"/><path d="m21 2-9.6 9.6M15.5 7.5 19 11l3-3-3.5-3.5z"/>),
    "robot"      => %(<rect x="5" y="8" width="14" height="11" rx="2"/><path d="M12 8V4.5M11 4.5h2"/><path d="M9.5 13h.01M14.5 13h.01M9.5 16h5"/><path d="M3 12v3M21 12v3"/>),
    "users"      => %(<circle cx="9" cy="8" r="3.5"/><path d="M2.5 20a6.5 6.5 0 0 1 13 0"/><path d="M16 5a3.5 3.5 0 0 1 0 7M21.5 20a6.5 6.5 0 0 0-4.5-6.2"/>),
    "folder"     => %(<path d="M3 7a2 2 0 0 1 2-2h4l2 2h8a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z"/>),
    "document"   => %(<path d="M14 3H7a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2V8z"/><path d="M14 3v5h5M9 13h6M9 17h4"/>),
    "paperclip"  => %(<path d="M21.4 11.05l-9.19 9.19a6 6 0 0 1-8.49-8.49l9.19-9.19a4 4 0 0 1 5.66 5.66l-9.2 9.19a2 2 0 0 1-2.83-2.83l8.49-8.48"/>),
    "chevron_left"  => %(<path d="M15 5l-7 7 7 7"/>),
    "chevron_right" => %(<path d="M9 5l7 7-7 7"/>),
    "download"   => %(<path d="M12 3v12M7.5 10.5 12 15l4.5-4.5"/><path d="M4 19h16"/>),
    "expand"     => %(<path d="M9 4H4v5M15 4h5v5M15 20h5v-5M9 20H4v-5"/>),
    # La Messagerie flottante sur le côté (2026-10-27) : une fenêtre et sa
    # colonne de droite ; la croix qui referme le panneau.
    "cote_droit" => %(<rect x="3" y="4" width="18" height="16" rx="2"/><path d="M14 4v16"/>),
    "fermer"     => %(<path d="M6 6l12 12M18 6 6 18"/>),
    # La loupe de « Rechercher dans le canal » (Messagerie, #1446).
    "search"     => %(<circle cx="11" cy="11" r="6.5"/><path d="m20 20-4.4-4.4"/>),
    # 2026-10-21 — « Copier le lien » de la visio : deux feuilles décalées, et la
    # coche qui les remplace une seconde quand le lien est dans le presse-papiers.
    "copy"       => %(<rect x="9" y="9" width="11" height="11" rx="2"/><path d="M5 15V6a2 2 0 0 1 2-2h8"/>),
    "check"      => %(<path d="M20 6 9 17l-5-5"/>),
    "plus"       => %(<path d="M12 5v14M5 12h14"/>),
    # 1176 §6.2 — le crayon de « Nom et description ». Même tracé que le `pencil`
    # de `dashboard_helper` (les deux registres d'icônes coexistent ; celui-ci
    # sert les menus). Sans cette entrée, `nav_icon` retombe en silence sur
    # `external_link` — un mauvais glyphe qui ne lève rien.
    "pencil"     => %(<path d="M21.2 6.2a2.7 2.7 0 0 0-3.8-3.8l-1.3 1.3 3.8 3.8z"/><path d="m14.9 5.1-11 11L3 21l4.9-.9 11-11z"/>),
    # T9 Réunions (ISC-821) — la caméra du lien de visio. Tracé repris tel quel
    # du mockup « Main » (pastille Google Meet sur la ligne Lieu).
    "video"      => %(<rect x="2" y="6" width="13" height="12" rx="2"/><path d="M15 10l7-4v12l-7-4z"/>),
    # #1030 — l'ÉTOILE. Elle vivait en SVG recopié dans `projects/_project_card`
    # et `projects/show` ; la pastille de projet du résumé en aurait fait une
    # troisième. Rendue pleine par `fill:` — une étoile creuse à 12 px ne se lit
    # plus comme une étoile.
    "star"       => %(<path d="m12 3 2.9 5.9 6.5.9-4.7 4.6 1.1 6.5-5.8-3-5.8 3 1.1-6.5L2.6 9.8l6.5-.9z"/>),
    # #1030 — l'ÉLÉMENT sans type connu : c'est le repli de `recordable_icon`.
    # Une fiche neutre, qui ne prétend rien. Le repli précédent était
    # « external_link » — la flèche d'un lien vers un autre site, c'est-à-dire un
    # glyphe qui MENT sur ce qu'on regarde.
    "record"     => %(<rect x="4" y="4" width="16" height="16" rx="3"/><path d="M8 10h8M8 14h5"/>),
    # ISC-931 (#1051) — LA PHOTO. Le cadre, le soleil et la ligne d'horizon : le
    # glyphe universel de l'image, lisible à 12 px comme à 24. Aucune icône du
    # jeu ne disait « une image » — `video` a sa flèche de lecture, `document`
    # ses lignes de texte, et `recordable_icon` serait retombé sur la fiche
    # neutre sans que rien ne le dise.
    "photo"      => %(<rect x="3" y="5" width="18" height="14" rx="2"/><circle cx="8.5" cy="10" r="1.5"/><path d="m3 16 5-4 4 3 3-2 6 5"/>)
  }.freeze

  # `fill:` — #1030. Le jeu est dessiné en TRAIT (`fill="none"`), et c'est le bon
  # défaut : une icône de menu pleine à 18 px devient une tache. L'étoile est
  # l'exception qui demande le plein, et elle le demande à l'appel plutôt qu'en
  # dupliquant le rendu SVG à côté.
  def nav_icon(key, size: 18, css: "", fill: "none")
    paths = NAV_ICONS[key.to_s] || NAV_ICONS["record"]
    raw %(<svg class="#{css}" width="#{size}" height="#{size}" viewBox="0 0 24 24" fill="#{fill}" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">#{paths}</svg>)
  end

  # Per-user avatar (design Semisto — initiales sur pastille colorée). Deterministic
  # colour per user, white-legible, Humus & Prune register. Rendered via shared/_avatar.
  AVATAR_HEX = %w[#5b5781 #234766 #b0453c #6a6592 #4f8a7e #6f7661 #8a6a93 #c17a3a].freeze

  def avatar_bg(user) = AVATAR_HEX[(user&.id || 0) % AVATAR_HEX.size]

  # #1063 (ISC-967) — L'EXCEPTION DU PARTIAL D'AVATAR. `display_name` rend
  # désormais le PRÉNOM : calculées sur lui, les initiales de Michael Brasseur
  # passeraient de « MH » à « MI » — les deux premières lettres du prénom, qui ne
  # désignent plus personne. Or les initiales sont la SEULE information que porte
  # la pastille : elles se calculent sur le nom complet.
  #
  # `try` et non `is_a?(User)` : ce partial sert aussi des non-utilisateurs
  # (Chatbot, Contact, Site…) qui n'ont qu'un `display_name` — chez eux, rien ne
  # change.
  def avatar_initial(user) = initials_for(user.try(:full_name) || user&.display_name)

  # La photo de profil d'un candidat du sélecteur de personnes
  # (`shared/_people_field`), ou nil — même calcul paresseux que
  # `shared/_avatar`. Les non-personnes (types d'activité…) n'ont pas d'avatar.
  def people_field_avatar_path(record)
    return unless record.respond_to?(:avatar) && record.respond_to?(:avatar_variant)
    return unless record.avatar.attached? && record.avatar.variable?

    cached_representation_path(record.avatar_variant)
  rescue StandardError
    nil
  end

  # Initiales d'un LIBELLÉ quelconque — le sélecteur multiple (`shared/_people_field`)
  # sert aussi des non-personnes (organisations, types d'activité) qui n'ont pas de
  # `display_name` ; la pastille se calcule alors sur le libellé qu'on affiche.
  def initials_for(name)
    name = name.to_s.strip
    return "?" if name.blank?

    words = name.split(/\s+/)
    (words.size >= 2 ? words.first(2).map { |w| w[0] }.join : name[0, 2]).upcase
  end

  # ISC-134/364 — surligne dans `text` les occurrences de `query`, en ignorant les
  # accents ET la casse, tout en rendant le texte D'ORIGINE : chercher « grece »
  # doit surligner « Grèce » sans l'aplatir à l'écran.
  #
  # Le pendant SQL est `AccentInsensitive#ilike_unaccent` (Postgres `unaccent`) ;
  # ici c'est `I18n.transliterate`. Les deux doivent replier la même chose — d'où
  # le fait de plier caractère par caractère et de garder la correspondance des
  # positions, plutôt que de plier la chaîne entière (« œ » → « oe » décale tout).
  #
  # `query` peut être une LISTE de termes (la recherche d'un canal cherche les
  # mots séparément, #1446) : chacun est surligné là où il paraît.
  def highlight_unaccented(text, query)
    text = text.to_s
    needles = Array(query).map { |q| I18n.transliterate(q.to_s.strip).downcase }.reject(&:blank?)
    return text if needles.empty?

    folded = +""
    origin = [] # index (dans folded) → index (dans text)
    text.each_char.with_index do |char, index|
      piece = I18n.transliterate(char)
      piece = char if piece.empty? # un caractère non translittérable reste lui-même
      piece.each_char { origin << index }
      folded << piece
    end
    folded.downcase!

    # `safe_join` échappe les segments bruts et laisse passer les <mark> : le titre
    # reste une donnée utilisateur, jamais du HTML de confiance.
    parts = []
    cursor = 0 # position courante dans `text`
    at = 0     # position de recherche dans `folded`
    loop do
      found, needle = needles.filter_map { |n| (i = folded.index(n, at)) && [ i, n ] }.min_by { |i, n| [ i, -n.length ] }
      break unless found

      from = origin[found]
      to   = origin[found + needle.length - 1]
      parts << text[cursor...from] if from > cursor
      parts << tag.mark(text[from..to], class: "rounded bg-humus-100 px-0.5 text-loam-800")
      cursor = to + 1
      at = found + needle.length
    end
    parts << text[cursor..] if cursor < text.length
    safe_join(parts)
  end

  # L'échelle de titre d'ÉCRAN, mesurée sur Basecamp : **24 px / 800 /
  # ls −0,57px** à surface étroite (2026-08-03, viewport 616) et **36 px /
  # 800 / ls −0,855** à desktop (P-j, 2026-08-04, 1328 — relevé identique sur
  # un écran d'outil ET sur l'accueil projet). Leur titre est UNE échelle
  # FLUIDE, pas un cran : le relevé de 616 n'en avait vu que la sortie
  # étroite — le même piège que le 284 et le 190 du dock. La bascule se joue
  # à `lg`, le seuil du dock. Nous en avions quatre différentes (24/700,
  # 24/800, 30/600, 36/600) : quatre réponses à la même question.
  #
  # La règle vit ici pour qu'on la change à un seul endroit — et
  # `ShellVisualParityTest` rougit si un écran d'outil la contourne.
  # Redesign 2026-10-24 — `tn-titre-page` : le grand titre passe en serif (EB
  # Garamond romaine 500, redesign.css), comme sur toutes les autres pages.
  # Les classes de registre restent : `shell_visual_parity_test` les lit.
  def screen_title_class(extra = nil)
    [ "tn-titre-page font-sans text-2xl font-extrabold tracking-tight text-brand-600 lg:text-4xl", extra ].compact.join(" ")
  end

  # La SURFACE d'une colonne de tableau de cartes.
  #
  # Mesuré sur Basecamp le 2026-08-03, après correction (première lecture
  # fausse : je n'avais lu que `background-color`, qui vaut bien
  # `rgba(0,0,0,0)` — le fond est un **`background-image`**) :
  #
  #   linear-gradient(rgb(174,128,255), rgb(174,128,255) 4px,
  #                   color(srgb .9495 .9379 .9961 / .5) 4px, …)
  #
  # UN seul dégradé fait les deux choses : **4 px de la couleur pleine** en
  # liseré, puis le **fond teinté** sur tout le reste. Le teinté rendu sur blanc
  # revient à ~7 % de l'accent (vérifié sur deux colonnes, coloriée et neutre).
  #
  # Et la matrice, dictée par Michael puis confirmée au relevé :
  #   triage   → AUCUN fond
  #   normal   → la couleur choisie, ou un gris neutre quand aucune ne l'est
  #   not_now  → gris, non modifiable      (chez eux rgb(154,159,162))
  #   done     → vert, non modifiable      (chez eux rgb(86,182,111))
  #
  # `direction` : les rails Pas maintenant / Terminé sont VERTICAUX, et chez eux
  # leur dégradé est en `to left` — le liseré se pose donc sur le bord droit.
  COLUMN_NEUTRAL_HEX = "#9b9384".freeze # notre gris de palette, à la place de leur gris froid
  COLUMN_DONE_HEX    = "#5a8f57".freeze # notre vert de palette

  def card_column_accent(column)
    return nil if column.triage?
    return COLUMN_NEUTRAL_HEX if column.not_now?
    return COLUMN_DONE_HEX if column.done?

    card_column_hex(column.color) || COLUMN_NEUTRAL_HEX
  end

  def card_column_surface(column, direction: nil)
    accent = card_column_accent(column)
    return nil if accent.nil?

    tint = "color-mix(in srgb, #{accent} 7%, white)"
    stops = [ accent, "#{accent} 4px", "#{tint} 4px", tint ]
    "background-image: linear-gradient(#{[ direction, *stops ].compact.join(', ')})"
  end

  # Une URL que l'on accepte de poser dans un `href`, ou nil.
  #
  # `link_to` n'assainit pas sa destination : une valeur `javascript:…` venue
  # d'un import ou d'une saisie s'exécute au clic, dans la session de qui clique.
  # Le filtre est une liste BLANCHE de schémas — refuser `javascript:` au cas par
  # cas laisse passer `data:`, `vbscript:` et les prochains.
  SCHEMAS_EXTERNES = %w[http https].freeze

  def safe_external_url(url)
    brute = url.to_s.strip
    return nil if brute.blank?

    uri = URI.parse(brute)
    SCHEMAS_EXTERNES.include?(uri.scheme) && uri.host.present? ? brute : nil
  rescue URI::InvalidURIError
    nil
  end

  # LE CHEMIN D'UNE SOUS-TÂCHE dans la liste de son porteur. Elle est imbriquée
  # sous une TÂCHE ou sous une CARTE — même contrôleur, deux routes — et
  # `shared/_subtask_list` se rend sous les deux : sans ce point unique, le
  # partial aurait porté un `if` de routage à chaque geste.
  def subtask_path_for(parent, subtask)
    parent.recordable_type == "Card" ? card_subtask_path(parent, subtask) : todo_subtask_path(parent, subtask)
  end
end
