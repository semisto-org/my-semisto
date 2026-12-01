# La barre d'outils du bloc-notes « Mes notes » — la barre COMPLÈTE de leur pad
# (relevée sur le Basecamp de Michael le 2026-08-17) :
#
#   image · pièce jointe │ Gras · Italique · Barré · Titres ▾ · Surligneur ▾ ·
#   Lien │ Citation · Code · Liste à puces · Liste numérotée · Tableau · ···
#
# et DERRIÈRE le ··· , délibérément (leur barre les y range même quand la place
# ne manque pas) : le filet séparateur, Annuler, Refaire.
#
# Même mécanique que la barre du chat (ChatEditorHelper) : les commandes sont
# celles de Lexxy, les libellés sont les nôtres en français, les icônes au trait
# de `nav_icon`. Les icônes communes viennent de FORMAT_ICONS ; celles que le
# chat n'a pas vivent ici.
module NotesPadHelper
  PAD_ICONS = {
    "image"     => %(<rect x="3.5" y="5" width="17" height="14" rx="2"/><circle cx="9" cy="10" r="1.5"/><path d="M4.5 17.5l4.5-4.5 3 3 3.5-3.5 4 4"/>),
    "attach"    => %(<path d="M21.4 11.05l-9.19 9.19a6 6 0 0 1-8.49-8.49l9.19-9.19a4 4 0 0 1 5.66 5.66l-9.2 9.19a2 2 0 0 1-2.83-2.83l8.49-8.48"/>),
    # Le pot de peinture de LEUR bouton « Color highlight » : une goutte pleine
    # aurait fait la tache que la remise à zéro `fill: none` évite partout.
    "highlight" => %(<path d="M5 13.5 12.5 6l5 5-7.5 7.5a2.1 2.1 0 0 1-3 0l-2-2a2.1 2.1 0 0 1 0-3z"/><path d="M10 3.5 12.5 6M19.5 16.5s1.5 1.8 1.5 3a1.5 1.5 0 0 1-3 0c0-1.2 1.5-3 1.5-3z"/>),
    "table"     => %(<rect x="3.5" y="4.5" width="17" height="15" rx="1.5"/><path d="M3.5 9.5h17M3.5 14.5h17M12 4.5v15"/>),
    # La liste de tâches : une case cochée, pleine largeur — le geste (cocher)
    # plutôt que la structure (les lignes), déjà prise par les deux autres listes.
    "check_list" => %(<rect x="3.5" y="3.5" width="17" height="17" rx="4"/><path d="M8 12.4l2.7 2.7 5.3-6.2"/>),
    "divider"   => %(<path d="M4 12h16"/><path d="M8 6h8M10 18h4"/>),
    "undo"      => %(<path d="M8.5 6 4 10.5 8.5 15"/><path d="M4 10.5h10a5 5 0 0 1 0 10h-3"/>),
    "redo"      => %(<path d="M15.5 6 20 10.5 15.5 15"/><path d="M20 10.5H10a5 5 0 0 0 0 10h3"/>)
  }.freeze

  def pad_format_icon(key, size: 18)
    chemin = PAD_ICONS[key.to_s] || ChatEditorHelper::FORMAT_ICONS.fetch(key.to_s)
    raw %(<svg width="#{size}" height="#{size}" #{ChatEditorHelper::ICON_ATTRS}>#{chemin}</svg>)
  end

  # Même contrat que `chat_format_button` — `name:` reste le nom que
  # `LexicalToolbarElement#updateButtonStates` interroge pour poser
  # `aria-pressed` et `disabled` (undo/redo), il ne suit pas notre clé i18n.
  def pad_format_button(key, command:, name: nil, icon: key, testid: nil, extra_class: nil, **attrs)
    libelle = t("ui.pad_format_#{key}")
    tag.button(pad_format_icon(icon),
      type: "button", name: name || key.to_s.dasherize,
      class: [ "lexxy-editor__toolbar-button", "tn-pad-format-button", extra_class ],
      title: libelle, aria: { label: libelle },
      data: { command: command, testid: testid || "pad-format-#{key.to_s.dasherize}" }, **attrs)
  end

  # Un item du panneau ··· : l'icône ET le libellé en toutes lettres — dans un
  # panneau, une icône seule ne dit plus rien.
  def pad_format_menu_item(key, command:, name: nil, icon: key, **attrs)
    libelle = t("ui.pad_format_#{key}")
    tag.button(safe_join([ pad_format_icon(icon, size: 16), tag.span(libelle) ]),
      type: "button", name: name || key.to_s.dasherize, role: "menuitem",
      class: "tn-pad-format-menu-item", title: libelle,
      data: { command: command, testid: "pad-format-#{key.to_s.dasherize}" }, **attrs)
  end
end
