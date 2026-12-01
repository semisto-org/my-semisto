# L'éditeur riche PARTAGÉ — la généralisation du pad « Mes notes » (mandat
# Michael 2026-08-17, parité basecamp.com/5 « All new text editor »).
#
# Chez eux, le nouvel éditeur (tables, Markdown, code coloré) n'est pas une
# feature d'un écran : c'est L'ÉDITEUR, partout — messages, documents,
# commentaires, notes de tâches, check-ins. Ici, ces surfaces rendent toutes
# `shared/_rich_editor` : une barre complète (shared/_editor_toolbar), un
# `<lexxy-editor>`, et rien d'autre à écrire par surface.
#
# Même mécanique que la barre du pad (NotesPadHelper) : commandes Lexxy,
# libellés français, icônes au trait. Les trois choses que ce module NE
# duplique PAS, à dessein :
#   - les libellés : les clés `ui.pad_format_*` disent déjà « Gras »,
#     « Citer », « Insérer un tableau » — les verbes d'édition sont les mêmes
#     partout, doubler les traductions serait entretenir deux vérités ;
#   - les icônes : `pad_format_icon` sait déjà les dessiner (PAD_ICONS +
#     FORMAT_ICONS du chat) ;
#   - la structure des boutons : même contrat que `pad_format_button`.
# Ce qu'il a en PROPRE : ses classes (`tn-editor-format-*`, habillées par
# rich_editor.css — l'habit d'un CHAMP de formulaire, pas d'un panneau) et ses
# testids (`editor-format-*`). Le pad et le chat, eux, ne bougent pas.
module RichEditorHelper
  # Même contrat que `chat_format_button`/`pad_format_button` — `name:` reste le
  # nom que `LexicalToolbarElement#updateButtonStates` interroge pour poser
  # `aria-pressed` et `disabled` (undo/redo), il ne suit pas notre clé i18n.
  def editor_format_button(key, command:, name: nil, icon: key, testid: nil, extra_class: nil, **attrs)
    libelle = t("ui.pad_format_#{key}")
    tag.button(pad_format_icon(icon),
      type: "button", name: name || key.to_s.dasherize,
      class: [ "lexxy-editor__toolbar-button", "tn-editor-format-button", extra_class ],
      title: libelle, aria: { label: libelle },
      data: { command: command, testid: testid || "editor-format-#{key.to_s.dasherize}" }, **attrs)
  end

  # Un item du panneau ··· : l'icône ET le libellé en toutes lettres — dans un
  # panneau, une icône seule ne dit plus rien.
  def editor_format_menu_item(key, command:, name: nil, icon: key, **attrs)
    libelle = t("ui.pad_format_#{key}")
    tag.button(safe_join([ pad_format_icon(icon, size: 16), tag.span(libelle) ]),
      type: "button", name: name || key.to_s.dasherize, role: "menuitem",
      class: "tn-editor-format-menu-item", title: libelle,
      data: { command: command, testid: "editor-format-#{key.to_s.dasherize}" }, **attrs)
  end
end
