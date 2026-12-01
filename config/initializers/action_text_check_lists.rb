# Les listes de tâches du pad « Mes notes » (et de tout contenu Lexxy à venir)
# sérialisent leur état dans des ATTRIBUTS : `aria-checked` sur le li (la case,
# cochée ou non), `role="checkbox"` + `tabindex` (la sémantique), et
# `__lexicallisttype="check"` sur le ul (le marqueur que l'import DOM de Lexical
# relit en premier). Le gem lexxy étend déjà la liste blanche d'ActionText
# (video, table, style…) mais ignore ces quatre-là : sans eux, tout RENDU du
# corps (autre que l'éditeur, qui relit la valeur brute) rendrait des puces
# muettes à la place des cases.
#
# L'ordre des callbacks `on_load` entre le gem et nous n'est PAS garanti (vérifié :
# le nôtre part en premier ici). Chacun des deux repart donc de
# `sanitizer_allowed_attributes` — qui rend la liste déjà posée s'il y en a une,
# les défauts sinon — et AJOUTE : quel que soit l'ordre, l'union survit.
ActiveSupport.on_load(:action_text_content) do
  base = Class.new.include(ActionText::ContentHelper).new.sanitizer_allowed_attributes
  ActionText::ContentHelper.allowed_attributes = base + %w[ role aria-checked tabindex __lexicallisttype ]
end
