# ISC-210.3 — emails du portail My Semisto. Pour l'instant : le lien de connexion
# (magic link 72 h). Tous les libellés passent par I18n (FR livré).
class MySemistoMailer < ApplicationMailer
  # Lien de connexion demandé depuis l'écran de login. `redirect` (optionnel) porte
  # une cible one-click (Academio, itération ultérieure). L'URL de vérification vit
  # sur le host dédié si MY_SEMISTO_HOST, sinon sous /my.
  def login_link(member, redirect: nil, to: nil)
    @member     = member
    @token      = MySemisto::Token.login_link(member)
    @verify_url = MySemisto::Routing.verify_url(token: @token, redirect: redirect)

    confidential_mail to: to.presence || member.email, subject: t("my_semisto.mailer.login_link.subject")
  end

  # 2026-10-27 (Michael) — l'invitation à marquer son intérêt pour un stage au
  # Design Labs, envoyée seulement si on le choisit en cochant la case du contact
  # (`Contact#send_internship_invitation`). Le bouton connecte et ouvre le profil.
  #
  # 2026-10-28 (Michael) — une copie part aussi à l'adresse de supervision
  # (MAIL_BCC_ALL). Pas en CCI : le bouton porte un lien de connexion, et la
  # règle du 2026-09-29 (`confidential_mail`) tient. La copie est un envoi à part,
  # même texte, dont le bouton mène à l'écran de connexion sans jeton.
  def internship_invitation(contact, copy: false)
    @first_name = contact.first_name.presence || contact.civil_name

    if copy
      to = ENV["MAIL_BCC_ALL"].presence or return
      @copy_of = "#{contact.civil_name} <#{contact.email}>"
      @verify_url = MySemisto::Routing.home_url
      confidential_mail to: to, subject: t("internships.mailer.copy_subject", subject: t("internships.mailer.subject"), name: contact.civil_name)
    else
      @verify_url = MySemisto::Routing.verify_url(token: MySemisto::Token.login_link(contact.member, expires_in: MySemisto::Token::INVITATION_TTL), redirect: "/profile")
      confidential_mail to: contact.email, subject: t("internships.mailer.subject")
    end
  end

  # ISC-274 — relais de covoiturage : un membre écrit à un autre participant SANS que
  # leurs adresses soient exposées dans le portail. `to` = la cible ; `reply_to` =
  # l'expéditeur (la réponse arrive donc DIRECTEMENT chez lui). Le corps porte le nom,
  # la ville de départ et le statut de covoiturage de l'expéditeur, plus son message.
  def carpooling_message(activity:, from_participant:, to_participant:, reply_to:, message:)
    @activity      = activity
    @message       = message.to_s
    @sender_name   = from_participant.contact&.civil_name # #1176 (ISC-1104) — ce qui SORT : casse civile
    @sender_city   = from_participant.departure_city.presence
    @sender_status = t("my_semisto.academy.carpooling.status.#{from_participant.carpooling}")

    mail to: to_participant.contact.email, reply_to: reply_to,
         subject: t("my_semisto.academy.carpooling.email.subject", activity: activity.name)
  end

  # Semos (ISC-1609, P37) — prévenir un membre qu'un autre lui a envoyé des
  # Semos : le montant, de qui, pour quoi, et le lien vers « Mes Semos ».
  def semos_received(entry_id:, from_name:, member:)
    @entry     = SemosEntry.find(entry_id)
    @from_name = from_name
    @amount    = Semos.amount(@entry.amount_cents)
    @url       = MySemisto::Routing.semos_url

    confidential_mail to: member.email, subject: t("my_semisto.mailer.semos_received.subject", name: from_name, amount: @amount)
  end

  # Semos (ISC-1610, D7) — prévenir une personne que le contrôle nocturne retient
  # une ou plusieurs de ses lignes d'heures : lesquelles, pourquoi, et que rien
  # n'est décidé — le groupe de pilotage relit et peut la contacter.
  def semos_flagged(member:, flag_ids:)
    @flags = SemosFlag.where(id: flag_ids).includes(timesheet: { recording: :bucket }).order(:worked_on, :id).to_a
    return if @flags.empty?
    @url = MySemisto::Routing.semos_url

    confidential_mail to: member.email, subject: t("my_semisto.mailer.semos_flagged.subject", count: @flags.size)
  end

  # Semos (ISC-1610) — la décision du groupe de pilotage sur une ligne retenue :
  # validée (créditée la nuit suivante) ou écartée, avec son mot.
  def semos_flag_reviewed(flag_id:, member:)
    @flag = SemosFlag.includes(timesheet: { recording: :bucket }).find(flag_id)
    @url = MySemisto::Routing.semos_url

    confidential_mail to: member.email, subject: t("my_semisto.mailer.semos_flag_reviewed.#{@flag.status}.subject")
  end
end
