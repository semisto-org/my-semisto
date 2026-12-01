# ISC-1135/1139 (#1181) — la présentation d'une demande du Terranova Builder.
#
# Rien ici ne fabrique un libellé : tout sort de `config/locales/fr.yml`
# (`builder.*`), sans `default:` — un libellé manquant doit se VOIR, pas se
# déguiser en anglais humanisé.
module BuilderHelper
  ACCENT = "#5b5781".freeze

  def builder_accent = ACCENT

  # ISC-1141 (#1182) — CE QUE LE SHELL DÉPOSE POUR LA MODALE DE CAPTURE.
  #
  # La route et la lentille de la page COURANTE, posées sur le <body> des deux
  # layouts qui portent le lanceur. Le formulaire de dépôt arrive dans un Turbo
  # Frame : il ne connaît que SA propre route (`builder/requests#new`), pas
  # celle de la page d'où l'on a cliqué. Le shell, lui, la connaît — il la
  # dépose, le contrôleur Stimulus `builder-context` la lit.
  #
  # `controller_path` et non `params[:controller]` : le second peut être absent
  # d'un rendu hors requête (mailer, job), le premier est toujours vrai.
  def builder_shell_data
    { builder_route: "#{controller_path}##{action_name}", builder_interface: Current.interface }
  end

  # 🐛 Bug · 🎯 Besoin · 💡 Idée · ❓ Question — l'emoji EST le repère dans la
  # liste ; le mot dit ce que l'emoji ne peut pas dire seul.
  def builder_kind_emoji(kind) = t("builder.kinds.#{kind}.emoji")
  def builder_kind_label(kind) = t("builder.kinds.#{kind}.label")
  def builder_kind_help(kind)  = t("builder.kinds.#{kind}.help")

  def builder_status_label(status) = t("builder.statuses.#{status}")

  # La pastille de statut. Les couleurs disent l'avancement — gris tant qu'on
  # n'a rien décidé, vert quand c'est livré, rouge quand c'est refusé.
  STATUS_STYLES = {
    "new" => "bg-loam-50 text-loam-600 ring-loam-200",
    "considering" => "bg-humus-50 text-humus-700 ring-humus-200",
    "planned" => "bg-brand-50 text-brand-700 ring-brand-200",
    "in_progress" => "bg-brand-50 text-brand-700 ring-brand-300",
    "delivered" => "bg-feuille-50 text-feuille-700 ring-feuille-200",
    "declined" => "bg-danger-50 text-danger-700 ring-danger-100",
    "merged" => "bg-loam-50 text-loam-500 ring-loam-200"
  }.freeze

  def builder_status_pill(status)
    style = STATUS_STYLES.fetch(status, STATUS_STYLES["new"])
    tag.span(builder_status_label(status),
             class: "inline-flex items-center rounded-full px-2.5 py-0.5 text-xs font-semibold ring-1 ring-inset #{style}",
             data: { testid: "builder-status", status: status })
  end

  # ISC-1153 (#1183) — L'EXTRAIT D'UNE LIGNE DE LISTE : 140 caractères du corps,
  # en TEXTE. Le rich text rendu tel quel injecterait des <div>, des images et
  # des pièces jointes dans une ligne de tableau ; `to_plain_text` rend ce que
  # l'œil lirait, et la troncature se fait sur un mot entier (`separator`) pour
  # ne pas couper « perma… » au milieu.
  EXTRAIT_MAX = 140
  def builder_excerpt(demande)
    texte = demande.body&.to_plain_text.to_s.squish
    return nil if texte.blank?

    texte.truncate(EXTRAIT_MAX, separator: " ")
  end

  # ISC-1149 — LE LIBELLÉ D'UNE PASTILLE DE FILTRE ACTIF. Une pastille qui dirait
  # « bug » sans dire de quoi c'est la valeur ne se lit pas : « Type : Bug », si.
  def builder_filter_label(cle, valeur)
    case cle
    when "kind"   then "#{t("builder.filters.labels.kind")} : #{builder_kind_label(valeur)}"
    when "status" then "#{t("builder.filters.labels.status")} : #{builder_status_label(valeur)}"
    when "tag"    then "#{t("builder.filters.labels.tag")} : #{valeur}"
    when "screen" then "#{t("builder.filters.labels.screen")} : #{valeur}"
    else t("builder.filters.labels.#{cle}")
    end
  end

  # ISC-1149 — QUEL VIDE MONTRER. « Rien pour l'instant » est faux quand trois
  # filtres sont posés : ce qu'il faut dire alors, c'est qu'on peut en enlever un.
  def builder_empty_key(query)
    return "filtered" if query.filters.except("mine").any?
    return "mine" if query.filters["mine"]

    "all"
  end

  # ── ISC-1157 (#1184) — CE QUE LA LIGNE DE « HEY ! » AJOUTE ─────────────────
  #
  # DÉRIVÉ À L'AFFICHAGE, jamais figé dans la notification : une `Notification`
  # ne porte qu'un kind, un acteur et un recording. Un texte gelé au moment de
  # l'envoi mentirait dès le pas suivant — même raison que le motif d'annulation
  # (ISC-1043), qui se lit lui aussi sur la cible.
  #
  # Le dernier pas de statut FAIT FOI, y compris quand c'est une réouverture par
  # l'auteur : la phrase change alors de verbe, parce que ce n'est pas la même
  # nouvelle (« ça avance » / « ce n'est pas réglé »).
  def builder_status_notification(notification)
    return nil unless notification.kind == "builder_status"

    demande = notification.recording&.recordable
    return nil unless demande.is_a?(BuilderRequest)

    { status: builder_status_label(demande.status),
      reopened: demande.last_status_event&.action == "builder.reopened",
      declined: demande.declined?,
      delivered: demande.delivered?,
      note: builder_note_excerpt(demande.last_status_note) }
  end

  # Quatre-vingts caractères : de quoi reconnaître le mot sans transformer une
  # ligne de sidebar en paragraphe.
  NOTE_EXCERPT_MAX = 80
  def builder_note_excerpt(texte)
    propre = texte.to_s.squish
    return nil if propre.blank?

    propre.truncate(NOTE_EXCERPT_MAX, separator: " ")
  end

  # ── ISC-1160 — LE POINT DES NOUVEAUTÉS ─────────────────────────────────────
  #
  # Mémorisé par requête : le badge est rendu dans le sélecteur d'apps ET dans
  # la modale de capture, qui peuvent coexister sur la même page.
  def builder_news_count
    @builder_news_count ||= BuilderNews.unseen_count(Current.user)
  end

  def builder_news_badge_label(count) = BuilderNews.badge_label(count)

  # ── ISC-1164 — UN DÉLAI QUI SE LIT ─────────────────────────────────────────
  #
  # Des secondes brutes ne disent rien à personne. Sous une heure on parle en
  # minutes, sous deux jours en heures, au-delà en jours : c'est la maille à
  # laquelle chacune de ces durées se discute.
  def builder_duration(seconds)
    return t("builder.dashboard.none") if seconds.nil?

    if seconds < 1.hour
      t("builder.dashboard.duration.minutes", count: [ (seconds / 60.0).round, 1 ].max)
    elsif seconds < 2.days
      t("builder.dashboard.duration.hours", count: (seconds / 3600.0).round)
    else
      t("builder.dashboard.duration.days", count: (seconds / 86_400.0).round)
    end
  end

  def builder_kind_badge(kind)
    tag.span(class: "inline-flex items-center gap-1 text-xs font-semibold text-loam-600",
             data: { testid: "builder-kind", kind: kind }) do
      safe_join([ tag.span(builder_kind_emoji(kind), "aria-hidden": true), builder_kind_label(kind) ], " ")
    end
  end
end
