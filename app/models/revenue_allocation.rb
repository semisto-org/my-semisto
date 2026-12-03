# Administratio — la VENTILATION d'une recette sur UN projet : montant HT affecté
# + note libre. Pendant exact d'`ExpenseAllocation` : une recette peut en porter
# plusieurs (une facture de design partagée entre deux chantiers), la somme ne
# dépasse pas le HT de la recette (validé côté Revenue), le projet est de
# n'importe quel kind et reste dans le hub de la recette.
class RevenueAllocation < ApplicationRecord
  require "bigdecimal"
  require "bigdecimal/util"

  belongs_to :revenue
  include MontantsSaisis
  scope_regime :hub, via: :revenue # ISC-204 — hub atteint via la recette
  belongs_to :project

  validates :amount_cents, numericality: { only_integer: true }
  validate :project_in_revenue_hub

  # ── Montant en euros (saisie FR ; stockage en cents) ─────────────────────────
  def amount_euros = amount_cents ? amount_cents / 100.0 : nil

  # Un montant illisible n'est jamais lu 0 : la ventilation refuse de
  # s'enregistrer (`MontantsSaisis`).
  def amount_euros=(value)
    cents = lire_montant(:amount_euros, value)
    self.amount_cents = cents if cents
  end

  # La part TTC de cette ventilation, au prorata du HT : les bilans Academio
  # comptent les « autres recettes » en TTC. À 100 % du HT, c'est le TTC entier.
  def amount_incl_vat_cents
    ht = revenue.amount_excl_vat_cents.to_i
    return amount_cents.to_i if ht.zero?

    (revenue.total_incl_vat_cents.to_i * amount_cents.to_i.to_d / ht).round
  end

  # La part de la contribution ASBL (#388, saisie sur la recette) qui revient à
  # cette ventilation. Deux façons de ventiler une facture de design existent :
  #
  # - la contribution est DANS les parts projet (la ventilation couvre tout le
  #   HT) : la part suit le prorata du HT, et le projet n'a « que » le reste
  #   pour ses prestations ;
  # - la contribution est À CÔTÉ (2026-10-24, Michael, projet Bois-Joli-Est :
  #   5 000 € facturés = 4 250 € de prestations ventilées + 750 € de
  #   contribution non ventilée) : elle vient EN PLUS des prestations, et se
  #   partage au prorata des seules parts projet.
  #
  # Une facture partagée entre deux chantiers partage aussi sa contribution.
  def contribution_cents
    total = revenue.contribution_cents.to_i
    return 0 if total.zero?

    base = contribution_beside? ? revenue_allocated_cents : revenue.amount_excl_vat_cents.to_i
    return total if base.zero?

    (total * amount_cents.to_i.to_d / base).round
  end

  # La contribution n'est pas dans les parts projet : ventilé + contribution
  # tiennent dans le HT de la facture.
  def contribution_beside?
    total = revenue.contribution_cents.to_i
    total.positive? && revenue_allocated_cents.positive? &&
      revenue_allocated_cents + total <= revenue.amount_excl_vat_cents.to_i
  end

  # Ce que la facture a demandé pour ce projet : sa part ventilée, plus la
  # contribution quand elle a été laissée à côté.
  def invoiced_cents = amount_cents.to_i + (contribution_beside? ? contribution_cents : 0)

  # Ce qui paie les prestations : le facturé moins la contribution.
  def services_cents = invoiced_cents - contribution_cents

  private

  def revenue_allocated_cents
    @revenue_allocated_cents ||= revenue.allocations.sum { _1.amount_cents.to_i }
  end

  def project_in_revenue_hub
    return if project.nil? || revenue.nil?
    errors.add(:project, :invalid) unless project.hub_id == revenue.hub_id
  end
end
