# ISC-1347 (#1274) — CE QUE DIT UNE LIGNE AVANT QU'ON LA LISE.
#
# Un rappel d'agenda, un nouveau document, une ligne de chat, une assignation et
# une transcription prête avaient la MÊME silhouette : un point de non-lu, un
# avatar, une phrase. Il fallait lire le verbe pour savoir de quoi il s'agissait.
# Décision de Michael (2026-09-17) : le TYPE passe devant l'acteur.
#
# La table ci-dessous est la SEULE source de ce rapport kind → { glyphe, famille }.
# Elle est EXHAUSTIVE par construction : `test/integration/notification_glyph_
# lint_test.rb` relève tous les kinds passés à `notify!` dans `app/` et toutes
# les clés `notifications.kinds.*`, et rougit si l'un d'eux manque ici. Pas de
# repli silencieux — c'est le piège déjà payé sur `SearchHelper::RECORDABLE_ICON`,
# où cinq types tombaient sur `external_link` sans que personne le voie.
module NotificationsHelper
  # Les TEINTES, par famille. Crans nommés du design-system (« Humus & Prune ») :
  # aucune couleur en dur, et le glyphe tient ≥ 3:1 sur sa tuile — mesuré par
  # `test/models/notification_family_contrast_test.rb`, comme les surfaces de la
  # sidebar (`SidebarSurfacesContrastTest`).
  #
  # `tuile` et `encre` sont des TOKENS (« loam-100 »), pas des classes : le banc
  # de contraste les résout dans `application.css`, si bien qu'un cran éclairci
  # fait rougir la mesure au lieu de laisser une valeur périmée dans un
  # commentaire. Les classes Tailwind sont dérivées à l'affichage.
  # Les classes sont écrites EN TOUTES LETTRES et non construites par
  # interpolation : Tailwind v4 lit les fichiers source pour savoir quels
  # utilitaires générer, et un `"bg-#{token}"` ne lui montre jamais la classe —
  # la tuile sortirait sans fond, en production seulement.
  FAMILLES = {
    "discussion" => { tuile: "loam-100",    encre: "loam-600",    classes: "bg-loam-100 text-loam-600" },
    "toi"        => { tuile: "brand-100",   encre: "brand-700",   classes: "bg-brand-100 text-brand-700" },
    "taches"     => { tuile: "feuille-100", encre: "feuille-700", classes: "bg-feuille-100 text-feuille-700" },
    "docs"       => { tuile: "lichen-200",  encre: "lichen-700",  classes: "bg-lichen-200 text-lichen-700" },
    "agenda"     => { tuile: "humus-100",   encre: "humus-700",   classes: "bg-humus-100 text-humus-700" },
    "suivi"      => { tuile: "success-100", encre: "success-700", classes: "bg-success-100 text-success-700" }
  }.freeze

  # Le glyphe d'un kind, et la famille dont il porte la teinte.
  #
  # Les glyphes viennent des deux jeux existants — `nav_icon`/`NAV_ICONS` et
  # `dash_icon`/`DASH_ICONS` — désignés par `[:nav, "campfire"]` / `[:dash,
  # "check-square"]`. Deux exceptions, autorisées par l'issue parce qu'aucun
  # existant ne disait la chose : `@` pour une mention et une main pour une
  # assignation, rendus par `NOTIF_ICONS` ci-dessous.
  GLYPHES = {
    # ── Discussion : quelqu'un a pris la parole ──────────────────────────────
    "comment"                     => [ "discussion", :nav,  "comment" ],
    # Michael, 2026-11-16 : un message publié n'est pas une ligne de la
    # Messagerie. La bulle ronde ressemblait à son icône ; la bulle
    # rectangulaire à lignes de texte dit « un message écrit ».
    "message"                     => [ "discussion", :notif, "message" ],
    "chat"                        => [ "discussion", :nav,  "campfire" ],
    "boost"                       => [ "discussion", :nav,  "star" ],
    # ── Toi : ça te vise NOMMÉMENT ──────────────────────────────────────────
    "mention"                     => [ "toi",        :notif, "mention" ],
    "assignment"                  => [ "toi",        :notif, "assignment" ],
    "mail_message"                => [ "discussion", :notif, "message" ],
    "mail_received"               => [ "toi",        :notif, "message" ],
    "mail_reminder"               => [ "toi",        :dash, "calendar" ],
    "follow_up"                   => [ "toi",        :dash, "calendar" ],
    "mail_unsent"                 => [ "toi",        :dash, "calendar" ],
    "mail_review"                 => [ "toi",        :notif, "assignment" ],
    "mail_reviewed"               => [ "toi",        :dash, "check-square" ],
    "mail_review_sent"            => [ "discussion", :notif, "message" ],
    "checkin"                     => [ "toi",        :nav,  "questionnaire" ],
    # ── Tâches ──────────────────────────────────────────────────────────────
    "todo_added"                  => [ "taches",     :nav,  "todoset" ],
    "todo_completed"              => [ "taches",     :dash, "check-square" ],
    "subtask_added"               => [ "taches",     :nav,  "todoset" ],
    "subtask_completed"           => [ "taches",     :dash, "check-square" ],
    "card_added"                  => [ "taches",     :nav,  "card_table" ],
    # ── Docs & fichiers ─────────────────────────────────────────────────────
    "document"                    => [ "docs",       :nav,  "document" ],
    "cloud_link"                  => [ "docs",       :nav,  "external_link" ],
    "vault_archive"               => [ "docs",       :nav,  "vault" ],
    "hub_export_ready"            => [ "docs",       :dash, "archive" ],
    # La transcription d'un FICHIER produit un document : elle vit avec les
    # docs, pas avec l'agenda — contrairement à celle d'une réunion.
    "upload_transcript_ready"     => [ "docs",       :nav,  "document" ],
    "upload_transcript_failed"    => [ "docs",       :nav,  "paperclip" ],
    "upload_transcript_unavailable" => [ "docs",     :nav,  "paperclip" ],
    # ── Agenda ──────────────────────────────────────────────────────────────
    # Michael, 2026-11-16 : un rappel porte le calendrier de l'Agenda de la
    # My Bar (`dash_icon("calendar")`), pas la cloche des notifications. Même
    # objet, même icône, partout dans l'interface.
    "reminder"                    => [ "agenda",     :dash, "calendar" ],
    "cancelled"                   => [ "agenda",     :dash, "calendar" ],
    "reinstated"                  => [ "agenda",     :dash, "calendar" ],
    "meeting_topics"              => [ "agenda",     :nav,  "schedule" ],
    "meeting_tasks"               => [ "agenda",     :nav,  "schedule" ],
    "agenda_proposal"             => [ "agenda",     :nav,  "schedule" ],
    "agenda_proposal_accepted"    => [ "agenda",     :nav,  "schedule" ],
    "agenda_proposal_postponed"   => [ "agenda",     :nav,  "calendar" ],
    "agenda_proposal_discarded"   => [ "agenda",     :nav,  "schedule" ],
    "agenda_proposal_refused"     => [ "agenda",     :nav,  "schedule" ],
    "meeting_minutes"             => [ "agenda",     :dash, "notebook" ],
    "transcript_ready"            => [ "agenda",     :nav,  "video" ],
    "transcript_failed"           => [ "agenda",     :nav,  "video" ],
    "transcript_unavailable"      => [ "agenda",     :nav,  "video" ],
    # ── Suivi : l'état d'une chose a bougé ──────────────────────────────────
    "hill_chart"                  => [ "suivi",      :nav,  "reporting" ],
    # Weekly Academy 2026-12-16 : une nouvelle inscription à une session.
    "registration"                => [ "suivi",      :nav,  "participant_list" ],
    "created"                     => [ "suivi",      :nav,  "activity" ],
    "updated"                     => [ "suivi",      :nav,  "pencil" ]
  }.freeze

  # Les deux glyphes NEUFS, autorisés par l'issue parce qu'aucun des deux jeux
  # existants ne disait la chose : l'arobase d'une mention, et la main d'une
  # assignation (« c'est pour toi »).
  NOTIF_ICONS = {
    "message" => %(<path d="M4 5a2 2 0 0 1 2-2h12a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H9l-5 4z"/><path d="M8 8h8M8 12h5"/>),
    "mention" => %(<circle cx="12" cy="12" r="4"/><path d="M16 8v5a3 3 0 0 0 6 0v-1a10 10 0 1 0-4 8"/>),
    "assignment" => %(<path d="M9 11V6.5a1.5 1.5 0 0 1 3 0V11"/><path d="M12 11V5.5a1.5 1.5 0 0 1 3 0V11"/><path d="M15 11V7.5a1.5 1.5 0 0 1 3 0V13a7 7 0 0 1-7 7h-.5a6 6 0 0 1-4.4-1.9L4 16.2a1.5 1.5 0 0 1 2.2-2L9 17"/>)
  }.freeze

  # La famille d'un kind. `nil` quand le kind est inconnu — c'est le lint, et
  # non un repli muet, qui traite ce cas.
  def notification_family(kind) = GLYPHES[kind.to_s]&.first

  # Le pictogramme d'un kind, prêt à poser. Le repli `record` de `nav_icon` ne
  # sert que de filet : le lint garantit qu'aucun kind vivant n'y tombe.
  def notification_glyph(kind, size: 16)
    _famille, jeu, nom = GLYPHES[kind.to_s] || [ nil, :nav, "record" ]
    case jeu
    when :dash  then dash_icon(nom, size: size)
    when :notif then notif_icon(nom, size: size)
    else nav_icon(nom, size: size)
    end
  end

  def notif_icon(name, size: 16)
    paths = NOTIF_ICONS[name.to_s].to_s
    raw %(<svg width="#{size}" height="#{size}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">#{paths}</svg>)
  end

  # Les classes de la TUILE de famille : teinte de fond + encre du glyphe.
  def notification_family_classes(kind)
    (FAMILLES[notification_family(kind)] || FAMILLES["discussion"])[:classes]
  end

  # Le nom lisible de la famille — il sert le `title` et le lecteur d'écran, de
  # sorte que « ce dont il s'agit » soit dit aussi à qui ne voit pas la tuile.
  def notification_family_label(kind)
    t("notifications.familles.#{notification_family(kind) || 'discussion'}")
  end

  # Michael, 2026-11-16 — « Nouveautés pour toi » groupées PAR PROJET. Les
  # notifications arrivent déjà triées de la plus récente à la plus ancienne :
  # `group_by` garde l'ordre de première apparition, donc le projet qui a bougé
  # en dernier passe en tête. Rend des triplets [clé, projet, notifications].
  def notification_groups(notifications)
    notifications.group_by(&:group_key).map { |key, liste| [ key, liste.first.recording&.bucket, liste ] }
  end

  # ISC-1348 — L'HEURE RELATIVE. « il y a 5 min » se lit sans soustraction ;
  # « 21 sep 14:32 » demande de savoir quel jour on est. Au-delà d'une semaine
  # le relatif perd son sens (« il y a 23 jours ») et la date reprend la main.
  #
  # Calculé DEPUIS `n`, jamais depuis le contexte de requête (#804) : la ligne
  # est aussi rendue hors requête par la diffusion Turbo.
  def notification_relative_time(moment)
    return "" if moment.blank?

    maintenant = Time.current
    ecart = maintenant - moment
    return t("ui.notif_time_now") if ecart < 60

    if moment.to_date == maintenant.to_date - 1
      t("ui.notif_time_yesterday", heure: l(moment, format: :heure))
    elsif ecart < 7.days && ecart >= 0
      t("ui.notif_time_ago", duree: distance_of_time_in_words(moment, maintenant))
    else
      l(moment, format: :short)
    end
  end
end
