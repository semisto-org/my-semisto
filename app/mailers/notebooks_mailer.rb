# 2026-10-23 — Carnets : les emails du circuit éditorial. Chaque étape prévient
# qui doit agir ensuite : l'équipe éditoriale (relecteurs, graphiste — ou les
# admins du hub sans équipe désignée) ou l'auteur. Le proposant apprend aussi
# que son carnet est en ligne.
class NotebooksMailer < ApplicationMailer
  # À l'équipe : `event` ∈ topic_proposed, manuscript_submitted, in_design.
  def editorial_team(notebook, event, email, name)
    @notebook = notebook
    @event = event
    @name = name
    @author = notebook.proposed_by
    @url = MySemisto::Routing.notebooks_url("/workshop")
    mail(to: email, subject: t("carnets.mailer.team.#{event}.subject", title: notebook.title))
  end

  # À l'auteur : `event` ∈ topic_approved, changes_requested, manuscript_approved, declined.
  def editorial_author(notebook, event)
    @notebook = notebook
    @event = event
    @note = event == "declined" ? notebook.decline_note : notebook.review_note
    @url = MySemisto::Routing.notebooks_url
    return if notebook.proposed_by&.email.blank?

    mail(to: notebook.proposed_by.email, subject: t("carnets.mailer.author.#{event}.subject", title: notebook.title))
  end

  def proposal_published(notebook)
    @notebook = notebook
    @url = MySemisto::Routing.notebooks_url("/#{notebook.id}")
    return if notebook.proposed_by&.email.blank?

    mail(to: notebook.proposed_by.email, subject: t("carnets.mailer.published.subject", title: notebook.title))
  end
end
