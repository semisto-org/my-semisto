# 2026-10-21 — les gestes sur les adresses d'une personne (voir `MemberEmail`),
# partagés par « Mon compte » (sa propre personne) et Administratif › Membres
# (un membre du hub). Chaque contrôleur dit QUI (`managed_member`) et OÙ revenir
# (`member_emails_return_path`) ; le reste est identique.
module MemberEmailsManagement
  extend ActiveSupport::Concern

  private

  # Ajoute la secondaire et envoie le lien de confirmation. Rend le
  # MemberEmail : `persisted?` dit si c'est fait, `errors` sinon.
  def add_member_email(member)
    member_email = member.secondary_emails.build(email: params.dig(:member_email, :email).to_s)
    if member_email.save
      member_email.send_confirmation!
      redirect_to member_emails_return_path, notice: t("adresses_secondaires.flash.added", email: member_email.email)
    end
    member_email
  end

  def find_member_email(member) = member.secondary_emails.find(params[:email_id])

  def remove_member_email(member)
    member_email = find_member_email(member)
    member_email.destroy!
    redirect_to member_emails_return_path, notice: t("adresses_secondaires.flash.removed", email: member_email.email)
  end

  def resend_member_email(member)
    member_email = find_member_email(member)
    member_email.send_confirmation! unless member_email.confirmed?
    redirect_to member_emails_return_path, notice: t("adresses_secondaires.flash.resent", email: member_email.email)
  end

  def make_member_email_primary(member)
    member_email = find_member_email(member)
    unless member_email.confirmed?
      return redirect_to(member_emails_return_path, alert: t("adresses_secondaires.flash.not_confirmed"))
    end
    member_email.make_primary!
    redirect_to member_emails_return_path, notice: t("adresses_secondaires.flash.made_primary", email: member_email.email)
  end
end
