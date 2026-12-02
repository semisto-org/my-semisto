# Un montant tapé par quelqu'un, en euros, lu en cents.
#
# « 12,50 », « 12.50 », « 1 234,56 », « 12.345,67 », « 1,234.56 » et « 12 € »
# se lisent tous. Quand la virgule et le point sont là ensemble, le dernier des
# deux sépare les décimales et l'autre sépare les milliers ; une virgule seule
# sépare les décimales ; plusieurs points sans virgule séparent les milliers.
# Deux décimales au plus : « 1.234 » ou « 12,345 » ne sont pas des centimes
# arrondis, ils ne se lisent pas. Ce qui ne se lit pas rend nil, jamais 0 :
# à l'appelant de le refuser (voir `MontantsSaisis`).
module MontantSaisi
  ESPACES = /[[:space:]  €]/
  FORME = /\A-?\d+(\.\d{1,2})?\z/

  module_function

  def cents(valeur)
    return numerique(valeur) if valeur.is_a?(Numeric)
    texte = valeur.to_s.gsub(ESPACES, "")
    return nil if texte.empty?
    texte = normaliser(texte)
    return nil unless texte&.match?(FORME)
    (BigDecimal(texte) * 100).to_i
  end

  # Une valeur JSON (12.5, 1234) : deux décimales au plus, comme au clavier.
  def numerique(valeur)
    return nil if valeur.is_a?(Float) && !valeur.finite?
    centimes = BigDecimal(valeur.to_s) * 100
    centimes.frac.zero? ? centimes.to_i : nil
  end

  def lisible?(valeur) = valeur.blank? || !cents(valeur).nil?

  def normaliser(texte)
    virgule, point = texte.rindex(","), texte.rindex(".")
    if virgule && point
      virgule > point ? texte.delete(".").tr(",", ".") : texte.delete(",")
    elsif virgule
      texte.count(",") == 1 ? texte.tr(",", ".") : nil
    elsif point && texte.count(".") > 1
      texte.delete(".")
    else
      texte
    end
  end
end
