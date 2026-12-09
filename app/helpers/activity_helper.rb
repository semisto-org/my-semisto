# Rendu du journal d'activité (modèle `Event`). Motif partagé par le bloc
# « Activité du compte » de la home (projects/index) ET la page « Tout voir »
# (activity/index) — écrit une fois, hérité (invariant spine « écrit une fois »).
#
# Corrige le bug « a mis à jour Recording » : la cible d'un Event est parfois le
# `Recording` (via `record_event!`, `target: self`), parfois directement le
# recordable (ex. `Event.create!(target: message_board)`). Dans les deux cas on
# résout le TYPE réel du recordable (humanisé FR) + le TITRE de l'élément, plutôt
# que le nom de classe brut « Recording ».
module ActivityHelper
  TITLE_TRUNCATE = 60

  # Actions « auto-portées » : leur phrase FR intègre déjà la préposition et
  # enchaîne directement sur le TITRE (« a activé l'accès My Semisto de « Bastien » »).
  # On SAUTE alors le libellé de type générique (« le contact ») — redondant et
  # bancal après la préposition (« de le contact »). Ce sont les événements
  # portail / impersonation My Semisto : ils portent sur un contact nommé, le nom
  # du type n'apporte rien.
  #
  # #806 — `project_renamed` les rejoint : sa phrase nomme déjà le type
  # (« a renommé le projet ») et enchaîne sur le nom courant. Passer par le
  # libellé de type générique donnerait « a renommé le projet le projet ».
  #
  # ISC-1156 (#1184) — les deux actions de statut du Builder les rejoignent :
  # « a passé la demande à Planifié : » nomme déjà le type et enchaîne sur le
  # titre. Sans ça, la ligne aurait dit « a passé la demande à Planifié : la
  # demande « X » ».
  SELF_CONTAINED_ACTIONS = %w[
    my_semisto.impersonated
    my_semisto.portal_enabled
    my_semisto.portal_disabled
    project_renamed
    project_merged
    builder.status_changed
    builder.reopened
  ].freeze

  # ISC-941 — actions dont la phrase se suffit ENTIÈREMENT : ni type, ni titre.
  # Distinct de `SELF_CONTAINED_ACTIONS`, qui saute le type mais enchaîne sur le
  # titre. « Hill Chart mis à jour » nomme déjà l'objet, et l'instantané qui
  # porte l'événement n'a pas de titre : lui accoler le libellé de type donnerait
  # « Hill Chart mis à jour l'instantané », et le repli « sans titre » ferait
  # « Hill Chart mis à jour un élément ».
  STANDALONE_ACTIONS = %w[hill_charted].freeze

  # Phrase d'activité complète, hors acteur (rendu à part et stylé par la vue) :
  #   « a mis à jour le document « Guide de plantation » »
  #   « a créé la to-do « Commander les tuteurs » »
  #   « a mis à jour le tableau de messages »          (type sans titre)
  #   « a activé l'accès My Semisto de « Bastien » »    (action auto-portée)
  #   « Hill Chart mis à jour »                         (action complète à elle seule)
  #   « a mis à jour un élément »                       (cible disparue)
  # Retourne un fragment HTML sûr (le titre — donnée utilisateur — est échappé).
  def activity_summary(event)
    action         = activity_action_label(event)
    return safe_join([ action ]) if STANDALONE_ACTIONS.include?(event.action.to_s)

    self_contained = SELF_CONTAINED_ACTIONS.include?(event.action.to_s)
    label          = self_contained ? nil : activity_target_label(event) # « le document » | nil
    title          = activity_target_title(event)                        # « Guide… »      | nil

    parts = [ action ]
    if label.present?
      parts << label
    elsif title.blank?
      parts << t("activity.untitled") # cible disparue ET sans titre → « un élément »
    end

    sentence = safe_join(parts, " ")
    return sentence if title.blank?

    safe_join([ sentence, content_tag(:span, "« #{title} »", class: "italic") ], " ")
  end

  # Meilleure destination pour CONSULTER l'élément d'une activité (parité Basecamp
  # art. 1162 — chaque ligne d'activité est un lien vers son item). Résout la cible
  # de l'Event (Recording via `recordable_type`/`recordable_id` — pas de requête —
  # ou recordable direct) puis route :
  #   • Contact            → sa fiche Contacto (l'annuaire, PAS le bucket de stockage)
  #   • Message/Document/… → leur page dédiée (route clée par l'id du Recording)
  #   • sinon              → le projet (bucket) qui héberge l'élément
  # nil quand rien n'est routable (cible disparue sans bucket) → la vue ne lie pas.
  # Le même calcul, mais depuis un RECORDING plutôt qu'un Event : le résumé de
  # journée liste des objets touchés, pas des événements. Écrit une fois, appelé
  # des deux côtés — deux résolutions de chemin finiraient par diverger.
  #
  # #1040 — la cible n'est PAS toujours un Recording. Un boost atterrit aussi
  # sur une ligne de chat ou un message de ping (ISC-190), qui vivent hors
  # spine. Le cas est traité ICI, dans le helper existant, et pas chez
  # l'appelant : une seconde correspondance type → chemin recopiée dans une vue
  # finirait par diverger de celle-ci au premier outil livré — c'est exactement
  # ce qui est arrivé à `DEEP_LINKED_TYPES`, restée à six entrées pendant que
  # dix-neuf outils avaient déjà leur page.
  def activity_item_path_for(cible)
    return campfire_line_path_for(cible) if cible.is_a?(CampfireLine)
    return ping_message_path_for(cible) if cible.is_a?(PingMessage)

    return nil unless cible.respond_to?(:recordable_type)

    if cible.recordable_type == "Contact" && cible.recordable_id
      return contacto_contact_path(cible.recordable_id)
    end

    helper = EverythingHelper::DEEP_LINKED_TYPES[cible.recordable_type]
    return public_send(helper, cible) if helper

    cible.bucket ? project_path(cible.bucket) : nil
  end

  # L'ANCRE, et pas seulement l'écran. Un salon rend ses cent dernières lignes,
  # une conversation de ping son fil entier : atterrir en haut de la page laisse
  # chercher à la main le message qu'on venait justement voir. L'identifiant est
  # celui que les partials de ligne posent DÉJÀ sur leur nœud
  # (`campfire_lines/_line`, `ping_messages/_message`) — pas un second
  # vocabulaire d'ancres, qui se périmerait tout seul.
  #
  # `nil` quand le salon a disparu : la vue ne lie pas, plutôt que de lier à vide.
  #
  # L'ancre passe par le `dom_id` d'ActionView et non par le prédicat du modèle :
  # `CampfireLine#dom_id` est privé (il ne sert qu'à ses propres diffusions
  # Turbo), et les deux partials de ligne posent leur identifiant avec ce même
  # helper. Un seul vocabulaire d'ancres, celui qui est déjà dans le HTML.
  def campfire_line_path_for(ligne)
    salon = ligne.campfire&.recording
    salon ? Messagerie::Liens.salon(salon, message: ligne.id) : nil
  end

  def ping_message_path_for(message)
    conversation = message.ping_conversation
    conversation ? Messagerie::Liens.direct(conversation, message: message.id) : nil
  end

  def activity_item_path(event)
    target = event.target
    return contacto_contact_path(target) if target.is_a?(Contact)

    activity_item_path_for(target) || (event.bucket ? project_path(event.bucket) : nil)
  end

  # Contexte affiché sous la ligne (le projet où vit l'élément, façon Basecamp).
  # Exception : les recordables « de hub » (Contact) sont rangés dans le projet HQ
  # par simple commodité de stockage — afficher ce bucket (« HQ », « Base de
  # connaissances ») induit en erreur, car l'action n'a rien à voir avec la base de
  # connaissances. On montre alors leur outil réel : l'Annuaire.
  def activity_context_label(event)
    target = event.target
    type =
      if target.respond_to?(:recordable_type)
        target.recordable_type
      elsif target
        target.class.name
      end
    return t("activity.context.annuaire") if type == "Contact"

    event.bucket&.name
  end

  # Le nom compté d'un bloc « par sujet » : « 3 commentaires », « 2 mises à
  # jour », « 1 tâche ajoutée et 1 tâche terminée ».
  #
  # ISC-939 — un bloc qui MÊLE des actions les NOMME désormais, au lieu de
  # retomber sur le compte muet (« 2 activités »). Le compte muet disait qu'il
  # s'était passé quelque chose, jamais quoi : sur une tâche ajoutée puis
  # terminée le même jour — le cas le plus courant d'une liste de tâches — il ne
  # restait rien à lire. Chaque action garde son propre pluriel i18n et les
  # fragments se joignent par le connecteur de locale : le pluriel ne se fabrique
  # JAMAIS en collant un « s ».
  #
  # L'ordre est CHRONOLOGIQUE (le fil arrive du plus récent au plus ancien, on le
  # retourne) — « 1 tâche ajoutée et 1 tâche terminée » raconte l'histoire dans
  # son sens.
  #
  # Le nom peut dépendre du TYPE de la cible : « ajouter » se dit de tout, mais
  # une to-do ajoutée se lit « 1 tâche ajoutée ». Le bloc porte sur UN sujet —
  # donc un seul type — la question a toujours une réponse. Le compte générique
  # reste le dernier recours, pour un verbe qui ne se nominalise pas (« 3
  # transferts d'email dans » ne se dit pas).
  def activity_group_label(events)
    type = activity_target_type_key(events.first)
    noms = events.reverse.group_by { |e| e.action.to_s }
                 .map { |action, groupe| activity_action_noun(action, groupe.size, type) }

    noms.to_sentence(words_connector: ", ",
                     two_words_connector: t("activity.group.and"),
                     last_word_connector: t("activity.group.and"))
  end

  # Le nom compté d'UNE action, nuancé par le type de la cible quand la locale le
  # prévoit. Trois paliers, du plus précis au plus général : le nom du type
  # (« 2 tâches ajoutées »), le nom de l'action (« 2 ajouts »), le compte
  # générique (« 2 activités »).
  def activity_action_noun(action, count, type_key)
    generique = t("activity.group.#{action}", count: count,
                  default: t("activity.group.default", count: count))
    return generique if type_key.blank?

    t("activity.group.by_type.#{type_key}.#{action}", count: count, default: generique)
  end

  # Les acteurs d'un bloc, agrégés en une phrase : « Anne et Michael », puis
  # au-delà de trois, « Anne, Luc, Zoé et 2 autres » — un bloc n'est pas une
  # liste de présence, les premiers noms suffisent à l'attribution.
  GROUP_ACTORS_NAMED = 3

  def activity_group_actors(events)
    noms = events.map(&:actor).uniq.map(&:display_name)
    visibles = noms.first(GROUP_ACTORS_NAMED)
    reste = noms.size - visibles.size

    return "#{visibles.join(', ')} #{t('activity.group.more_actors', count: reste)}" if reste.positive?

    visibles.to_sentence(words_connector: ", ",
                         two_words_connector: t("activity.group.and"),
                         last_word_connector: t("activity.group.and"))
  end

  # Verbe conjugué FR de l'action. Fallback lisible pour une action non mappée.
  #
  # ISC-1156 (#1184) — certaines phrases ont besoin d'un morceau des `details` de
  # l'événement : « a passé la demande à **Planifié** ». L'interpolation est
  # passée à `t` plutôt que concaténée après coup, parce que la place du mot dans
  # la phrase est une affaire de LANGUE — en anglais elle ne serait pas au même
  # endroit, et une concaténation l'aurait figée en français pour toujours.
  def activity_action_label(event)
    t("activity.actions.#{event.action}", default: event.action.to_s.humanize(capitalize: false),
                                          **activity_action_interpolations(event))
  end

  # Ce que les `details` d'un événement offrent à sa phrase. Vide pour la quasi
  # totalité des actions — les clés inutilisées sont ignorées par I18n, donc
  # rien à déclarer action par action.
  def activity_action_interpolations(event)
    details = event.details
    return {} unless details.is_a?(Hash)

    cible = details["to"].presence
    return {} if cible.blank?

    { status: t("builder.statuses.#{cible}", default: cible) }
  end

  # Type humanisé FR précédé de son article : « le document », « la to-do »,
  # « l'événement ». nil quand la cible est absente / le type indéterminé.
  def activity_target_label(event)
    key = activity_target_type_key(event)
    return nil if key.blank?

    noun    = t("activerecord.models.#{key}", default: key.humanize(capitalize: false))
    article = t("activity.article.#{key}", default: "le")
    # « l' » s'élide sans espace ; « le / la / les » se séparent par une espace.
    article.end_with?("'") ? "#{article}#{noun}" : "#{article} #{noun}"
  end

  # Titre de l'élément visé (tronqué). nil si la cible n'a pas de titre.
  # #806 — un `Project` porte un `name`, pas un `title` : sans ce repli, tout
  # événement visant le projet lui-même se rendait sans le nommer (« a renommé
  # le projet », point), ce qui est exactement l'information qui manquait.
  def activity_target_title(event)
    target = event.target
    titre = target.try(:title).presence || (target.is_a?(Project) ? target.name : nil)
    titre.presence&.truncate(TITLE_TRUNCATE, omission: "…")
  end

  private

  # Clé i18n (snake_case) du type de la cible :
  #   • cible = Recording        → son `recordable_type` (« Document », « Todo »…)
  #   • cible = recordable direct → sa classe (« MessageBoard »…)
  #   • cible disparue           → `target_type` conservé sur l'Event, SAUF
  #     « Recording » (trop générique, on ne peut plus résoudre le recordable) → nil
  # nil = type indéterminé → fallback « un élément » côté helper.
  def activity_target_type_key(event)
    target = event.target
    type =
      if target.respond_to?(:recordable_type)
        target.recordable_type
      elsif target
        target.class.name
      elsif event.target_type != "Recording"
        event.target_type
      end
    type.to_s.underscore.presence
  end

  # ── #742 — « Mon activité » ────────────────────────────────────────────

  # L'EXTRAIT sous la phrase, relevé sur la capture du 19/08 : leur fil ne dit
  # pas seulement « Michael commented on … », il montre le commentaire dessous.
  # Une ligne d'activité sans son contenu oblige à ouvrir la page pour savoir
  # s'il s'est dit quelque chose — c'est-à-dire à faire le travail que le fil
  # devait épargner.
  #
  # Deux sources, dans cet ordre : le COMMENTAIRE que l'événement désigne
  # (`details["comment_id"]`, posé par `Recording#comment!`), sinon le corps de
  # la cible quand elle en porte un (message, document, tâche avec ses notes).
  # `nil` ailleurs : une complétion ou un déplacement n'ont rien à montrer, et
  # une ligne vide sous chaque geste serait du mobilier.
  EXCERPT_LENGTH = 180

  def activity_excerpt(event)
    texte = activity_excerpt_source(event)
    return nil if texte.blank?

    texte.truncate(EXCERPT_LENGTH, separator: " ")
  end

  def activity_excerpt_source(event)
    if (comment_id = event.details.is_a?(Hash) ? event.details["comment_id"] : nil)
      # Un commentaire mis à la corbeille ne prête plus son texte au fil.
      commentaire = Recording.where(recordable_type: "Comment").where.not(status: "trashed").find_by(id: comment_id)
      return rich_text_plain(commentaire&.recordable&.body)
    end
    return nil unless event.target.is_a?(Recording) && event.action.to_s == "created"

    # `notes` passe aussi par `rich_text_plain` : sur une tâche c'est un ActionText
    # (Sentry TERRANOVA-2026-11 — `truncate` sur un RichText, panneau en 500).
    rich_text_plain(event.target.recordable.try(:body)) || rich_text_plain(event.target.recordable.try(:notes))
  end

  # Le texte NU d'un corps ActionText. `to_plain_text` traverse les pièces
  # jointes sans les rendre — indispensable ici : un extrait qui embarquerait le
  # HTML d'une image dans un panneau de 320 px casserait le panneau.
  def rich_text_plain(body)
    return nil if body.blank?

    body.respond_to?(:to_plain_text) ? body.to_plain_text.squish.presence : body.to_s.squish.presence
  end

  # L'HEURE d'une ligne de « Mon activité ». Relevé du 19/08 : le récent est
  # RELATIF (« 2m ago »), le reste ABSOLU (« 7:09am »). Le relatif répond à « ça
  # vient de se passer ? » sans faire soustraire une heure ; passé le seuil, il
  # devient moins précis que l'heure elle-même (« il y a environ 5 heures » là où
  # « 7:09 » situe la journée).
  RELATIVE_WINDOW = 1.hour

  def activity_time_label(time)
    return t("ui.activity_now") if Time.current - time < 1.minute
    return t("ui.il_y_a_x", duration: time_ago_in_words(time)) if Time.current - time < RELATIVE_WINDOW

    # `%H:%M` et non un format i18n : les trois formats d'heure livrés portent
    # tous une date. Ici la date est déjà écrite au-dessus, dans le badge du jour.
    time.strftime("%H:%M")
  end

  # La case d'une tâche dans la liste d'une fournée (« a ajouté 2 tâches »).
  # Elle est DÉCORATIVE — on lit un fil, on n'y coche pas : le geste vit sur la
  # tâche. Elle dit l'état, et rien de plus.
  def activity_todo_checked?(recording)
    recording.is_a?(Recording) && recording.recordable.try(:completed?)
  end
end
