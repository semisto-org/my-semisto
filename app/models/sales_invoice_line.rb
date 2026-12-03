# Administratio — une LIGNE d'une facture de vente (2026-10-27) : description,
# quantité, prix unitaire et taux de TVA. Le HT de la ligne = quantité × prix,
# arrondi au cent ; la TVA de la facture se calcule PAR TAUX sur la somme des
# lignes (règle Peppol / EN 16931), pas ligne par ligne.
#
# 2026-10-28 — quand la facture est en prix TTC (`prices_include_vat`), le prix
# unitaire saisi est TTC : la ligne vaut `gross_cents`, et son HT lui est donné
# par la facture (`SalesInvoice#distribute_line_nets!`).
#
# 2026-11-03 : une ligne peut être un SÉPARATEUR (`kind: "section"`) : un titre
# qui découpe la facture en sections pour le lecteur. Il n'a ni quantité, ni
# prix, ni TVA, ne compte dans aucun total et ne voyage pas sur Peppol (le PDF
# joint le montre). L'ordre des lignes est `position`, choisi dans le formulaire.
#
# 2026-12-01 : une ligne peut être un ACOMPTE DÉDUIT (`kind: "advance"`, Michael :
# « déduire un paiement déjà effectué »). Règle belge : l'acompte a déjà été
# facturé (ou encaissé en recette) avec sa TVA ; la facture finale reprend le
# prix complet puis retranche l'acompte HT, à son taux, si bien que la TVA de la
# facture ne porte que sur le solde. Le prix saisi reste positif ; la ligne
# compte en NÉGATIF partout (totaux, PDF, Peppol : quantité −1). Elle cite la
# recette de l'acompte (`advance_revenue`) quand on l'a choisie dans la liste.
class SalesInvoiceLine < ApplicationRecord
  require "bigdecimal"
  require "bigdecimal/util"
  include MontantsSaisis

  KINDS = %w[item section advance].freeze

  belongs_to :sales_invoice, inverse_of: :lines
  belongs_to :advance_revenue, class_name: "Revenue", optional: true, inverse_of: :advance_lines
  scope_regime :hub, via: :sales_invoice # ISC-204

  before_validation :compute_amount

  validates :kind, inclusion: { in: KINDS }
  validates :description, presence: true
  validates :quantity, numericality: { greater_than: 0 }, unless: :section?
  validates :unit_price_cents, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validate { errors.add(:base, :issued_invoice_frozen) if sales_invoice&.status_was == "issued" && changed? }
  validates :vat_rate, inclusion: { in: ->(line) { line.sales_invoice&.hub&.vat_rate_options || [] } }, unless: :section?
  validate :advance_revenue_acceptable

  def section? = kind == "section"
  def advance? = kind == "advance"
  def item? = !section?

  # −1 pour un acompte déduit, +1 sinon.
  def sign = advance? ? -1 : 1

  # Saisie en euros (« 1 250,50 ») ; stockage en cents.
  def unit_price_euros
    unit_price_cents && unit_price_cents / 100.0
  end

  # Lu par `MontantSaisi` via `MontantsSaisis` (« 1 234,56 », « 1.234,56 »,
  # « 12 € ») : deux décimales au plus. Une saisie illisible (« 1.234 »,
  # « douze ») garde l'ancien prix et refuse la ligne (`montant_illisible`),
  # elle ne vaut jamais 0 ni 1,23 €.
  def unit_price_euros=(value)
    cents = lire_montant(:unit_price_euros, value)
    self.unit_price_cents = cents if cents
  end

  def quantity=(value)
    super(value.is_a?(String) ? value.tr(",", ".").strip : value)
  end

  # Taux numérique (« exempt », « intracom » → 0).
  def rate_percent = vat_rate.to_s.match?(/\A\d+(\.\d+)?\z/) ? vat_rate.to_d : 0.to_d

  # Posé par la facture en prix TTC (sa part de la base du taux).
  attr_accessor :net_override_cents

  # Quantité × prix saisi, au cent : le HT en prix HT, le TTC en prix TTC.
  def entered_total_cents = sign * (quantity.to_d * unit_price_cents.to_i).round

  def prices_include_vat? = sales_invoice&.prices_include_vat? || false

  # Le HT de la ligne, calculé (la facture le lit avant que la ligne se valide).
  def net_cents
    return entered_total_cents unless prices_include_vat?
    return net_override_cents if net_override_cents
    return amount_excl_vat_cents if persisted? && !changed? && amount_excl_vat_cents # la part retenue à l'enregistrement
    VatSplit.from_gross(entered_total_cents, vat_rate).first
  end

  # Le TTC de la ligne (prix TTC seulement : en prix HT, la TVA est par taux).
  def gross_cents = entered_total_cents

  # Le prix unitaire HT, non arrondi au cent en prix TTC (Peppol : quantité ×
  # prix = HT de la ligne).
  # Toujours positif : un acompte voyage en quantité négative (Peppol refuse un
  # prix négatif, BR-27).
  def net_unit_price
    return unit_price_cents.to_i.to_d / 100 unless prices_include_vat?
    (net_cents.abs.to_d / 100 / quantity.to_d).round(6)
  end

  private

  # La recette citée comme acompte : du même hub et du même client que la
  # facture. Une recette inconnue, d'un autre hub ou d'un autre client donne la
  # même erreur (pas d'oracle d'existence).
  def advance_revenue_acceptable
    return if advance_revenue_id.blank? && advance_revenue.nil?
    r = advance_revenue
    autre_client = r && r.contact_id && sales_invoice&.contact_id && r.contact_id != sales_invoice.contact_id
    errors.add(:advance_revenue, :invalid) if r.nil? || r.hub_id != sales_invoice&.hub_id || autre_client
  end

  def compute_amount
    if section?
      self.quantity = 0
      self.unit_price_cents = 0
      self.amount_excl_vat_cents = 0
      self.vat_cents = 0
    else
      self.amount_excl_vat_cents = net_cents
    end
  end
end
