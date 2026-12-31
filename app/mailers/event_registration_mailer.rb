# 2026-11-27 (Michael) — les e-mails de l'inscription publique à un événement.
#   confirmation — juste après l'inscription : l'événement, les infos pratiques
#                  (quoi apporter, accès), l'itinéraire, le lien de désinscription.
#   reminder     — la veille : « c'est demain », l'adresse et l'itinéraire.
#   thank_you    — après l'événement, aux présent·es pointé·es : le mot de
#                  l'équipe, écrit depuis la liste de pointage.
# Les réponses vont à qui a créé l'événement : la personne qui organise.
class EventRegistrationMailer < ApplicationMailer
  helper EventRegistrationsHelper
  helper PublicRegistrationsHelper

  def confirmation(registration)
    prepare(registration)
    return if registration.cancelled?

    registration.update_column(:confirmation_sent_at, Time.current)
    mail(to: registration.email, reply_to: @reply_to,
         subject: t("event_registration_mailer.confirmation.subject", event: @recording.title))
  end

  def reminder(registration)
    prepare(registration)
    return if registration.cancelled? || registration.reminder_sent_at.present?

    registration.update_column(:reminder_sent_at, Time.current)
    mail(to: registration.email, reply_to: @reply_to,
         subject: t("event_registration_mailer.reminder.subject", event: @recording.title))
  end

  def thank_you(registration, subject:, body:)
    prepare(registration)
    return unless registration.thankable?

    @body = body
    registration.update_column(:thanked_at, Time.current)
    mail(to: registration.email, reply_to: @reply_to, subject: subject)
  end

  private

  def prepare(registration)
    @registration = registration
    @form = registration.form
    @entry = @form.schedule_entry
    @recording = @entry.recording
    @unsubscribe_url = public_event_unregistration_url(registration.token)
    @calendar_url = public_event_registration_calendar_url(@form.token)
    @reply_to = @recording.creator&.email_address.presence
  end
end
