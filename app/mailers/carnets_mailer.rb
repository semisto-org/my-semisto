# 2026-10-23 — Carnets : les emails du circuit éditorial. Chaque étape prévient
# qui doit agir ensuite : l'équipe éditoriale (relecteurs, graphiste — ou les
# admins du hub sans équipe désignée) ou l'auteur. Le proposant apprend aussi
# que son carnet est en ligne.
class CarnetsMailer < ApplicationMailer
  # À l'équipe : `event` ∈ topic_proposed, manuscript_submitted, in_design.
  def editorial_team(carnet, event, email, name)
    @carnet = carnet
    @event = event
    @name = name
    @author = carnet.proposed_by
    @url = MySemisto::Routing.carnets_url("/workshop")
    mail(to: email, subject: t("carnets.mailer.team.#{event}.subject", title: carnet.title))
  end

  # À l'auteur : `event` ∈ topic_approved, changes_requested, manuscript_approved, declined.
  def editorial_author(carnet, event)
    @carnet = carnet
    @event = event
    @note = event == "declined" ? carnet.decline_note : carnet.review_note
    @url = MySemisto::Routing.carnets_url
    return if carnet.proposed_by&.email.blank?

    mail(to: carnet.proposed_by.email, subject: t("carnets.mailer.author.#{event}.subject", title: carnet.title))
  end

  def proposal_published(carnet)
    @carnet = carnet
    @url = MySemisto::Routing.carnets_url("/#{carnet.id}")
    return if carnet.proposed_by&.email.blank?

    mail(to: carnet.proposed_by.email, subject: t("carnets.mailer.published.subject", title: carnet.title))
  end
end
