# Semisto Experience (2026-10-07) — les emails du parcours d'un formateur :
# l'invitation (son lien personnel), l'avis à la coordination quand une
# proposition arrive, puis la réponse (retenue ou non).
#
# La coordination Academy reçoit à `ACADEMY_INBOX` (formations@semisto.org en
# prod, réglable par ENV), l'adresse que le formulaire d'inscription affiche déjà.
class ExperienceMailer < ApplicationMailer
  helper AdministratioHelper # eur_cents
  ACADEMY_INBOX = ENV.fetch("ACADEMY_EMAIL", "formations@semisto.org").freeze

  def invitation(trainer)
    @trainer = trainer
    return if trainer.email.blank?

    @url = public_experience_url(trainer.token)
    mail(to: trainer.email, reply_to: ACADEMY_INBOX, subject: t("mailers.experience.invitation.subject"))
  end

  def proposal_received(proposal)
    @proposal = proposal
    @trainer = proposal.experience_trainer
    @slot = proposal.experience_slot
    @url = edit_academio_experience_slot_url(@slot)
    mail(to: ACADEMY_INBOX, reply_to: @trainer.email.presence,
         subject: t("mailers.experience.proposal_received.subject", name: @trainer.name, date: I18n.l(@slot.date, format: :long)))
  end

  # L'accusé de réception au formateur·rice (test du 2026-10-12) : sa
  # proposition est arrivée, l'Academy va la regarder.
  def proposal_acknowledged(proposal)
    @proposal = proposal
    @trainer = proposal.experience_trainer
    @slot = proposal.experience_slot
    return if @trainer.email.blank?

    @url = public_experience_url(@trainer.token)
    mail(to: @trainer.email, reply_to: ACADEMY_INBOX,
         subject: t("mailers.experience.proposal_acknowledged.subject", title: proposal.title))
  end

  def proposal_decided(proposal)
    @proposal = proposal
    @trainer = proposal.experience_trainer
    @slot = proposal.experience_slot
    return if @trainer.email.blank?

    @url = public_experience_url(@trainer.token)
    key = proposal.selected? ? "selected" : "declined"
    @key = key
    @fee_payment = membership_payment if proposal.selected?
    mail(to: @trainer.email, reply_to: ACADEMY_INBOX,
         subject: t("mailers.experience.#{key}.subject", title: proposal.title))
  end

  # L'email groupé d'un formateur à ses inscrits : UN email par inscrit, qui
  # répond à son adresse relais (la réponse arrive chez le formateur sans
  # révéler les adresses), plus une copie à la coordination (relay nil).
  def broadcast(broadcast, relay = nil)
    @broadcast = broadcast
    @trainer = broadcast.experience_trainer
    @activity = broadcast.project
    @relay = relay
    subject = "#{broadcast.subject} · #{@activity.name}"
    if relay
      return if relay.participant_email.blank?

      mail(to: relay.participant_email, from: sender_as(@trainer.name), reply_to: relay.address, subject: subject)
    else
      mail(to: ACADEMY_INBOX, reply_to: ACADEMY_INBOX, subject: subject)
    end
  end

  # Un message passé par le relais : recomposé pour son destinataire, il répond
  # à l'adresse relais. Les pièces jointes du courrier d'origine suivent.
  def relay(message, files = [])
    @message = message
    @relay = message.experience_relay
    @activity = @relay.project
    @trainer = @relay.trainer
    if message.to_trainer?
      to = @trainer&.email
      @sender = @relay.participant_name
    elsif message.by_coordination?
      # La coordination répond à la place du formateur (2026-10-12) : le
      # formateur en reçoit une copie cachée, pour ne pas répondre une
      # seconde fois.
      to = @relay.participant_email
      @sender = t("mailers.experience.relay.coordination")
      bcc = @trainer&.email.presence
    else
      to = @relay.participant_email
      @sender = @trainer&.name
    end
    return if to.blank?

    files.each { |f| attachments[f[:filename]] = { mime_type: f[:mime_type], content: f[:content] } }
    subject = message.subject.presence || t("mailers.experience.relay.subject", activity: @activity.name)
    mail(to: to, bcc: bcc, from: sender_as(@sender), reply_to: @relay.address, subject: subject)
  end

  # Un frais « non prévu » encodé par le formateur : la convention l'oblige à
  # le signaler, Terranova prévient la coordination.
  def unplanned_expense(expense)
    @expense = expense
    @trainer = expense.experience_trainer
    @activity = expense.project
    @url = edit_administratio_expense_url(expense)
    mail(to: ACADEMY_INBOX, reply_to: @trainer&.email.presence,
         subject: t("mailers.experience.unplanned_expense.subject", name: @trainer&.name, activity: @activity&.name))
  end

  # Annulation à J-5 (Experience::Cancellation) — à chaque inscrit : l'activité
  # n'a pas lieu, son paiement lui est remboursé en entier.
  def cancelled_participant(participant, activity)
    @participant = participant
    @activity = activity
    @slot = ExperienceSlot.find_by(project: activity)
    @paid_cents = participant.payments.select { |p| p.paid? || p.refunded? }.sum { |p| p.amount_cents.to_i }
    email = participant.contact&.email.presence
    return if email.nil?

    mail(to: email, reply_to: ACADEMY_INBOX, subject: t("mailers.experience.cancelled_participant.subject", activity: activity.name))
  end

  # Au formateur : sa session est annulée ; ses frais engagés lui restent
  # remboursés (exception au plafond, convention art. 6 et 7).
  def cancelled_trainer(proposal)
    @proposal = proposal
    @trainer = proposal.experience_trainer
    @activity = proposal.project
    @slot = proposal.experience_slot
    return if @trainer.email.blank?

    @url = MySemisto::Routing.experience_url
    mail(to: @trainer.email, reply_to: ACADEMY_INBOX, subject: t("mailers.experience.cancelled_trainer.subject", activity: @activity.name))
  end

  # Convention v2 (2026-10-12) — à la coordination, sept jours avant : la
  # session n'a pas son minimum. Elle décide d'annuler ou de maintenir ;
  # répondre écrit au ou à la formateur·rice.
  def below_min(proposal)
    @proposal = proposal
    @trainer = proposal.experience_trainer
    @activity = proposal.project
    @slot = proposal.experience_slot
    @url = edit_academio_experience_slot_url(@slot)
    mail(to: ACADEMY_INBOX, reply_to: @trainer.email.presence,
         subject: t("mailers.experience.below_min.subject", activity: @activity.name, date: I18n.l(@slot.date, format: :long)))
  end

  # À la coordination : le bilan des remboursements, et ce qui reste à faire à
  # la main (paiements reçus hors Stripe, remboursements Stripe refusés).
  def cancelled_summary(proposal, summary)
    @proposal = proposal
    @activity = proposal.project
    @slot = proposal.experience_slot
    @summary = summary.deep_symbolize_keys
    @url = project_url(@activity)
    mail(to: ACADEMY_INBOX, subject: t("mailers.experience.cancelled_summary.subject", activity: @activity.name,
                                       date: I18n.l(@slot.date, format: :long)))
  end

  private

  # « Julien GREFFEUR via Semisto » : le nom de qui écrit, l'adresse d'envoi de
  # Terranova (la seule que le fournisseur délivre).
  # Le paiement de la cotisation que le formateur retenu doit encore régler
  # (Experience::MembershipRequest), pour glisser son lien dans l'email.
  def membership_payment
    fee = @trainer.enrollment&.next_pending_fee
    payment = fee&.pending_payment
    payment if payment&.payable?
  end

  def sender_as(name)
    from = ENV.fetch("MAILER_FROM", "from@example.com")
    address = Mail::Address.new(from).address rescue from
    email_address_with_name(address, t("mailers.experience.relay.via", name: name))
  end
end
