# Un montant tapé par quelqu'un, en euros, lu en cents.
#
# « 12,50 », « 12.50 », « 1 234,56 », « 12.345,67 », « 1,234.56 » et « 12 € »
# se lisent tous. Quand la virgule et le point sont là ensemble, le dernier des
# deux sépare les décimales et l'autre sépare les milliers ; une virgule seule
# sépare les décimales ; plusieurs points sans virgule séparent les milliers.
# Ce qui ne se lit pas rend nil, jamais 0 : à l'appelant de le refuser.
module MontantSaisi
  ESPACES = /[[:space:]  €]/

  module_function

  def cents(valeur)
    return (BigDecimal(valeur.to_s) * 100).round.to_i if valeur.is_a?(Numeric)
    texte = valeur.to_s.gsub(ESPACES, "")
    return nil if texte.empty?
    texte = normaliser(texte)
    return nil unless texte&.match?(/\A-?\d+(\.\d+)?\z/)
    (BigDecimal(texte) * 100).round.to_i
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
