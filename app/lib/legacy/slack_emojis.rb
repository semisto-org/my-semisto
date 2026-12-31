# Les codes d'émoji de Slack (« :wink: », « :+1::skin-tone-2: ») ramenés au
# caractère qu'ils désignent. Slack les exporte tels quels dans le texte, et
# Terranova n'a rien pour les lire : sans ça, l'historique importé affiche
# « Merci :wink: » (Michael, 2026-10-05).
#
# La table `config/emoji_shortcodes.json` suit les noms de SLACK — ceux du jeu
# iamcal/emoji-data (paquet `emoji-datasource` 16.0.0) —, complétés des alias
# GitHub (gemoji 4.1.0) quand ils manquent. Un code inconnu (émoji maison de
# l'espace Slack) reste tel quel : on ne devine pas.
module Legacy::SlackEmojis
  TABLE = JSON.parse(File.read(Rails.root.join("config/emoji_shortcodes.json"))).freeze

  # Seuls les noms connus forment un code : « 10:30:wink: » ne doit pas avaler
  # « :30: » et rater le « :wink: » qui suit.
  CODE = /:(#{Regexp.union(TABLE.keys.sort_by { |k| -k.length })}):/

  def self.convert_names(texte) = texte.to_s.gsub(CODE) { TABLE.fetch(Regexp.last_match(1)) }
end
