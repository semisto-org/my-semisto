# Epic #355 (P3) — renouvellement des cotisations. Chaque jour : pour toute adhésion
# dont la couverture expire dans ≤ 2 mois (ou est déjà échue) et qui n'a pas de
# cotisation en attente, crée la cotisation `pending` de la période suivante + son
# Payment en ligne, et envoie l'email de renouvellement avec le lien de paiement.
#
# Idempotence (règle epic : jamais de double cotisation, jamais de double email) :
# la cotisation `pending` EST le marqueur — tant qu'elle existe, l'adhésion est
# ignorée. Un seul email par cotisation créée, pas de rappels (v1).
#
# GARDE-FOU (#413) : le job ne renouvelle QUE les couvertures réellement RÉGLÉES.
# Une adhésion OFFERTE (backfill P6, opt-in Academy, promotion admin) n'est pas un
# abonnement — 176 personnes n'ayant jamais entendu parler de cotisation recevraient
# sinon une facture automatique le 31/10/2026. Les convertir en membres cotisants
# reste souhaité, mais par une campagne pensée, déclenchée à la main. Tant que cette
# décision n'est pas prise, l'inaction ne doit envoyer AUCUN email.
class MembershipRenewalsJob < ApplicationJob
  queue_as :default

  RENEWAL_WINDOW = 2.months

  def perform(on: Date.current)
    MemberEnrollment.includes(:membership_fees, :member, :hub).find_each do |enrollment|
      next unless due_for_renewal?(enrollment, on)

      fee = create_renewal_fee!(enrollment, on)
      next unless fee

      MembershipMailer.renewal(fee).deliver_later
      fee.update_column(:requested_at, Time.current) # la demande est réellement envoyée
    end
  end

  private

  def due_for_renewal?(enrollment, on)
    through = enrollment.paid_through
    return false if through.nil?                                # jamais cotisé → campagne, pas renouvellement
    return false if through > on + RENEWAL_WINDOW               # couverture encore longue
    return false unless enrollment.coverage_paid?               # adhésion offerte → décision de campagne (#413)
    enrollment.membership_fees.none? { |f| f.status == "pending" } # marqueur d'idempotence
  end

  # La période suivante et son montant sont calculés par l'adhésion elle-même
  # (MemberEnrollment#open_next_fee!) — la campagne de conversion #413 ouvre la
  # sienne par le même chemin.
  def create_renewal_fee!(enrollment, on)
    enrollment.open_next_fee!(on: on)
  end
end
