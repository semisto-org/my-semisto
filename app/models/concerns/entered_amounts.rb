# Les montants saisis en euros d'un modèle (« 1 234,56 », « 12.345,67 », 12.5) :
# lus par `EnteredAmount`, jamais à 0 quand ils ne se lisent pas. Le setter garde
# la valeur précédente et note l'attribut ; la validation le refuse sous
# `montant_illisible`, si bien qu'une saisie ratée ne s'enregistre jamais.
#
#   def amount_euros=(value)
#     cents = read_amount(:amount_euros, value)
#     self.amount_cents = cents if cents
#   end
module EnteredAmounts
  extend ActiveSupport::Concern

  included do
    validate :readable_amounts
  end

  # Un montant illisible ne change aucune colonne : sans ceci, l'autosave d'un
  # parent (`lines_attributes` sur une pièce existante) sauterait la ligne sans
  # la valider, et la pièce s'enregistrerait avec l'ancien montant.
  def changed_for_autosave? = super || @unreadable_amounts.present?

  private

  # Les cents lus (0 pour une saisie vide), ou nil quand la valeur ne se lit pas.
  def read_amount(attribute, value)
    cents = value.blank? ? 0 : EnteredAmount.cents(value)
    @unreadable_amounts ||= Set.new
    cents.nil? ? @unreadable_amounts << attribute : @unreadable_amounts.delete(attribute)
    cents
  end

  def readable_amounts
    Array(@unreadable_amounts).each { |a| errors.add(a, :montant_illisible) }
  end
end
