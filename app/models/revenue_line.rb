# Administratio — une LIGNE d'une recette multi-taux : libellé + HT + taux de TVA.
# Exemple : vente shop = produit à 6 % + livraison à 21 %. La TVA de la ligne est
# calculée du HT et du taux ; la recette somme ses lignes (reprise du legacy
# `revenues.vat_6/vat_21`, en plus générique).
class RevenueLine < ApplicationRecord
  require "bigdecimal"
  require "bigdecimal/util"

  belongs_to :revenue, inverse_of: :lines
  include MontantsSaisis
  scope_regime :hub, via: :revenue # ISC-204

  before_validation :compute_vat

  validates :amount_excl_vat_cents, numericality: { only_integer: true }
  # Négative seulement dans une recette négative : la note de crédit (2026-10-29).
  validates :amount_excl_vat_cents, numericality: { greater_than_or_equal_to: 0 },
            unless: -> { revenue&.total_incl_vat_cents.to_i.negative? }
  # Taux valides = config du hub de la recette (+ exempt/intracom), comme la recette.
  validates :vat_rate, inclusion: { in: ->(line) { line.revenue&.hub&.vat_rate_options || [] } }

  # ── Montant en euros (saisie FR ; stockage en cents) ─────────────────────────
  # Arrondi TVA (2026-10-20) — le montant saisi est HT, ou TTC quand la pièce est
  # saisie TVA comprise (`revenue.vat_included`). Le TTC d'une ligne n'a pas de
  # colonne : c'est HT + TVA, que `compute_vat` garde égal au montant saisi.
  def amount_euros
    return nil unless amount_excl_vat_cents
    (vat_included? ? amount_excl_vat_cents + vat_cents.to_i : amount_excl_vat_cents) / 100.0
  end

  # Un montant illisible n'est jamais lu 0 : la ligne, et donc la recette,
  # refuse de s'enregistrer (`MontantsSaisis`).
  def amount_euros=(value)
    cents = lire_montant(:amount_euros, value)
    return if cents.nil?
    @entered_cents = cents
    self.amount_excl_vat_cents = cents
  end

  # API : le TTC de la ligne d'une pièce saisie TVA comprise.
  def total_incl_vat_cents=(value)
    @entered_cents = value.to_i
    self.amount_excl_vat_cents = @entered_cents
  end

  def vat_included? = revenue&.vat_included? || false

  private

  def compute_vat
    entered = @entered_cents
    @entered_cents = nil
    if vat_included?
      gross = entered || (amount_excl_vat_cents.to_i + vat_cents.to_i)
      self.amount_excl_vat_cents, self.vat_cents = VatSplit.from_gross(gross, vat_rate)
    else
      self.amount_excl_vat_cents = entered if entered
      self.vat_cents = VatSplit.vat_from_net(amount_excl_vat_cents, vat_rate)
    end
  end
end
