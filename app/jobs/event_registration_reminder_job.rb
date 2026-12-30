# 2026-11-27 (Michael) — LE RAPPEL DE LA VEILLE aux inscrit·es d'un événement
# public : chaque matin, les événements qui ont lieu DEMAIN (fuseau de l'app)
# envoient à chaque inscription active un rappel avec l'adresse, l'itinéraire
# (Maps, Waze) et le lien de désinscription. Une fois par inscription
# (`reminder_sent_at`) : rejouer le job n'écrit pas deux fois.
class EventRegistrationReminderJob < ApplicationJob
  queue_as :default

  def perform(now = Time.current)
    tomorrow = now.to_date + 1
    EventRegistration.active.where(reminder_sent_at: nil)
                     .joins(form: :schedule_entry)
                     .where(schedule_entries: { cancelled_at: nil,
                                                starts_at: tomorrow.beginning_of_day..tomorrow.end_of_day })
                     .includes(form: { schedule_entry: :recording }).find_each do |reg|
      next unless reg.form.schedule_entry.recording&.status == "active"

      EventRegistrationMailer.reminder(reg).deliver_now
    rescue StandardError => e
      Rails.error.report(e, context: { event_registration_id: reg.id })
    end
  end
end
