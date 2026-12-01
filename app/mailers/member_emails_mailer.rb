# 2026-10-21 — les deux emails d'une adresse secondaire (voir `MemberEmail`).
#
#   confirmation  → À la nouvelle adresse : le lien qui la rend active. Tant
#                   qu'il n'est pas suivi, elle n'ouvre aucune porte.
#   added_notice  → À l'adresse PRINCIPALE : « une adresse a été ajoutée à ton
#                   compte ». Si ce n'était pas toi, tu le sais, et tu la retires.
class MemberEmailsMailer < ApplicationMailer
  def confirmation(member_email)
    @member_email = member_email
    @member = member_email.member
    @token = member_email.generate_token_for(:confirmation)
    @expires_in = MemberEmail::CONFIRMATION_EXPIRES_IN
    mail_confidentiel to: member_email.email, subject: t("adresses_secondaires.mailer.confirmation.subject")
  end

  def added_notice(member_email)
    @member_email = member_email
    @member = member_email.member
    mail_confidentiel to: @member.email, subject: t("adresses_secondaires.mailer.added_notice.subject")
  end
end
