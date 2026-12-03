# #413 — convertir les adhésions OFFERTES en adhésions cotisantes, sans jamais
# facturer à froid (décision Michael, 2026-08-18) : 176 personnes, surtout des
# participants Academy promus membres au backfill P6, sont couvertes jusqu'au
# 31/12/2026 par une cotisation offerte et n'ont jamais entendu parler de
# cotisation. La campagne se fait en DEUX envois, déclenchés à la main par un admin
# du hub depuis Administratio › Membres :
#
#   1. l'email de VALEUR — ce que Semisto a fait cette année, ce que l'adhésion
#      rend possible. Aucun montant, aucun lien de paiement ;
#   2. l'INVITATION à adhérer volontairement pour l'année suivante — elle ouvre la
#      cotisation `pending` + son lien de paiement, comme un renouvellement, mais
#      avec des mots d'invitation et pas de facture. Elle ne part qu'à qui a reçu
#      l'email de valeur depuis au moins GAP.
#
# Idempotence : chaque envoi est horodaté sur l'adhésion (conversion_value_sent_at,
# conversion_invited_at) — relancer ne renvoie rien à personne. Un membre qui a
# entre-temps réglé une cotisation sort de la cible tout seul (`coverage_offered?`).
class OfferedMembershipConversion
  # Délai minimal entre l'email de valeur et l'invitation : qu'on ne reçoive pas
  # les deux le même jour, ce qui ferait du premier un simple préambule à la facture.
  GAP = 7.days

  def initialize(hub, on: Date.current)
    @hub = hub
    @on = on
  end

  # Les adhésions visées : en cours (ni inactive, ni sortie inscrite au
  # registre : on n'invite pas à cotiser qui part), en ordre, couverture
  # offerte, email connu, pas de cotisation déjà en attente (la campagne 2026 ou une demande manuelle).
  def targets
    @hub.member_enrollments.includes(:membership_fees, :member).select do |enrollment|
      enrollment.status == "active" && enrollment.left_on.nil? &&
        enrollment.member&.email.present? &&
        enrollment.coverage_offered? &&
        enrollment.membership_fees.none? { |f| f.status == "pending" }
    end
  end

  def value_pending
    targets.select { |e| e.conversion_value_sent_at.nil? }
  end

  def invitation_ready
    cutoff = @on.in_time_zone - GAP
    targets.select do |e|
      e.conversion_invited_at.nil? && e.conversion_value_sent_at.present? && e.conversion_value_sent_at <= cutoff
    end
  end

  # Ceux qui ont reçu l'email de valeur mais pas encore l'invitation, et dont le
  # délai court encore — affiché pour que l'admin sache quand relancer.
  def invitation_waiting
    cutoff = @on.in_time_zone - GAP
    targets.select do |e|
      e.conversion_invited_at.nil? && e.conversion_value_sent_at.present? && e.conversion_value_sent_at > cutoff
    end
  end

  def send_value_emails!
    value_pending.count do |enrollment|
      MembershipMailer.conversion_value(enrollment).deliver_later
      enrollment.update_column(:conversion_value_sent_at, Time.current)
      true
    end
  end

  def send_invitations!
    invitation_ready.count do |enrollment|
      fee = enrollment.open_next_fee!(on: @on)
      next false unless fee # pas de barème : personne n'est invité sans montant

      MembershipMailer.conversion_invitation(fee).deliver_later
      fee.update_column(:requested_at, Time.current)
      enrollment.update_column(:conversion_invited_at, Time.current)
      true
    end
  end
end
