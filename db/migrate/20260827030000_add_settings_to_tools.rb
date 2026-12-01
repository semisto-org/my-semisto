# #825 — le socle des réglages PAR INSTANCE d'outil.
#
# Terranova permet déjà d'installer deux Calendriers ou deux Chats dans un
# projet (`Project#install_tool!` ne pose aucune unicité de `kind`), mais aucune
# instance n'avait de réglage propre : les deux se comportaient exactement
# pareil. Basecamp en a deux qui comptent — un second Chat n'abonne pas tout le
# projet, un second Calendrier peut n'afficher que les événements.
#
# Un `jsonb` plutôt qu'une colonne par réglage : les réglages sont peu nombreux,
# épars, et propres à un `kind`. Une colonne booléenne `show_dated_todos` serait
# NULL sur tous les Chats, et chaque réglage suivant coûterait une migration —
# alors que la liste des réglages est justement destinée à s'allonger (le
# périmètre de l'issue le dit : « d'autres réglages viendront sur ce socle »).
#
# `{}` par défaut et NOT NULL : les lectures sont des `settings.fetch(clé,
# défaut)`, donc aucune instance existante ne change de comportement — la
# migration est muette, exactement comme l'exige le dernier critère.
class AddSettingsToTools < ActiveRecord::Migration[8.1]
  def change
    add_column :tools, :settings, :jsonb, default: {}, null: false
  end
end
