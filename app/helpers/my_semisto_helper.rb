module MySemistoHelper
  # Parité §3 — greeting horaire : « Bonne nuit ! » <6h / « Bonjour ! » <12h /
  # « Bon après-midi ! » <18h / « Bonsoir ! ». Basé sur l'heure locale de l'app.
  def my_semisto_greeting(now = Time.current)
    key =
      if    now.hour < 6  then :night
      elsif now.hour < 12 then :morning
      elsif now.hour < 18 then :afternoon
      else  :evening
      end
    t("my_semisto.auth.greeting.#{key}")
  end

  # Prénom = premier mot du nom (fallback : partie locale de l'email).
  def my_semisto_first_name(member)
    raw = member&.name.presence || member&.email.to_s.split("@").first
    raw.to_s.split(/\s+/).first.presence || raw.to_s
  end

  # ── Avatar membre (ISC-278) ─────────────────────────────────────────────────
  # 10 couleurs hashées (parité annuaire : avatar OU initiales sur pastille). La
  # couleur est stable par membre (hash sur l'id, fallback sur l'email).
  MY_SEMISTO_AVATAR_COLORS = %w[
    #5B5781 #AFBD00 #B01A19 #EF9B0D #234766
    #2D6A4F #7A5C3E #3E7D8C #9B3B6A #566246
  ].freeze
  def my_semisto_avatar_color(member)
    key = member&.id || member&.email.to_s.bytes.sum
    MY_SEMISTO_AVATAR_COLORS[key.to_i % MY_SEMISTO_AVATAR_COLORS.size]
  end

  # Initiales (2 max) — nom, fallback première lettre de l'email, fallback « ? ».
  def my_semisto_initials(member)
    parts = member&.name.to_s.split(/[\s.@]+/).reject(&:blank?)
    (parts.first(2).map { |p| p[0] }.join.presence || member&.email.to_s[0] || "?").upcase
  end

  # Les entrées de nav du shell (ordre + accent + état « bientôt »). L'entrée
  # Semos est DÉSACTIVÉE (non cliquable), parité stricte : le wallet est factice.
  # « Mon profil » n'est PLUS une entrée de nav (bug Michael 2026-07-11) : elle vit
  # désormais dans le BLOC IDENTITÉ (avatar + nom), en bas de la sidebar/du panneau
  # mobile — voir `_identity.html.erb`.
  MY_SEMISTO_NAV = [
    { key: :home,      subpath: "/",          color: "#2D6A4F", enabled: true  },
    # `members_only` — VAGUE DEVIS : un porteur de jardin qui n'est PAS membre de
    # l'ASBL entre au portail par sa seconde porte (`Member#portal_reachable?`).
    # Il ne doit y voir que ce qui le concerne : l'annuaire des membres, l'Academy
    # et la pépinière ne sont pas à lui. Restreindre la nav est le minimum ; les
    # écrans eux-mêmes restent gardés par leurs propres règles.
    { key: :directory, subpath: "/directory", color: "#2D6A4F", enabled: true, members_only: true },
    { key: :academy,   subpath: "/academy",   color: "#B01A19", enabled: true, members_only: true },
    # 2026-10-23 — les carnets (PDF écrits par des membres), couleur Semisto.
    { key: :notebooks,   subpath: "/notebooks",   color: "#5B5781", enabled: true, members_only: true },
    # 2026-10-28 — la marketplace des membres (échanges en Semos ou en dons).
    { key: :marketplace, subpath: "/marketplace", color: "#5B5781", enabled: true, members_only: true },
    # 2026-11-03 — les missions des Food Forest Heroes (bénévolat).
    { key: :missions, subpath: "/missions", color: "#2D6A4F", enabled: true, members_only: true },
    # 2026-10-28 (Michael) — l'Espace formateur : n'apparaît QUE pour un membre
    # qui anime une activité Academy (`academy_trainer_only`).
    { key: :trainer,   subpath: "/trainer",     color: "#B01A19", enabled: true, members_only: true, academy_trainer_only: true },
    # P.2 — Pépinière (pôle pep #EF9B0D), insérée AVANT « Mes Semos (bientôt) »
    # qui reste la dernière entrée.
    # Semisto Experience (2026-10-08) — l'espace du formateur : n'apparaît QUE
    # pour un membre qui est formateur Experience invité (`trainer_only`).
    { key: :experience, subpath: "/experience", color: "#B01A19", enabled: true, members_only: true, trainer_only: true },
    # Refonte, étape 1 (Michael, 2026-10-14) — la pépinière est GELÉE : pas de
    # saison de vente prévue d'ici le printemps 2027. L'entrée quitte le menu ;
    # les pages, le panier et les commandes restent joignables par leur adresse.
    # Dégeler = remettre la ligne :
    # { key: :nursery, subpath: "/nursery", color: "#EF9B0D", enabled: true, members_only: true },
    # Base de données botanique — couleur du pôle design (artichaud) : c'est
    # l'outil de conception du membre, pas un catalogue de vente.
    # Refonte, étape 8 (Michael, 2026-10-18) — la base est GELÉE (`Plant::FreezeSwitch`) :
    # elle vit dans Semisto Terranova. L'entrée quitte le menu ; les fiches
    # restent joignables par leur adresse. Dégeler = remettre la ligne :
    # { key: :database,  subpath: "/database",  color: "#6d7a00", enabled: true, members_only: true },
    # V1.x T4 (D8) — « Mon jardin » : n'apparaît QUE pour un porteur de projet
    # design (`holder_only`). Une entrée qui mène au vide pour tous les autres
    # membres serait du bruit, pas une fonctionnalité.
    { key: :design,    subpath: "/designs",   color: "#6d7a00", enabled: true, holder_only: true },
    { key: :semos,     subpath: nil,          color: "#EF9B0D", enabled: false, members_only: true }
  ].freeze

  # Le bloc identité est-il ACTIF (on est sur /profile) ? Miroir de la logique de
  # `my_semisto_nav_active?` pour un lien profil hors nav.
  def my_semisto_profile_active?
    target = my_semisto_path("/profile")
    request.path == target || request.path.start_with?("#{target}/")
  end

  # Epic #355 — actif sur « Membre de l'association » (/membership) OU sur la fiche
  # détaillée d'une AG (/assemblies/:id), qui vit dans cet espace.
  def my_semisto_membership_active?
    [ my_semisto_path("/membership"), my_semisto_path("/assemblies") ].any? do |target|
      request.path == target || request.path.start_with?("#{target}/")
    end
  end

  def my_semisto_nav_items
    MY_SEMISTO_NAV
      .reject { |item| item[:holder_only] && !my_semisto_holder? }
      .reject { |item| item[:members_only] && !current_member&.asbl_member? }
      .reject { |item| item[:trainer_only] && !my_semisto_experience_trainer? }
      .reject { |item| item[:academy_trainer_only] && !my_semisto_academy_trainer? }
      .reject { |item| item[:key] == :academy && !my_semisto_trainings_entry? }
      .map { |item| item[:key] == :semos && my_semisto_semos_open? ? item.merge(SEMOS_NAV_OPEN) : item }
  end

  # « Mes Semos » s'allume dès que les Semos sont ouverts pour le membre (une
  # règle en vigueur dans un de ses hubs) ou qu'il a déjà un portefeuille. Tant
  # qu'aucun hub n'a de règle, l'entrée reste « bientôt », comme avant.
  SEMOS_NAV_OPEN = { enabled: true, subpath: "/semos", label_key: :semos_open }.freeze

  def my_semisto_semos_open?
    return @my_semisto_semos_open if defined?(@my_semisto_semos_open)
    @my_semisto_semos_open = current_member.present? && Semos::Wallet.hub_for(current_member).present?
  end

  # Le membre est-il formateur Semisto Experience (invité dans un hub) ?
  def my_semisto_experience_trainer?
    return @my_semisto_experience_trainer if defined?(@my_semisto_experience_trainer)
    @my_semisto_experience_trainer = ExperienceTrainer.for_member(current_member).exists?
  end

  # Le membre anime-t-il (ou a-t-il animé) une activité Academy ?
  def my_semisto_academy_trainer?
    return @my_semisto_academy_trainer if defined?(@my_semisto_academy_trainer)
    @my_semisto_academy_trainer = MySemisto::TrainerActivities.for(current_member).any?
  end

  # « Mes formations » est pour les participant·es : un formateur ne la voit que
  # s'il a aussi une inscription (`AccessibleActivities#beyond_training_any?`).
  def my_semisto_trainings_entry?
    !my_semisto_academy_trainer? || MySemisto::AccessibleActivities.for(current_member).beyond_training_any?
  end

  # Le membre porte-t-il au moins un projet design ? Résolu une fois par requête.
  def my_semisto_holder?
    return @my_semisto_holder if defined?(@my_semisto_holder)
    @my_semisto_holder = MySemisto::AccessibleDesigns.for(current_member).any?
  end

  # Actif si l'entrée correspond au chemin courant du portail (exact pour l'accueil,
  # préfixe pour les sections).
  def my_semisto_nav_active?(item)
    return false unless item[:enabled] && item[:subpath]
    target = my_semisto_path(item[:subpath])
    if item[:subpath] == "/"
      request.path == target
    else
      request.path == target || request.path.start_with?("#{target}/")
    end
  end

  # Icônes de nav (tracés Lucide, parité legacy : Home/Users/GraduationCap/User/
  # Wallet) — SVG inline stroke=currentColor, aucun asset/fetch externe.
  MY_SEMISTO_NAV_ICONS = {
    home:      "M3 9l9-7 9 7v11a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z M9 22V12h6v10",
    directory: "M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2 M22 21v-2a4 4 0 0 0-3-3.87 M16 3.13a4 4 0 0 1 0 7.75 M13 7a4 4 0 1 1-8 0 4 4 0 0 1 8 0",
    experience: "M7 20h10 M10 20c5.5-2.5.8-6.4 3-10 M9.5 9.4c1.1.8 1.8 2.2 2.3 3.7-2 .4-3.5.4-4.8-.3-1.2-.6-2.3-1.9-3-4.2 2.8-.5 4.4 0 5.5.8z M14.1 6a7 7 0 0 0-1.1 4c1.9-.1 3.3-.6 4.3-1.4 1-1 1.6-2.3 1.7-4.6-2.7.1-4 1-4.9 2z",
    academy:   "M21.42 10.92a1 1 0 0 0-.02-1.84L12.83 5.18a2 2 0 0 0-1.66 0L2.6 9.08a1 1 0 0 0 0 1.83l8.57 3.91a2 2 0 0 0 1.66 0z M22 10v6 M6 12.5V16a6 3 0 0 0 12 0v-3.5",
    profile:   "M19 21v-2a4 4 0 0 0-4-4H9a4 4 0 0 0-4 4v2 M16 7a4 4 0 1 1-8 0 4 4 0 0 1 8 0",
    nursery:   "M7 20h10 M10 20c5.5-2.5.8-6.4 3-10 M9.5 9.4c1.1.8 1.8 2.2 2.3 3.7-2 .4-3.5.4-4.8-.3-1.2-.6-2.3-1.9-3-4.2 2.8-.5 4.4 0 5.5.8z M14.1 6a7 7 0 0 0-1.1 4c1.9-.1 3.3-.6 4.3-1.4 1-1 1.6-2.3 1.7-4.6-2.7.1-4 1-4.9 2z",
    semos:     "M19 7V4a1 1 0 0 0-1-1H5a2 2 0 0 0 0 4h15a1 1 0 0 1 1 1v4h-3a2 2 0 0 0 0 4h3a1 1 0 0 0 1-1v-2a1 1 0 0 0-1-1 M3 5v14a2 2 0 0 0 2 2h15a1 1 0 0 0 1-1v-4",
    database:  "M3 6c0-1.7 4-3 9-3s9 1.3 9 3-4 3-9 3-9-1.3-9-3 M3 6v6c0 1.7 4 3 9 3s9-1.3 9-3V6 M3 12v6c0 1.7 4 3 9 3s9-1.3 9-3v-6",
    # « Mon jardin » (D8) — un arbre : c'est de SON terrain qu'il s'agit.
    notebooks:   "M12 7v14 M3 18a1 1 0 0 1-1-1V4a1 1 0 0 1 1-1h5a4 4 0 0 1 4 4 4 4 0 0 1 4-4h5a1 1 0 0 1 1 1v13a1 1 0 0 1-1 1h-6a3 3 0 0 0-3 3 3 3 0 0 0-3-3z",
    design:    "M12 22v-6 M12 16c-3.3 0-6-2.7-6-6a6 6 0 0 1 12 0c0 3.3-2.7 6-6 6 M9 10l3-3 3 3",
    # Espace formateur — un tableau de présentation.
    trainer:   "M2 3h20 M21 3v11a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V3 M7 21l5-5 5 5",
    # 2026-10-28 — la marketplace des membres : un panier.
    marketplace: "M15 11l-1 9 M19 11l-4-7 M2 11h20 M3.5 11l1.6 7.4a2 2 0 0 0 2 1.6h9.8a2 2 0 0 0 2-1.6l1.7-7.4 M4.5 15.5h15 M5 11l4-7 M9 11l1 9",
    # 2026-11-03 — les Food Forest Heroes : un arbre et sa couronne.
    missions: "M8 19a4 4 0 0 1-2.24-7.32A3.5 3.5 0 0 1 9 6.03V6a3 3 0 1 1 6 0v.04a3.5 3.5 0 0 1 3.24 5.65A4 4 0 0 1 16 19Z M12 19v3"
  }.freeze

  def my_semisto_nav_icon(key, size: 16)
    paths = MY_SEMISTO_NAV_ICONS.fetch(key.to_sym)
    content_tag(:svg, width: size, height: size, viewBox: "0 0 24 24", fill: "none",
                stroke: "currentColor", "stroke-width": "2",
                "stroke-linecap": "round", "stroke-linejoin": "round", "aria-hidden": "true") do
      safe_join(paths.split(" M").each_with_index.map { |d, i| tag.path(d: i.zero? ? d : "M#{d}") })
    end
  end

  # Logo Semisto (feuille) — SVG inline, aucun asset/fetch externe.
  def my_semisto_leaf(size: 40, stroke: "#F7F5F0", classes: "")
    content_tag(:svg, class: classes, width: size, height: size, viewBox: "0 0 24 24",
                fill: "none", stroke: stroke, "stroke-width": "1.7",
                "stroke-linecap": "round", "stroke-linejoin": "round", "aria-hidden": "true") do
      safe_join([
        tag.path(d: "M11 20A7 7 0 0 1 4 13C4 8 8 4 20 4C20 12 16 20 11 20Z"),
        tag.path(d: "M4 20C6 15 10 11 18 6")
      ])
    end
  end

  # ── Jeu d'icônes Lucide inline (stroke=currentColor, aucun asset/fetch externe) ──
  # Le contenu est un fragment SVG statique et de confiance (jamais d'entrée
  # utilisateur) → `html_safe` est sûr ici.
  MY_SEMISTO_ICONS = {
    heart:         %(<path d="M19 14c1.49-1.46 3-3.21 3-5.5A5.5 5.5 0 0 0 16.5 3c-1.76 0-3 .5-4.5 2-1.5-1.5-2.74-2-4.5-2A5.5 5.5 0 0 0 2 8.5c0 2.3 1.5 4.05 3 5.5l7 7Z"/>),
    sprout:        %(<path d="M7 20h10"/><path d="M10 20c5.5-2.5.8-6.4 3-10"/><path d="M9.5 9.4c1.1.8 1.8 2.2 2.3 3.7-2 .4-3.5.4-4.8-.3-1.2-.6-2.3-1.9-3-4.2 2.8-.5 4.4 0 5.5.8z"/><path d="M14.1 6a7 7 0 0 0-1.1 4c1.9-.1 3.3-.6 4.3-1.4 1-1 1.6-2.3 1.7-4.6-2.7.1-4 1-4.9 2z"/>),
    graduation_cap: %(<path d="M21.42 10.92a1 1 0 0 0-.02-1.84L12.83 5.18a2 2 0 0 0-1.66 0L2.6 9.08a1 1 0 0 0 0 1.83l8.57 3.91a2 2 0 0 0 1.66 0z"/><path d="M22 10v6"/><path d="M6 12.5V16a6 3 0 0 0 12 0v-3.5"/>),
    users:         %(<path d="M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2"/><circle cx="9" cy="7" r="4"/><path d="M22 21v-2a4 4 0 0 0-3-3.87"/><path d="M16 3.13a4 4 0 0 1 0 7.75"/>),
    user:          %(<path d="M19 21v-2a4 4 0 0 0-4-4H9a4 4 0 0 0-4 4v2"/><circle cx="12" cy="7" r="4"/>),
    wallet:        %(<path d="M19 7V4a1 1 0 0 0-1-1H5a2 2 0 0 0 0 4h15a1 1 0 0 1 1 1v4h-3a2 2 0 0 0 0 4h3a1 1 0 0 0 1-1v-2"/><path d="M3 5v14a2 2 0 0 0 2 2h15a1 1 0 0 0 1-1v-4"/>),
    sparkles:      %(<path d="M9.94 14.06A2 2 0 0 0 8.5 12.6l-5.6-1.44a.5.5 0 0 1 0-.96L8.5 8.76A2 2 0 0 0 9.94 7.3l1.44-5.6a.5.5 0 0 1 .96 0l1.44 5.6a2 2 0 0 0 1.44 1.46l5.6 1.44a.5.5 0 0 1 0 .96l-5.6 1.44a2 2 0 0 0-1.44 1.46l-1.44 5.6a.5.5 0 0 1-.96 0z"/><path d="M20 3v4"/><path d="M22 5h-4"/><path d="M4 17v2"/><path d="M5 18H3"/>),
    message_circle: %(<path d="M7.9 20A9 9 0 1 0 4 16.1L2 22Z"/>),
    calendar:      %(<path d="M8 2v4"/><path d="M16 2v4"/><rect width="18" height="18" x="3" y="4" rx="2"/><path d="M3 10h18"/>),
    calendar_clock: %(<path d="M21 7.5V6a2 2 0 0 0-2-2H5a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h4"/><path d="M16 2v4"/><path d="M8 2v4"/><path d="M3 10h6"/><circle cx="17" cy="16" r="5"/><path d="M17 14v2l1.5 1"/>),
    clock:         %(<circle cx="12" cy="12" r="10"/><polyline points="12 6 12 12 16 14"/>),
    arrow_left:    %(<path d="m12 19-7-7 7-7"/><path d="M19 12H5"/>),
    arrow_right:   %(<path d="M5 12h14"/><path d="m12 5 7 7-7 7"/>),
    map_pin:       %(<path d="M20 10c0 4.99-5.54 10.19-7.4 11.8a1 1 0 0 1-1.2 0C9.54 20.19 4 14.99 4 10a8 8 0 0 1 16 0"/><circle cx="12" cy="10" r="3"/>),
    utensils:      %(<path d="M3 2v7c0 1.1.9 2 2 2a2 2 0 0 0 2-2V2"/><path d="M7 2v20"/><path d="M21 15V2a5 5 0 0 0-5 5v6c0 1.1.9 2 2 2h3Zm0 0v7"/>),
    bed_double:    %(<path d="M2 20v-8a2 2 0 0 1 2-2h16a2 2 0 0 1 2 2v8"/><path d="M4 10V6a2 2 0 0 1 2-2h12a2 2 0 0 1 2 2v4"/><path d="M12 4v6"/><path d="M2 18h20"/>),
    backpack:      %(<path d="M4 10a4 4 0 0 1 4-4h8a4 4 0 0 1 4 4v10a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2z"/><path d="M8 10h8"/><path d="M8 18h8"/><path d="M9 6V4a2 2 0 0 1 2-2h2a2 2 0 0 1 2 2v2"/>),
    images:        %(<path d="M18 22H4a2 2 0 0 1-2-2V6"/><path d="m22 13-1.3-1.3a2.4 2.4 0 0 0-3.4 0L11 18"/><circle cx="12" cy="8" r="2"/><rect width="16" height="16" x="6" y="2" rx="2"/>),
    external_link: %(<path d="M15 3h6v6"/><path d="M10 14 21 3"/><path d="M18 13v6a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2h6"/>),
    chevron_down:  %(<path d="m6 9 6 6 6-6"/>),
    chevron_right: %(<path d="m9 18 6-6-6-6"/>),
    file_text:     %(<path d="M15 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V7z"/><path d="M14 2v4a2 2 0 0 0 2 2h4"/><path d="M10 9H8"/><path d="M16 13H8"/><path d="M16 17H8"/>),
    download:      %(<path d="M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4"/><polyline points="7 10 12 15 17 10"/><line x1="12" x2="12" y1="15" y2="3"/>),
    refresh:       %(<path d="M3 12a9 9 0 0 1 9-9 9.75 9.75 0 0 1 6.74 2.74L21 8"/><path d="M21 3v5h-5"/><path d="M21 12a9 9 0 0 1-9 9 9.75 9.75 0 0 1-6.74-2.74L3 16"/><path d="M8 16H3v5"/>),
    trash_2:       %(<path d="M3 6h18"/><path d="M19 6v14a2 2 0 0 1-2 2H7a2 2 0 0 1-2-2V6m3 0V4a2 2 0 0 1 2-2h4a2 2 0 0 1 2 2v2"/><line x1="10" x2="10" y1="11" y2="17"/><line x1="14" x2="14" y1="11" y2="17"/>),
    plus:          %(<path d="M5 12h14"/><path d="M12 5v14"/>),
    pen_line:      %(<path d="M12 20h9"/><path d="M16.376 3.622a1 1 0 0 1 3.002 3.002L7.368 18.635a2 2 0 0 1-.855.506l-2.872.838a.5.5 0 0 1-.62-.62l.838-2.872a2 2 0 0 1 .506-.854z"/>),
    x:             %(<path d="M18 6 6 18"/><path d="m6 6 12 12"/>),
    check:         %(<path d="M20 6 9 17l-5-5"/>),
    basket:        %(<path d="m15 11-1 9"/><path d="m19 11-4-7"/><path d="M2 11h20"/><path d="m3.5 11 1.6 7.4a2 2 0 0 0 2 1.6h9.8a2 2 0 0 0 2-1.6l1.7-7.4"/><path d="M4.5 15.5h15"/><path d="m5 11 4-7"/><path d="m9 11 1 9"/>),
    video:         %(<path d="m16 13 5.223 3.482a.5.5 0 0 0 .777-.416V7.87a.5.5 0 0 0-.752-.432L16 10.5"/><rect x="2" y="6" width="14" height="12" rx="2"/>),
    package:       %(<path d="M11 21.73a2 2 0 0 0 2 0l7-4A2 2 0 0 0 21 16V8a2 2 0 0 0-1-1.73l-7-4a2 2 0 0 0-2 0l-7 4A2 2 0 0 0 3 8v8a2 2 0 0 0 1 1.73z"/><path d="M12 22V12"/><polyline points="3.29 7 12 12 20.71 7"/>),
    badge_check:   %(<path d="M3.85 8.62a4 4 0 0 1 4.78-4.77 4 4 0 0 1 6.74 0 4 4 0 0 1 4.78 4.78 4 4 0 0 1 0 6.74 4 4 0 0 1-4.77 4.78 4 4 0 0 1-6.75 0 4 4 0 0 1-4.78-4.77 4 4 0 0 1 0-6.76Z"/><path d="m9 12 2 2 4-4"/>),
    mail:          %(<rect width="20" height="16" x="2" y="4" rx="2"/><path d="m22 7-8.97 5.7a1.94 1.94 0 0 1-2.06 0L2 7"/>),
    phone:         %(<path d="M22 16.92v3a2 2 0 0 1-2.18 2 19.79 19.79 0 0 1-8.63-3.07 19.5 19.5 0 0 1-6-6 19.79 19.79 0 0 1-3.07-8.67A2 2 0 0 1 4.11 2h3a2 2 0 0 1 2 1.72 12.84 12.84 0 0 0 .7 2.81 2 2 0 0 1-.45 2.11L8.09 9.91a16 16 0 0 0 6 6l1.27-1.27a2 2 0 0 1 2.11-.45 12.84 12.84 0 0 0 2.81.7A2 2 0 0 1 22 16.92z"/>),
    book_user:     %(<path d="M15 13a3 3 0 1 0-6 0"/><path d="M4 19.5v-15A2.5 2.5 0 0 1 6.5 2H19a1 1 0 0 1 1 1v18a1 1 0 0 1-1 1H6.5a1 1 0 0 1 0-5H20"/><circle cx="12" cy="8" r="2"/>),
    camera:        %(<path d="M14.5 4h-5L7 7H4a2 2 0 0 0-2 2v9a2 2 0 0 0 2 2h16a2 2 0 0 0 2-2V9a2 2 0 0 0-2-2h-3l-2.5-3z"/><circle cx="12" cy="13" r="3"/>),
    locate_fixed:  %(<line x1="2" x2="5" y1="12" y2="12"/><line x1="19" x2="22" y1="12" y2="12"/><line x1="12" x2="12" y1="2" y2="5"/><line x1="12" x2="12" y1="19" y2="22"/><circle cx="12" cy="12" r="7"/><circle cx="12" cy="12" r="3"/>),
    book_open:     %(<path d="M12 7v14"/><path d="M3 18a1 1 0 0 1-1-1V4a1 1 0 0 1 1-1h5a4 4 0 0 1 4 4 4 4 0 0 1 4-4h5a1 1 0 0 1 1 1v13a1 1 0 0 1-1 1h-6a3 3 0 0 0-3 3 3 3 0 0 0-3-3z"/>),
    search:        %(<circle cx="11" cy="11" r="8"/><path d="m21 21-4.3-4.3"/>),
    # Base de données botanique — le lexique visuel de la fiche : conditions de
    # culture, dimensions, étages, partage, filtres.
    sun:           %(<circle cx="12" cy="12" r="4"/><path d="M12 2v2M12 20v2M4.9 4.9l1.4 1.4M17.7 17.7l1.4 1.4M2 12h2M20 12h2M6.3 17.7l-1.4 1.4M19.1 4.9l-1.4 1.4"/>),
    droplet:       %(<path d="M12 22a7 7 0 0 0 7-7c0-2-1-3.9-3-5.5s-3.5-4-4-6.5c-.5 2.5-2 4.9-4 6.5S5 13 5 15a7 7 0 0 0 7 7z"/>),
    leaf:          %(<path d="M11 20A7 7 0 0 1 9.8 6.1C15.5 5 17 4.48 19 2c1 2 2 4.18 2 8 0 5.5-4.78 10-10 10z"/><path d="M2 21c0-3 1.85-5.36 5.08-6C9.5 14.52 12 13 13 12"/>),
    ruler:         %(<path d="M21.3 8.7 8.7 21.3a1 1 0 0 1-1.4 0l-4.6-4.6a1 1 0 0 1 0-1.4L15.3 2.7a1 1 0 0 1 1.4 0l4.6 4.6a1 1 0 0 1 0 1.4z"/><path d="m7.5 10.5 2 2M10.5 7.5l2 2M13.5 4.5l2 2M4.5 13.5l2 2"/>),
    snowflake:     %(<path d="M12 2v20M4.2 7l15.6 10M4.2 17 19.8 7"/><path d="m9 4 3 2 3-2M9 20l3-2 3 2"/>),
    layers:        %(<path d="m12 2 9 5-9 5-9-5z"/><path d="m3 12 9 5 9-5"/><path d="m3 17 9 5 9-5"/>),
    share:         %(<circle cx="18" cy="5" r="3"/><circle cx="6" cy="12" r="3"/><circle cx="18" cy="19" r="3"/><path d="m8.6 13.5 6.8 4M15.4 6.5l-6.8 4"/>),
    trash:         %(<path d="M3 6h18M8 6V4a1 1 0 0 1 1-1h6a1 1 0 0 1 1 1v2"/><path d="M19 6l-1 14a1 1 0 0 1-1 1H7a1 1 0 0 1-1-1L5 6"/>),
    filter:        %(<path d="M3 5h18l-7 8v6l-4 2v-8z"/>),
    expand:        %(<path d="M9 4H4v5M15 4h5v5M15 20h5v-5M9 20H4v-5"/>),
    thumbs_up:     %(<path d="M7 10v11H4a1 1 0 0 1-1-1v-9a1 1 0 0 1 1-1z"/><path d="M7 10l4.5-7a2 2 0 0 1 3.4 2l-1.4 5H19a2 2 0 0 1 2 2.4l-1.4 6A2 2 0 0 1 17.6 21H7"/>),
    database:      %(<path d="M3 6c0-1.7 4-3 9-3s9 1.3 9 3-4 3-9 3-9-1.3-9-3"/><path d="M3 6v6c0 1.7 4 3 9 3s9-1.3 9-3V6"/><path d="M3 12v6c0 1.7 4 3 9 3s9-1.3 9-3v-6"/>),
    list:          %(<line x1="8" x2="21" y1="6" y2="6"/><line x1="8" x2="21" y1="12" y2="12"/><line x1="8" x2="21" y1="18" y2="18"/><line x1="3" x2="3.01" y1="6" y2="6"/><line x1="3" x2="3.01" y1="12" y2="12"/><line x1="3" x2="3.01" y1="18" y2="18"/>),
    map:           %(<path d="M14.106 5.553a2 2 0 0 0 1.788 0l3.659-1.83A1 1 0 0 1 21 4.62v12.764a1 1 0 0 1-.553.894l-4.553 2.277a2 2 0 0 1-1.788 0l-4.212-2.106a2 2 0 0 0-1.788 0l-3.659 1.83A1 1 0 0 1 3 21.38V8.618a1 1 0 0 1 .553-.894l4.553-2.277a2 2 0 0 1 1.788 0z"/><path d="M15 5.764v15"/><path d="M9 3.236v15"/>),
    alert_triangle: %(<path d="m10.3 3.9-8 14A2 2 0 0 0 4 21h16a2 2 0 0 0 1.7-3.1l-8-14a2 2 0 0 0-3.4 0"/><path d="M12 9v4"/><path d="M12 17h.01"/>),
    calendar_range: %(<rect width="18" height="16" x="3" y="5" rx="2"/><path d="M8 3v4M16 3v4M3 11h18"/><path d="M7 15h4M13 18h4"/>),
    ruler_square:  %(<path d="M3 21h18M3 21V9l6-6h12v18"/><path d="M9 3v6H3"/>),
    tree:          %(<path d="M8 19a4 4 0 0 1-2.24-7.32A3.5 3.5 0 0 1 9 6.03V6a3 3 0 1 1 6 0v.04a3.5 3.5 0 0 1 3.24 5.65A4 4 0 0 1 16 19Z"/><path d="M12 19v3"/>),
    hand:          %(<path d="M18 11V6a2 2 0 0 0-4 0v5"/><path d="M14 10V4a2 2 0 0 0-4 0v2"/><path d="M10 10.5V6a2 2 0 0 0-4 0v8"/><path d="M18 8a2 2 0 1 1 4 0v6a8 8 0 0 1-8 8h-2c-2.8 0-4.5-.86-5.99-2.34l-3.6-3.6a2 2 0 0 1 2.83-2.82L7 15"/>),
    target:        %(<circle cx="12" cy="12" r="10"/><circle cx="12" cy="12" r="6"/><circle cx="12" cy="12" r="2"/>),
    arrow_up:      %(<path d="m5 12 7-7 7 7"/><path d="M12 19V5"/>),
    arrow_down:    %(<path d="M12 5v14"/><path d="m19 12-7 7-7-7"/>),
    printer:       %(<path d="M6 9V2h12v7"/><path d="M6 18H4a2 2 0 0 1-2-2v-5a2 2 0 0 1 2-2h16a2 2 0 0 1 2 2v5a2 2 0 0 1-2 2h-2"/><rect width="12" height="8" x="6" y="14"/>)
  }.freeze

  def my_semisto_icon(name, size: 20, css: nil, stroke_width: "1.8")
    content_tag(:svg, MY_SEMISTO_ICONS.fetch(name.to_sym).html_safe,
                class: css, width: size, height: size, viewBox: "0 0 24 24", fill: "none",
                stroke: "currentColor", "stroke-width": stroke_width,
                "stroke-linecap": "round", "stroke-linejoin": "round", "aria-hidden": "true")
  end

  # ── Lien WhatsApp du support Academy (+32 490 46 76 69) ──────────────────────
  # Le legacy pointait vers le numéro des 4 Sources (+32 470 12 34 56), corrigé
  # à la demande de Michael le 2026-10-24.
  MY_SEMISTO_WHATSAPP = "32490467669".freeze
  def my_semisto_whatsapp_url(message)
    "https://wa.me/#{MY_SEMISTO_WHATSAPP}?text=#{ERB::Util.url_encode(message.to_s)}"
  end

  # ── Formats de dates FR réutilisables ───────────────────────────────────────
  # Plage courte (cartes) : « 12 janv. – 15 janv. 2026 », date seule « 12 janv.
  # 2026 », ou « Dates non définies » si aucune borne.
  def my_semisto_date_range(start_date, end_date)
    s = start_date.presence
    e = end_date.presence
    return t("my_semisto.academy.dates_undefined") if s.nil? && e.nil?

    s ||= e
    e ||= s
    if s == e
      l(s, format: "%-d %b %Y")
    elsif s.year == e.year
      "#{l(s, format: '%-d %b')} – #{l(e, format: '%-d %b %Y')}"
    else
      "#{l(s, format: '%-d %b %Y')} – #{l(e, format: '%-d %b %Y')}"
    end
  end

  # Date longue FR d'un instant : « lundi 12 janvier 2026 ».
  def my_semisto_long_date(time)
    l(time.to_date, format: "%A %-d %B %Y")
  end

  # Dates d'une session (fiche) : date longue, + « → {fin} » si la session
  # s'étale sur plusieurs jours.
  def my_semisto_session_dates(entry)
    return nil if entry.starts_at.blank?

    if entry.ends_at.present? && entry.ends_at.to_date != entry.starts_at.to_date
      "#{my_semisto_long_date(entry.starts_at)} → #{my_semisto_long_date(entry.ends_at)}"
    else
      my_semisto_long_date(entry.starts_at)
    end
  end

  # Heure FR compacte : « 10h » ou « 10h30 ».
  def my_semisto_time(time)
    return nil if time.blank?

    time.min.zero? ? "#{time.hour}h" : format("%dh%02d", time.hour, time.min)
  end

  # « RDV {heure} · {lieu} » — seulement si un point de rendez-vous est renseigné.
  def my_semisto_session_meeting_point(entry)
    point = entry.meeting_point.presence
    return nil unless point

    time = entry.all_day ? nil : my_semisto_time(entry.starts_at)
    [ time, point ].compact.join(" · ")
  end

  # ── État temporel d'une session (ScheduleEntry) ─────────────────────────────
  # :undated (aucune date), :past (terminée), :ongoing (en cours aujourd'hui),
  # :upcoming (à venir). Une session sans heure de fin court jusqu'à la fin de sa
  # journée (parité legacy : « passée » quand la date de fin est < aujourd'hui).
  def my_semisto_session_state(entry, now = Time.current)
    # ISC-1038 (#1161) — ANNULÉE passe AVANT tous les autres états : une séance
    # annulée n'est ni « à venir », ni « en cours », ni « passée » — elle
    # n'aura pas lieu, et c'est la seule chose que la frise doit dire d'elle.
    return :cancelled if entry.cancelled?

    s = entry.starts_at
    return :undated if s.blank?

    e = entry.ends_at || s.end_of_day
    return :past    if e < now
    return :ongoing if s <= now

    :upcoming
  end

  # Compte à rebours FR (paliers parité §3). nil pour une session passée/sans date.
  def my_semisto_session_countdown(entry, now = Time.current)
    state = my_semisto_session_state(entry, now)
    return nil if state == :past || state == :undated || state == :cancelled
    return t("my_semisto.academy.countdown.ongoing") if state == :ongoing

    days = (entry.starts_at.to_date - now.to_date).to_i
    case days
    when ..0  then t("my_semisto.academy.countdown.today")
    when 1    then t("my_semisto.academy.countdown.tomorrow")
    when 2..6 then t("my_semisto.academy.countdown.days", count: days)
    when 7..13 then t("my_semisto.academy.countdown.next_week")
    when 14..44 then t("my_semisto.academy.countdown.weeks", count: (days / 7.0).round)
    else t("my_semisto.academy.countdown.months", count: (days / 30.0).round)
    end
  end

  # Eyebrow de la session vedette selon son état.
  def my_semisto_featured_eyebrow(state)
    key = { past: :eyebrow_past, ongoing: :eyebrow_ongoing }.fetch(state, :eyebrow_upcoming)
    t("my_semisto.academy.featured.#{key}")
  end

  # ── Classement d'une activité (Project kind:academy) en 3 sections ──────────
  # Statut terminé/annulé → Passées ; date de fin < aujourd'hui → Passées ; en
  # cours (aujourd'hui ∈ [début, fin]) → En cours ; sinon (y c. sans date) → À venir.
  def my_semisto_activity_bucket(activity, today = Date.current)
    return :past if activity.academy_cancelled? || activity.academy_status == "done" # #995

    s = activity.academy_first_day
    e = activity.academy_last_day
    if e && e < today
      :past
    elsif s && s <= today && (e.nil? || e >= today)
      :ongoing
    else
      :upcoming
    end
  end

  # Groupe + trie les activités en { ongoing:, upcoming:, past: } pour la liste.
  def my_semisto_group_activities(activities, today = Date.current)
    groups = { ongoing: [], upcoming: [], past: [] }
    activities.each { |a| groups[my_semisto_activity_bucket(a, today)] << a }
    far = Date.new(9999, 1, 1)
    groups[:ongoing].sort_by! { |a| a.academy_first_day || far }
    groups[:upcoming].sort_by! { |a| a.academy_first_day || far }
    groups[:past].sort_by! { |a| a.academy_last_day || Date.new(1, 1, 1) }
    groups[:past].reverse!
    groups
  end

  # Couleur de la pastille de statut (statuts Academio réels + fallback gris).
  MY_SEMISTO_STATUS_COLORS = {
    "idea" => "#a89f92", "planned" => "#EF9B0D", "published" => "#5A8C3A", "confirmed" => "#2D6A4F",
    "done" => "#5B5781", "cancelled" => "#B01A19"
  }.freeze
  def my_semisto_status_color(status) = MY_SEMISTO_STATUS_COLORS[status.to_s] || "#a89f92"

  # Libellé FR canonique du statut (réutilise les libellés Academio internes).
  def my_semisto_status_label(status)
    t("academio.status.#{status}", default: status.to_s.humanize)
  end

  # ── Documents de formation (ISC-266) ────────────────────────────────────────
  # Cycle des 5 couleurs de pôles pour l'icône FileText d'un document.
  MY_SEMISTO_DOC_COLORS = %w[#5B5781 #AFBD00 #B01A19 #EF9B0D #234766].freeze
  def my_semisto_doc_color(index) = MY_SEMISTO_DOC_COLORS[index.to_i % MY_SEMISTO_DOC_COLORS.size]

  # Taille de fichier en français : « 812 o », « 24 Ko », « 3,4 Mo ».
  def my_semisto_file_size(bytes)
    b = bytes.to_i
    if b < 1024
      "#{b} o"
    elsif b < 1_048_576
      "#{(b / 1024.0).round} Ko"
    else
      mo = (b / 1_048_576.0).round(1)
      "#{mo.to_s.sub('.', ',')} Mo"
    end
  end

  # Type de document en FR à partir du content-type (catégories grossières).
  def my_semisto_doc_type(content_type)
    key =
      case content_type.to_s
      when "application/pdf"                              then :pdf
      when %r{\Aimage/}                                   then :image
      when %r{word|msword|opendocument\.text}            then :word
      when %r{sheet|excel|csv|opendocument\.spreadsheet} then :sheet
      when %r{presentation|powerpoint}                   then :slides
      when %r{zip|compressed|tar|rar|7z}                 then :archive
      when %r{\Atext/}                                    then :text
      else :file
      end
    t("my_semisto.academy.documents.types.#{key}")
  end

  # Métadonnée « {type} · {taille} » d'un document (pièce jointe présente requise).
  def my_semisto_doc_meta(document)
    blob = document.file.blob
    return nil if blob.nil?

    "#{my_semisto_doc_type(blob.content_type)} · #{my_semisto_file_size(blob.byte_size)}"
  end

  # ── Covoiturage (ISC-272/273) ───────────────────────────────────────────────
  # 6 pays servis (parité §3). Le stockage est le CODE ; l'affichage le libellé FR.
  MY_SEMISTO_CARPOOL_COUNTRIES = %w[BE FR LU NL DE CH].freeze
  def my_semisto_carpool_country_options
    MY_SEMISTO_CARPOOL_COUNTRIES.map { |code| [ t("my_semisto.academy.carpooling.countries.#{code}"), code ] }
  end

  # Couleur de pastille du statut de covoiturage.
  MY_SEMISTO_CARPOOL_COLORS = { "none" => "#a89f92", "seeking" => "#EF9B0D", "offering" => "#2D6A4F" }.freeze
  def my_semisto_carpool_color(status) = MY_SEMISTO_CARPOOL_COLORS[status.to_s] || "#a89f92"

  # « {ville} ({CP}) — {pays si ≠ BE} » ou « Non renseigné » si aucune ville.
  def my_semisto_carpool_place(city:, postal:, country:)
    city = city.presence
    return t("my_semisto.academy.carpooling.not_set") if city.nil?

    place = postal.present? ? "#{city} (#{postal})" : city
    if country.present? && country != "BE"
      place += ", #{t("my_semisto.academy.carpooling.countries.#{country}", default: country)}"
    end
    place
  end

  # ── Annuaire (ISC-276/277) ──────────────────────────────────────────────────
  # Lettre de regroupement A→Z d'un membre : 1re lettre du nom (accents repliés,
  # É→E), fallback e-mail ; tout ce qui n'est pas [A-Z] tombe dans « # ».
  def my_semisto_directory_letter(member)
    raw = member.name.to_s.strip
    raw = member.email.to_s if raw.blank?
    ch  = I18n.transliterate(raw)[0].to_s.upcase
    ch.match?(/[A-Z]/) ? ch : "#"
  end

  # Groupe une liste (déjà triée par nom au niveau requête) en `[[lettre, membres]]`
  # ordonnés A→Z puis « # » en dernier. Le tri requête fait foi (ISC-213) ; on ne
  # fait que découper.
  def my_semisto_group_members(members)
    members
      .group_by { |m| my_semisto_directory_letter(m) }
      .sort_by { |letter, _| letter == "#" ? "￿" : letter }
  end

  # Couleur de la barre d'une activité suivie (fiche) : couleur du type si dispo,
  # sinon gris chaud (parité §3).
  def my_semisto_training_type_color(activity)
    activity.training_type&.color.presence || "#78716c"
  end

  # Payload JSON des membres géolocalisés, consommé par le contrôleur Stimulus de
  # la carte (épingles + popups). Aucune donnée d'un membre non opt-in n'y figure :
  # `members` vient déjà du scope annuaire. La position est celle de la COMMUNE
  # (`MemberDirectory.municipality_positions`, décision Michael 2026-12), jamais
  # celle du membre : ses coordonnées précises ne quittent pas le serveur.
  def my_semisto_map_members_json(members, positions = MemberDirectory.municipality_positions)
    data = members.filter_map do |m|
      municipality_position = MemberDirectory.position_of(m, positions)
      next if municipality_position.nil?

      {
        id:       m.id,
        name:     m.name.to_s,
        city:     m.city.to_s,
        bio:      m.bio_text,
        tags:     Array(m.expertise).first(3),
        # Compétences NORMALISÉES (toutes, minuscules) — alimentent le filtre par
        # compétence de la carte (masquer les épingles hors compétence choisie).
        skills:   my_semisto_normalized_skills(m),
        # 2026-11-04 — la carte par commune : on regroupe sur la commune (le
        # dernier morceau de la ville, « Les 4 Sources, Yvoir » → « Yvoir »).
        place:    my_semisto_municipality(m.city).to_s,
        # La clé de commune normalisée par le serveur : seule clé de regroupement.
        place_key: CommunePosition.key_for_city(m.city),
        search:   [ m.name, m.city, m.bio_text, Array(m.expertise).join(" ") ].join(" ").downcase,
        lat:      municipality_position[0],
        lng:      municipality_position[1],
        color:    my_semisto_avatar_color(m),
        initials: my_semisto_initials(m),
        avatar:   (m.avatar_image.attached? ? url_for(m.avatar_image) : nil),
        href:     my_semisto_directory_member_path(m)
      }
    end
    # Échappe <, >, & → \uXXXX : JSON valide et impossible de casser le <script>.
    ERB::Util.json_escape(data.to_json).html_safe
  end

  # 2026-11-04 — la commune d'un membre, telle qu'il l'a écrite : le dernier
  # morceau de sa ville (« Les 4 Sources, Yvoir » → « Yvoir »). La carte de
  # l'annuaire montre la commune, jamais l'adresse.
  def my_semisto_municipality(city)
    CommunePosition.municipality_of(city)
  end

  # Le nombre de communes distinctes (casse et accents ignorés).
  def my_semisto_municipalities_count(members)
    members.filter_map { my_semisto_municipality(_1.city) }.map { I18n.transliterate(_1).downcase }.uniq.size
  end

  # Compétences d'un membre, nettoyées et normalisées (strip + minuscules, sans
  # doublon ni vide). SEUL référentiel de comparaison du filtre par compétence :
  # carte, cartes membre et fiche partagent cette normalisation.
  def my_semisto_normalized_skills(member)
    Array(member.expertise).filter_map { |s| s.to_s.strip.downcase.presence }.uniq
  end

  # Les ~`limit` compétences les plus portées par `members` (barre de filtres
  # rapides de l'annuaire). Regroupe sur la forme normalisée mais garde un
  # libellé lisible (première casse rencontrée). Retourne des triplets
  # `[libellé, occurrences, clé_normalisée]` triés par fréquence ↓ puis alpha.
  def my_semisto_popular_skills(members, limit: 10)
    counts = Hash.new(0)
    labels = {}
    members.each do |m|
      Array(m.expertise).each do |raw|
        label = raw.to_s.strip
        next if label.blank?

        key = label.downcase
        counts[key] += 1
        labels[key] ||= label
      end
    end
    counts.sort_by { |key, count| [ -count, key ] }
          .first(limit)
          .map { |key, count| [ labels[key], count, key ] }
  end
end
