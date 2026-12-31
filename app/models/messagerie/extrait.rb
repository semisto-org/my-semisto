# L'extrait d'un résultat de la recherche dans une conversation (#1446) :
# une fenêtre du message qui commence environ un tiers avant le premier mot
# trouvé, avec « … » aux coupures. Le repérage se fait sur le texte replié
# (accents et casse ignorés), comme la requête.
#
# Partagé par l'écran v1 (`MessagerieHelper#messagerie_extrait`, qui y pose
# ensuite les <mark>) et par l'API v2 (`Messagerie::PourLApi#recherche`, dont
# le client surligne les mêmes mots).
module Messagerie::Extrait
  LONGUEUR = 220

  module_function

  def fenetre(text, words, longueur: LONGUEUR)
    text = text.to_s.squish
    return text if text.length <= longueur

    start = premier_mot(text, words).to_i
    start = [ start - longueur / 3, 0 ].max
    chunk = text[start, longueur]
    (start.positive? ? "…#{chunk}" : chunk) + (start + longueur < text.length ? "…" : "")
  end

  # La position, dans le texte d'ORIGINE, du premier mot trouvé. Le texte est
  # replié caractère par caractère, et chaque morceau replié garde l'index de
  # son caractère : « œ » qui devient « oe » ne décale pas la fenêtre.
  def premier_mot(text, words)
    needles = Array(words).map { |m| plier(m.to_s.strip) }.reject(&:blank?)
    return nil if needles.empty?

    folded = +""
    origin = []
    text.each_char.with_index do |car, i|
      chunk = plier(car)
      chunk = car.downcase if chunk.empty?
      chunk.each_char { origin << i }
      folded << chunk
    end
    found = needles.filter_map { |a| folded.index(a) }.min
    found && origin[found]
  end

  def plier(text) = I18n.transliterate(text).downcase
end
