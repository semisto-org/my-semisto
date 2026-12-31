# Un montant tapé par quelqu'un, en euros, lu en cents.
#
# « 12,50 », « 12.50 », « 1 234,56 », « 12.345,67 », « 1,234.56 » et « 12 € »
# se lisent tous. Quand la virgule et le point sont là ensemble, le dernier des
# deux sépare les décimales et l'autre sépare les milliers ; une virgule seule
# sépare les décimales ; plusieurs points sans virgule séparent les milliers.
# Deux décimales au plus : « 1.234 » ou « 12,345 » ne sont pas des centimes
# arrondis, ils ne se lisent pas. Ce qui ne se lit pas rend nil, jamais 0 :
# à l'appelant de le refuser (voir `EnteredAmounts`).
module EnteredAmount
  SPACES = /[[:space:]  €]/
  FORMAT = /\A-?\d+(\.\d{1,2})?\z/

  module_function

  def cents(value)
    return numeric_value(value) if value.is_a?(Numeric)
    text = value.to_s.gsub(SPACES, "")
    return nil if text.empty?
    text = normalize(text)
    return nil unless text&.match?(FORMAT)
    (BigDecimal(text) * 100).to_i
  end

  # Une valeur JSON (12.5, 1234) : deux décimales au plus, comme au clavier.
  def numeric_value(value)
    return nil if value.is_a?(Float) && !value.finite?
    cents = BigDecimal(value.to_s) * 100
    cents.frac.zero? ? cents.to_i : nil
  end

  def readable?(value) = value.blank? || !cents(value).nil?

  def normalize(text)
    comma, point = text.rindex(","), text.rindex(".")
    if comma && point
      comma > point ? text.delete(".").tr(",", ".") : text.delete(",")
    elsif comma
      text.count(",") == 1 ? text.tr(",", ".") : nil
    elsif point && text.count(".") > 1
      text.delete(".")
    else
      text
    end
  end
end
