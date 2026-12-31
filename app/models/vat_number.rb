# Administratio — le NUMÉRO DE TVA d'un tiers, écrit d'une seule façon (listing
# clients annuel, audit comptable 2026-10-20, priorité 5).
#
# Forme rangée : préfixe pays + chiffres, sans espace ni point — « BE0790631657 ».
# Ce qu'on accepte à la saisie : « BE 0790.631.657 », « be0790631657 », ou le
# seul numéro d'entreprise belge (« 0790.631.657 », et l'ancien format à neuf
# chiffres « 790631657 ») qui reçoit son « BE » et son zéro de tête.
#
# Validité : un numéro belge a dix chiffres, commence par 0 ou 1, et ses deux
# derniers chiffres sont la clé modulo 97 des huit premiers (97 − n mod 97). Un
# numéro étranger se contrôle sur la forme seulement (préfixe de deux lettres,
# 2 à 13 caractères) : le contrôle complet, c'est VIES.
#
# Le même calcul vit côté navigateur (`numero_tva_controller.js`) pour dire
# l'erreur pendant la frappe ; le modèle ne croit que lui-même.
module VatNumber
  FOREIGN_FORMAT = /\A[A-Z]{2}[0-9A-Z]{2,13}\z/
  BELGIAN_FORMAT = /\ABE[01]\d{9}\z/

  module_function

  def normalize(value)
    flat = value.to_s.upcase.gsub(/[^A-Z0-9]/, "")
    return nil if flat.empty?
    flat = "BE#{flat}" if flat.match?(/\A\d{9,10}\z/)
    flat = "BE0#{flat[2..]}" if flat.match?(/\ABE\d{9}\z/)
    flat
  end

  def valid?(value)
    number = normalize(value)
    return false if number.nil?
    return valid_belgian?(number) if number.start_with?("BE")
    number.match?(FOREIGN_FORMAT)
  end

  def belgian?(value) = normalize(value).to_s.start_with?("BE")

  # Les dix chiffres du numéro belge (ce qu'Intervat attend, sans « BE »).
  def belgian_figures(value) = normalize(value).to_s.delete_prefix("BE")

  def valid_belgian?(number)
    return false unless number.match?(BELGIAN_FORMAT)
    figures = number[2..]
    97 - (figures[0, 8].to_i % 97) == figures[8, 2].to_i
  end
end
