# Les montants saisis en euros d'un modèle (« 1 234,56 », « 12.345,67 », 12.5) :
# lus par `MontantSaisi`, jamais à 0 quand ils ne se lisent pas. Le setter garde
# la valeur précédente et note l'attribut ; la validation le refuse sous
# `montant_illisible`, si bien qu'une saisie ratée ne s'enregistre jamais.
#
#   def amount_euros=(value)
#     cents = lire_montant(:amount_euros, value)
#     self.amount_cents = cents if cents
#   end
module MontantsSaisis
  extend ActiveSupport::Concern

  included do
    validate :montants_lisibles
  end

  # Un montant illisible ne change aucune colonne : sans ceci, l'autosave d'un
  # parent (`lines_attributes` sur une pièce existante) sauterait la ligne sans
  # la valider, et la pièce s'enregistrerait avec l'ancien montant.
  def changed_for_autosave? = super || @montants_illisibles.present?

  private

  # Les cents lus (0 pour une saisie vide), ou nil quand la valeur ne se lit pas.
  def lire_montant(attribut, valeur)
    cents = valeur.blank? ? 0 : MontantSaisi.cents(valeur)
    @montants_illisibles ||= Set.new
    cents.nil? ? @montants_illisibles << attribut : @montants_illisibles.delete(attribut)
    cents
  end

  def montants_lisibles
    Array(@montants_illisibles).each { |a| errors.add(a, :montant_illisible) }
  end
end
