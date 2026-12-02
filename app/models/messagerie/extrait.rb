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

  def fenetre(texte, mots, longueur: LONGUEUR)
    texte = texte.to_s.squish
    return texte if texte.length <= longueur

    debut = premier_mot(texte, mots).to_i
    debut = [ debut - longueur / 3, 0 ].max
    morceau = texte[debut, longueur]
    (debut.positive? ? "…#{morceau}" : morceau) + (debut + longueur < texte.length ? "…" : "")
  end

  # La position, dans le texte d'ORIGINE, du premier mot trouvé. Le texte est
  # replié caractère par caractère, et chaque morceau replié garde l'index de
  # son caractère : « œ » qui devient « oe » ne décale pas la fenêtre.
  def premier_mot(texte, mots)
    aiguilles = Array(mots).map { |m| plier(m.to_s.strip) }.reject(&:blank?)
    return nil if aiguilles.empty?

    replie = +""
    origine = []
    texte.each_char.with_index do |car, i|
      morceau = plier(car)
      morceau = car.downcase if morceau.empty?
      morceau.each_char { origine << i }
      replie << morceau
    end
    trouve = aiguilles.filter_map { |a| replie.index(a) }.min
    trouve && origine[trouve]
  end

  def plier(texte) = I18n.transliterate(texte).downcase
end
