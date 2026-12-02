# La barre de mise en forme du composer de chat — #597.
#
# Relevé du DOM de LEUR salon le 2026-08-03 (compte 6223272, projet 47611043,
# salon 9970938537) : leur éditeur n'est pas Trix, c'est **Lexxy**. Leur barre
# (`lexxy-toolbar`) porte `gap: 2px`, `padding: 2px`, un filet du bas d'un pixel,
# et des boutons de classe `lexxy-editor__toolbar-button`, dans cet ordre :
# images/vidéo · fichiers · Gras · Italique · Barré · Souligné · dropdown
# « Text formatting » · dropdown « Color highlight » · dropdown « Link » ·
# Citation · Code · Liste à puces · Liste numérotée · Indenter · Désindenter ·
# tableau · alignement · annuler/refaire.
#
# On reprend leur MÉCANIQUE (les mêmes commandes Lexxy, la même densité, la
# barre repliée derrière le « A ») et on garde NOTRE identité : libellés
# français, icônes au trait de `nav_icon`, couleurs par tokens. Leur filet jaune
# `rgb(233,182,15)` sur fond `rgb(252,249,231)` est le LEUR — chez nous le filet
# et le fond viennent de `loam-*`.
#
# Ce qui n'est PAS repris, et pourquoi : l'upload depuis la barre (le trombone et
# le micro vivent déjà à droite du champ), le surligneur 7 couleurs, les
# tableaux, le filet horizontal, l'indentation et annuler/refaire — hors
# périmètre de l'issue. Les commandes existent dans Lexxy ; c'est la barre qui ne
# les propose pas.
module ChatEditorHelper
  # Les icônes de la barre, au même trait que `nav_icon` (24×24, `fill: none`,
  # `stroke: currentColor`, 1.6). Elles ne rejoignent pas `NAV_ICONS` : ce sont
  # des verbes d'édition, pas de la navigation, et rien d'autre ne s'en sert.
  FORMAT_ICONS = {
    "bold"        => %(<path d="M7 5h5.2a3.4 3.4 0 0 1 0 6.8H7z"/><path d="M7 11.8h6a3.6 3.6 0 0 1 0 7.2H7z"/>),
    "italic"      => %(<path d="M19 5h-7M12 19H5M15 5l-4 14"/>),
    "strike"      => %(<path d="M4 12h16"/><path d="M16.5 7.5C15.8 5.9 14.2 5 12 5 9.4 5 7.7 6.2 7.7 8c0 1.3.9 2.2 2.6 2.9"/><path d="M7.5 16.2C8.2 18 10 19 12.3 19c2.6 0 4.3-1.2 4.3-3 0-.6-.2-1.2-.6-1.6"/>),
    "underline"   => %(<path d="M7 4v6.5a5 5 0 0 0 10 0V4"/><path d="M5 20h14"/>),
    # Le « H » porte son chevron : c'est un DÉCLENCHEUR de panneau, pas une
    # commande. Chez eux le bouton « Text formatting » a le sien
    # (`lexxy-editor__toolbar-button--chevron`) ; sans lui, rien ne distingue à
    # l'œil un bouton qui agit d'un bouton qui ouvre.
    "heading"     => %(<path d="M5 5v14M14 5v14M5 12h9"/><path d="M17 15l2.5 2.5L22 15"/>),
    "heading_flat" => %(<path d="M6 5v14M18 5v14M6 12h12"/>),
    "paragraph"   => %(<path d="M11 5h7M15 5v14M11 5a3.5 3.5 0 0 0 0 7h4"/>),
    "clear"       => %(<path d="M5 5h11M11.5 5 9 15M6 19h7"/><path d="M15 13.5l5.5 5.5M20.5 13.5 15 19"/>),
    "link"        => %(<path d="M10.5 13.5a4.5 4.5 0 0 0 6.4 0l2.6-2.6a4.5 4.5 0 0 0-6.4-6.4l-1.3 1.3"/><path d="M13.5 10.5a4.5 4.5 0 0 0-6.4 0l-2.6 2.6a4.5 4.5 0 0 0 6.4 6.4l1.3-1.3"/>),
    # Deux guillemets, et pas le dessin du blockquote (un filet à gauche + des
    # lignes) : le premier jet le portait, et vu dans la page il se lisait comme
    # une TROISIÈME icône de liste, juste avant les deux vraies. Une icône qui
    # doit être expliquée n'est pas une icône.
    "quote"       => %(<path d="M9.5 7C7.3 7 5.5 8.6 5.5 10.7c0 1.9 1.5 3.3 3.3 3.3.4 0 .8-.1 1.1-.2 ) +
                    %(-.3 1.7-1.6 3.1-3.4 3.7"/><path d="M19 7c-2.2 0-4 1.6-4 3.7 0 1.9 1.5 3.3 3.3 3.3 ) +
                    %(.4 0 .8-.1 1.1-.2-.3 1.7-1.6 3.1-3.4 3.7"/>),
    "code"        => %(<path d="M9 8l-4.5 4L9 16M15 8l4.5 4L15 16"/>),
    "bullet_list" => %(<path d="M9 6h11M9 12h11M9 18h11"/><path d="M4.5 6h.01M4.5 12h.01M4.5 18h.01"/>),
    "number_list" => %(<path d="M9 6h11M9 12h11M9 18h11"/><path d="M3.5 4.8 4.8 4.2V8M3.4 15h2.2l-2.2 3h2.2"/><path d="M3.6 11.2c.1-.5.5-.8 1.1-.8.6 0 1 .4 1 .9 0 .8-2.1 1.4-2.1 2.7h2.2"/>),
    "more"        => %(<path d="M6 12h.01M12 12h.01M18 12h.01"/>)
  }.freeze

  ICON_ATTRS = %(viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.6" ) +
    %(stroke-linecap="round" stroke-linejoin="round" aria-hidden="true")

  def chat_format_icon(key, size: 18)
    raw %(<svg width="#{size}" height="#{size}" #{ICON_ATTRS}>#{FORMAT_ICONS.fetch(key.to_s)}</svg>)
  end

  # UN seul traitement de bouton pour toute la barre — la porte C compte les
  # traitements distincts d'une grappe de contrôles pairs, et deux dessins pour
  # des boutons qui font le même genre de chose, c'est ce qui se lit « pas
  # fini ». La classe Lexxy (`lexxy-editor__toolbar-button`) porte la mécanique,
  # la nôtre (`tn-chat-format-button`) porte l'habillage aux tokens.
  #
  # `name:` n'est pas décoratif et ne suit PAS notre clé i18n : c'est par lui que
  # `LexicalToolbarElement#updateButtonStates` retrouve le bouton pour poser son
  # `aria-pressed` quand le curseur entre dans du gras, une liste ou un lien. Les
  # noms qu'il interroge sont les siens — `strikethrough`, `format`,
  # `unordered-list`, `ordered-list` — là où nos clés sont `strike`, `heading`,
  # `bullet_list`, `number_list`. Un nom qui diverge ne casse rien de visible :
  # le bouton cesse simplement de dire s'il est actif.
  def chat_format_button(key, command:, name: nil, icon: key, label: nil, testid: nil, extra_class: nil, **attrs)
    libelle = label || t("ui.chat_format_#{key}")
    tag.button(chat_format_icon(icon),
      type: "button", name: name || key.to_s.dasherize,
      class: [ "lexxy-editor__toolbar-button", "tn-chat-format-button", extra_class ],
      title: libelle, aria: { label: libelle },
      data: { command: command, testid: testid || "chat-format-#{key.to_s.dasherize}" }, **attrs)
  end

  # Ce qu'on met dans l'éditeur quand on rouvre une ligne pour la corriger.
  #
  # Une ligne RICHE rend son `rich_body` — Lexxy sait relire le HTML canonique
  # d'ActionText. Une ligne ANCIENNE est du texte : on l'échappe et on la
  # découpe en paragraphes avant de la donner à un éditeur qui parse du HTML.
  # Sans cet échappement, un message contenant `<b>coucou</b>` — parfaitement
  # inoffensif tant qu'il est rendu par `chat_body`, qui échappe — deviendrait du
  # gras à la première correction, et son auteur perdrait ce qu'il avait écrit.
  def chat_edit_prefill(line)
    if line.rich_body?
      # Relecture de #24 : Lexxy rend les pièces du riche en ouvrant l'éditeur.
      # On le fait ici, une fois, pour qu'une pièce qui ne se rend pas (écrite
      # avant le tri de `PiecesRichesSures`) n'empêche pas la page de s'afficher :
      # on la signale et l'éditeur s'ouvre sur le texte miroir.
      begin
        return respond_to?(:render_custom_attachments_in, true) ? render_custom_attachments_in(line.rich_body).to_s : line.rich_body
      rescue StandardError => e
        Rails.error.report(e, handled: true, context: { record: "#{line.class.name}##{line.id}" })
      end
    end

    safe_join(line.body.to_s.split("\n", -1).map { |ligne| tag.p(ligne) })
  end

  # Un item de menu déroulant de la barre (les trois niveaux de titre, le retour
  # au paragraphe, l'effacement de mise en forme). Il porte son libellé EN
  # TOUTES LETTRES : dans un panneau, une icône seule ne dit plus rien.
  def chat_format_menu_item(key, command:, icon: key)
    libelle = t("ui.chat_format_#{key}")
    tag.button(safe_join([ chat_format_icon(icon, size: 16), tag.span(libelle) ]),
      type: "button", name: key.to_s.dasherize, role: "menuitem",
      class: "tn-chat-format-menu-item", title: libelle,
      data: { command: command, testid: "chat-format-#{key.to_s.dasherize}" })
  end
end
