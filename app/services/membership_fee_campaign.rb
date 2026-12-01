# Epic #355 (P3) — campagne « demande de cotisation 2026 » : pour chaque membre du
# hub pas en ordre jusqu'au 31 décembre, crée la cotisation `pending` (période
# jusqu'à fin 2026) + le lien de paiement + l'email. Idempotente : relançable sans
# doublon (la cotisation `pending` existante est le marqueur, comme au job quotidien).
#
# Extraite telle quelle d'`Administratio::MembersController#fee_campaign` (parité
# interface ↔ API, 2026-10-05) : l'écran et `POST /api/v1/administratio/members/
# fee_campaign` appellent CETTE méthode, et aucune autre — deux copies de la boucle
# finiraient par n'envoyer pas la même demande aux mêmes personnes.
class MembershipFeeCampaign
  # La campagne 2026 met tout le monde en ordre jusqu'à la fin de l'année.
  PERIOD_END = Date.new(2026, 12, 31)

  def initialize(hub)
    @hub = hub
  end

  # Renvoie le nombre de demandes réellement envoyées.
  def send!
    sent = 0
    @hub.member_enrollments.includes(:membership_fees, :member).find_each do |enrollment|
      next if enrollment.paid_through && enrollment.paid_through >= PERIOD_END
      next if enrollment.membership_fees.any? { |f| f.status == "pending" }

      starts_on = [ enrollment.paid_through&.+(1.day), Date.new(2026, 1, 1) ].compact.max
      amount_cents = MembershipFeeRate.amount_for(hub: @hub, membership_type: enrollment.membership_type, on: starts_on)
      next if amount_cents.nil? # pas de barème → jamais de cotisation sans montant

      fee = ActiveRecord::Base.transaction do
        f = enrollment.membership_fees.create!(
          hub: @hub, starts_on: starts_on, ends_on: PERIOD_END,
          amount_cents: amount_cents, source: "paid_online", status: "pending"
        )
        Payment.create!(payable: f, amount_cents: amount_cents, kind: "full", status: "pending")
        f
      end
      MembershipMailer.renewal(fee).deliver_later
      fee.update_column(:requested_at, Time.current) # la demande est réellement envoyée
      sent += 1
    end
    sent
  end
end
