# Epic #355 — emails d'adhésion à l'ASBL. P2 : bienvenue à un contact promu membre
# adhérent (adhésion offerte jusqu'à fin 2026 + présentation de My Semisto). Les
# variantes P3 (renouvellement, confirmation de paiement) et P4 (adhésion via une
# inscription Academy) arriveront dans le même mailer. Règle epic : AUCUNE adhésion
# créée automatiquement sans email de bienvenue.
class MembershipMailer < ApplicationMailer
  helper AdministratioHelper # eur_cents pour les montants

  # Emails administratifs de l'ASBL (retour Michael 2026-07-18) : expéditeur
  # « Semisto ASBL <admin@semisto.org> » quand `ADMIN_MAILER_FROM` est posé (après
  # validation SES de semisto.org) ; sinon on garde l'expéditeur vérifié par défaut.
  default from: -> { ENV["ADMIN_MAILER_FROM"].presence || ApplicationMailer.app_sender }

  # Bienvenue — promotion d'un contact en membre adhérent (P2, email n°4 du flux).
  def welcome(member_enrollment)
    @enrollment = member_enrollment
    @member = member_enrollment.member
    @hub = member_enrollment.hub
    return if @member.email.blank?

    @offered_until = @enrollment.paid_through
    @my_semisto_url = MySemisto::Routing.home_url

    mail(to: @member.email, subject: t("mailers.membership.welcome.subject"))
  end

  # Bienvenue après une adhésion EN AUTONOMIE (/join/:hub) — envoyé par
  # MembershipApplication#handle_payment_paid! au paiement confirmé. Remplace la
  # confirmation de paiement pour un nouveau membre : un seul e-mail, qui dit à la
  # fois « bienvenue », « en ordre jusqu'au » et comment ouvrir My Semisto.
  def welcome_paid(membership_fee)
    @fee = membership_fee
    @enrollment = membership_fee.member_enrollment
    @member = @enrollment.member
    return if @member.email.blank?

    @paid_through = @enrollment.paid_through
    @my_semisto_url = MySemisto::Routing.home_url

    mail(to: @member.email, subject: t("mailers.membership.welcome_paid.subject"))
  end

  # Bienvenue via une inscription Academy (P4, email n°2 du flux) — envoyé par
  # l'invariant Participant#handle_payment_paid! au 1er paiement confirmé avec opt-in.
  def academy_welcome(member_enrollment, participant)
    @enrollment = member_enrollment
    @member = member_enrollment.member
    @participant = participant
    @activity_name = participant.bucket&.name
    return if @member.email.blank?

    @member_until = @enrollment.paid_through
    @my_semisto_url = MySemisto::Routing.home_url

    mail(to: @member.email, subject: t("mailers.membership.academy_welcome.subject"))
  end

  # Renouvellement / demande de cotisation (P3, emails n°1 et n°5 du flux) — envoyé
  # par le job quotidien (expiration ≤ 2 mois) et par la campagne 2026. Porte le lien
  # de paiement en ligne (/pay/:token). Un seul envoi par cotisation (l'idempotence
  # est portée par la cotisation `pending` elle-même côté job/campagne).
  def renewal(membership_fee)
    @fee = membership_fee
    @enrollment = membership_fee.member_enrollment
    @member = @enrollment.member
    payment = membership_fee.pending_payment
    return if @member.email.blank? || payment.nil? || !payment.payable?

    @amount_cents = @fee.amount_cents
    @year = @fee.starts_on.year
    @period_ends_on = @fee.ends_on
    @pay_url = public_payment_url(payment.pay_token)

    mail(to: @member.email, subject: t("mailers.membership.renewal.subject", year: @year))
  end

  # Rappel de cotisation, envoyé à la main par un admin pour UN membre
  # (MembershipFee#send_reminder!). Court : le montant, le lien, et « ignore ce
  # message si tu viens de payer par virement ».
  def reminder(membership_fee)
    @fee = membership_fee
    @enrollment = membership_fee.member_enrollment
    @member = @enrollment.member
    payment = membership_fee.pending_payment
    return if @member.email.blank? || payment.nil? || !payment.payable?

    @amount_cents = @fee.amount_cents
    @year = @fee.starts_on.year
    @period_ends_on = @fee.ends_on
    @requested_on = @fee.requested_at&.to_date
    @pay_url = public_payment_url(payment.pay_token)

    mail(to: @member.email, subject: t("mailers.membership.reminder.subject", year: @year))
  end

  # Les nouvelles du mois (Michael, 2026-10-20) — la copie, à un membre, d'une
  # nouvelle publiée dans le fil du QG (NouvelleDuMoisEnvoiJob). Le message
  # entier, images comprises, et le lien vers sa page My Semisto. Sans la copie
  # de supervision : elle recevrait autant d'exemplaires qu'il y a de membres.
  def nouvelle_du_mois(recording, member)
    @recording = recording
    @member = member
    return if member.email.blank?

    @corps_html = corps_absolu(recording.recordable.body.to_s)
    @corps_texte = recording.recordable.body.to_plain_text
    @nouvelle_url = MySemisto::Routing.nouvelle_url(recording.id)

    mail(to: member.email, bcc: nil,
         subject: t("mailers.membership.nouvelle_du_mois.subject", titre: recording.title))
  end

  # #413 — campagne de conversion des adhésions offertes, envoi n°1 : l'email de
  # VALEUR. Pas de montant, pas de lien de paiement — seulement ce que l'adhésion
  # offerte a rendu possible et ce qui vient. L'invitation suit au moins 7 jours après.
  def conversion_value(member_enrollment)
    @enrollment = member_enrollment
    @member = member_enrollment.member
    return if @member.email.blank?

    @offered_until = @enrollment.paid_through
    @my_semisto_url = MySemisto::Routing.home_url

    mail(to: @member.email, subject: t("mailers.membership.conversion_value.subject"))
  end

  # #413 — envoi n°2 : l'INVITATION à adhérer volontairement pour l'année suivante.
  # Porte le lien de paiement de la cotisation `pending` ouverte par la campagne,
  # mais dit clairement qu'il n'y a aucune obligation : sans réponse, l'adhésion
  # s'arrête simplement au terme de la période offerte.
  def conversion_invitation(membership_fee)
    @fee = membership_fee
    @enrollment = membership_fee.member_enrollment
    @member = @enrollment.member
    payment = membership_fee.pending_payment
    return if @member.email.blank? || payment.nil? || !payment.payable?

    @amount_cents = @fee.amount_cents
    @year = @fee.starts_on.year
    @offered_until = @fee.starts_on - 1.day
    @pay_url = public_payment_url(payment.pay_token)

    mail(to: @member.email, subject: t("mailers.membership.conversion_invitation.subject", year: @year))
  end

  # Demande « devenir effectif » (P6, email n°3 du flux) — confirmation au demandeur :
  # la décision sera prise à la prochaine AG (datée si planifiée).
  def effectif_request_confirmation(full_member_request)
    @request = full_member_request
    @enrollment = full_member_request.member_enrollment
    @member = @enrollment.member
    return if @member.email.blank?

    @next_assembly = GeneralAssembly.next_for(full_member_request.hub)
    mail(to: @member.email, subject: t("mailers.membership.effectif_request.subject"))
  end

  # Demande « devenir effectif » (P6) — notification à un admin du hub.
  def effectif_request_admin_alert(full_member_request, admin_user)
    @request = full_member_request
    @enrollment = full_member_request.member_enrollment
    @member = @enrollment.member
    @admin = admin_user
    return if admin_user.email_address.blank?

    @next_assembly = GeneralAssembly.next_for(full_member_request.hub)
    mail(to: admin_user.email_address, subject: t("mailers.membership.effectif_request_admin.subject", name: @member.name.presence || @member.email))
  end

  # Confirmation de paiement (P3, email n°7 du flux) — envoyé par MembershipFee#mark_paid!
  # quel que soit le canal (webhook Stripe OU marquage manuel d'un virement).
  def payment_confirmation(membership_fee)
    @fee = membership_fee
    @enrollment = membership_fee.member_enrollment
    @member = @enrollment.member
    return if @member.email.blank?

    @paid_through = @enrollment.paid_through
    @my_semisto_url = MySemisto::Routing.home_url

    mail(to: @member.email, subject: t("mailers.membership.payment_confirmation.subject"))
  end

  private

  # Le corps rendu par ActionText pointe ses images et ses fichiers en chemins
  # RELATIFS (« /rails/active_storage/… ») : dans une boîte mail, ils ne mènent
  # nulle part. On les rend absolus, et les images ne débordent plus de la carte.
  def corps_absolu(html)
    base = MySemisto::Routing.app_base_url
    fragment = Nokogiri::HTML5.fragment(html)
    fragment.css("[src], [href]").each do |node|
      %w[src href].each do |attr|
        value = node[attr]
        node[attr] = "#{base}#{value}" if value&.start_with?("/") && !value.start_with?("//")
      end
    end
    fragment.css("img").each { |img| img["style"] = "max-width:100%;height:auto;border-radius:8px;" }
    fragment.to_html
  end
end
