module MessagerieHelper
  # Le brouillon du composer (2026-11-26) : la clé sous laquelle le navigateur
  # garde ce qu'on est en train d'écrire dans UNE conversation, pour le
  # retrouver après avoir fermé la Messagerie. Elle porte la personne (un poste
  # partagé ne montre pas le brouillon d'une autre) et la conversation.
  # Sans personne connectée, pas de clé : le composer n'écrit rien.
  def messaging_draft_key(kind, record)
    return unless Current.user && record&.id

    "my-semisto:messaging-draft:#{Current.user.id}:#{kind}:#{record.id}"
  end

  # L'extrait d'un résultat de la recherche dans un canal (#1446) : une fenêtre
  # du message centrée sur le premier mot trouvé, les mots surlignés. Le repérage
  # se fait sur le texte replié (accents et casse ignorés), comme la requête.
  def messagerie_extrait(texte, mots, longueur: 220)
    texte = texte.to_s.squish
    if texte.length > longueur
      replie = I18n.transliterate(texte).downcase
      debut = mots.filter_map { |mot| replie.index(I18n.transliterate(mot).downcase) }.min.to_i
      debut = [ debut - longueur / 3, 0 ].max
      morceau = texte[debut, longueur]
      texte = (debut.positive? ? "…#{morceau}" : morceau) + (debut + longueur < texte.length ? "…" : "")
    end
    highlight_unaccented(texte, mots)
  end

  # « Garder de côté » (2026-11-04) — les marques À TRAITER du lecteur, lues une
  # fois par requête : { [type, id] => id de la marque }. Hors requête (la
  # diffusion temps réel), `Current.user` est nul et rien n'est marqué.
  def messages_gardes
    @messages_gardes ||=
      if Current.user
        SavedMessage.open.where(user: Current.user).pluck(:message_type, :message_id, :id).to_h { |type, id, garde| [ [ type, id ], garde ] }
      else
        {}
      end
  end

  def message_garde_id(message) = messages_gardes[[ message.class.name, message.id ]]

  # L'entrée « Garder de côté » / « Ne plus garder de côté » du ··· d'un message.
  def garder_de_cote_item(message, testid:)
    if (garde = message_garde_id(message))
      button_to t("messagerie.gardes.retirer"), saved_message_path(garde), method: :delete, role: "menuitem",
                class: overflow_menu_item_class, form: { class: "block", data: { preserve_scroll: true } },
                data: { testid: testid, state: "on" }
    else
      button_to t("messagerie.gardes.garder"), saved_messages_path(kind: message.is_a?(PingMessage) ? "ping" : "campfire", message_id: message.id),
                method: :post, role: "menuitem",
                class: overflow_menu_item_class, form: { class: "block", data: { preserve_scroll: true } },
                data: { testid: testid, state: "off" }
    end
  end

  # Le repère « Gardé de côté » au-dessus du corps d'un message, pour le seul lecteur.
  def repere_garde(message)
    return unless message_garde_id(message)

    tag.span(class: "inline-flex items-center gap-1 font-semibold text-brand-700", data: { testid: "message-garde" }) do
      safe_join([ nav_icon("bookmark", size: 12, fill: "currentColor"), t("messagerie.gardes.repere") ])
    end
  end

  # Le chemin qui rouvre un message gardé DANS son canal : le salon autour de
  # la ligne (elle peut être ancienne), ou le fil quand la réponse y est restée.
  # `salons` (campfire_id => Recording) et `conversations` (id => conversation)
  # ne tiennent que ce que le lecteur peut encore ouvrir : nil sinon.
  def chemin_du_message_garde(message, salons:, conversations:)
    if message.is_a?(CampfireLine)
      salon = salons[message.campfire_id] or return nil
      if message.dans_le_flux?
        messagerie_salon_path(salon, autour: message.id, anchor: "campfire_line_#{message.id}")
      else
        messagerie_salon_fil_path(salon, message.thread_parent_id, anchor: "fil_campfire_line_#{message.id}")
      end
    else
      conversation = conversations[message.ping_conversation_id] or return nil
      if message.dans_le_flux?
        messagerie_ping_path(conversation, anchor: message.dom_id)
      else
        messagerie_ping_fil_path(conversation, message.thread_parent_id, anchor: "fil_#{message.dom_id}")
      end
    end
  end
end
