class ProjectInvitationMailer < ApplicationMailer
  # #52 — « Inviter quelqu'un dans l'aventure ». Prévient la personne qu'elle a
  # été ajoutée à un projet. La connexion / définition du mot de passe se fait
  # via le flux d'authentification natif (reset).
  def invite(user, project, invitee)
    @user = user
    @project = project
    @invitee = invitee
    mail subject: t("mailers.project_invitation.subject", project: project.name), to: user.email_address
  end
end
