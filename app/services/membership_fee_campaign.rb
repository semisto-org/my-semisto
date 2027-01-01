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

  # Les demandes que la campagne enverrait aujourd'hui : [adhésion, début, montant].
  # Une seule règle, lue par l'envoi ET par le compte de l'écran (« Envois
  # groupés ») : on n'annonce jamais un nombre que l'envoi ne tiendrait pas.
  #
  # - adhésion en cours : pas `inactive`, et pas sortie (`left_on`) avant la fin
  #   de la période ; une personne sortie le 1er mars ne reçoit ni cotisation ni
  #   lien de paiement (A17, revue compta) ;
  # - pas déjà en ordre jusqu'à la fin de la période, pas de demande en cours ;
  # - le barème de SA structure (#405 : une demande ne mélange jamais deux ASBL),
  #   valable au début de la période ; pas de barème, pas de demande.
  #
  # The period over, the campaign is closed: nobody is asked in 2027 to pay for
  # 2026. Renewals and the conversion of offered memberships have their own path.
  def targets
    return [] if self.class.over?

    @hub.member_enrollments.includes(:membership_fees, :member, :structure).filter_map do |enrollment|
      next unless self.class.in_progress?(enrollment)
      next if enrollment.paid_through && enrollment.paid_through >= PERIOD_END
      next if enrollment.membership_fees.any? { |f| f.status == "pending" }

      starts_on = [ enrollment.paid_through&.+(1.day), Date.new(2026, 1, 1) ].compact.max
      amount_cents = MembershipFeeRate.amount_for(hub: @hub, membership_type: enrollment.membership_type,
                                                  on: starts_on, structure: enrollment.structure)
      next if amount_cents.nil? # pas de barème → jamais de cotisation sans montant

      [ enrollment, starts_on, amount_cents ]
    end
  end

  def self.over?(on = Date.current) = on > PERIOD_END

  # L'adhésion court-elle jusqu'à la fin de la période ?
  def self.in_progress?(enrollment)
    enrollment.status == "active" && (enrollment.left_on.nil? || enrollment.left_on > PERIOD_END)
  end

  # Renvoie le nombre de demandes réellement envoyées.
  def send!
    targets.count do |enrollment, starts_on, amount_cents|
      fee = ActiveRecord::Base.transaction do
        f = enrollment.membership_fees.create!(
          hub: @hub, structure: enrollment.structure, starts_on: starts_on, ends_on: PERIOD_END,
          amount_cents: amount_cents, source: "paid_online", status: "pending"
        )
        Payment.create!(payable: f, amount_cents: amount_cents, kind: "full", status: "pending")
        f
      end
      MembershipMailer.renewal(fee).deliver_later
      fee.update_column(:requested_at, Time.current) # la demande est réellement envoyée
      true
    end
  end
end
