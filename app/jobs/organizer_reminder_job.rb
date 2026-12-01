# #746 — le rappel J-5 aux ORGANISATEURS d'un événement.
#
# Ce que ça résout : désigner quelqu'un organisateur le notifie sur le coup, et
# c'est là que l'engagement se prend. Cinq jours avant l'événement, cet
# engagement a souvent glissé. Ce job le rappelle une fois, à qui l'a pris.
#
# Distinct de `ScheduleReminderJob` (ISC-168), qui prévient les PARTICIPANTS la
# veille et à l'heure : celui-là dit « ça commence », celui-ci dit « tu avais dit
# que tu t'en occupais ». Deux publics, deux horizons — pas un réglage de plus
# sur le même job.
#
# L'IDEMPOTENCE ne passe PAS par la fenêtre de coalescing des autres rappels :
# une fenêtre de quelques heures ne tient pas cinq jours, et ce job tourne tous
# les matins. Elle passe par `reminded_at` sur la jointure — le couple
# (événement, organisateur) est justement l'unité qu'on rappelle une fois. C'est
# aussi ce qui donne gratuitement la règle des séries : chaque occurrence a sa
# propre ligne de jointure, donc son propre marqueur, donc jamais de double
# rappel pour la même occurrence.
#
# **Seulement si le TYPE de réunion l'a demandé** (Michael, 2026-11-27, suite de
# #1882 : trop de notifications). `meeting_types.organizer_reminder_enabled`,
# éteint par défaut, se règle dans Réglages du hub › Types de réunion ; un
# événement sans type n'est plus rappelé. Pas de marqueur posé sur un couple
# écarté : allumer le type plus tard rappelle encore ses prochaines éditions.
#
# Programmé une fois par jour (config/recurring.yml).
class OrganizerReminderJob < ApplicationJob
  queue_as :default

  # Cinq jours avant le début — « leur rappeler leur engagement » (décision
  # Michael, 2026-08-20).
  LEAD = 5.days

  # La borne HAUTE de la fenêtre, en JOURS DE CALENDRIER et non en 120 heures
  # pile. Le job tourne une fois par matin : avec une borne stricte à
  # `now + 5.days`, un événement du cinquième jour à 10 h échappait au passage de
  # 8 h et n'était rappelé que le lendemain — à J-4. « Cinq jours avant » se
  # compte en jours, pas en heures.
  #
  # Exposée parce que `ScheduleEntry#designate_organizers!` lit la MÊME borne :
  # les deux doivent s'accorder, sinon un désigné juste au bord recevrait sa
  # notification de désignation ET le rappel du matin suivant.
  def self.window_end(now = Time.current) = (now + LEAD).end_of_day

  def perform(now: Time.current)
    due_links(now).group_by(&:schedule_entry_id).each do |_entry_id, links|
      entry = links.first.schedule_entry
      recording = entry.recording
      # `status` et non un prédicat : `Recording` porte le scope `active`, pas de
      # `active?`. Un événement archivé ou à la corbeille n'a plus d'organisateur
      # à rappeler.
      next unless recording&.status == "active"

      destinataires = links.map(&:user).uniq
      recording.notify!(kind: "reminder", actor: recording.creator, recipients: destinataires, replace: true)
      # Marqué APRÈS l'envoi, et pour tout le lot : un job interrompu en cours
      # de route re-rappellera les non marqués au prochain tour, ce qui est le
      # bon sens du raté (un rappel de trop vaut mieux qu'un rappel perdu).
      ScheduleEntryOrganizer.where(id: links.map(&:id)).update_all(reminded_at: now)
    end
  end

  private

  # Les couples (événement, organisateur) dont l'événement commence dans les
  # cinq jours et qui n'ont pas encore été rappelés.
  #
  # La borne BASSE est `now` : un événement déjà commencé n'a plus de rappel à
  # recevoir. La borne haute est J+5 — et c'est elle qui tient la règle
  # « désigné à moins de 5 jours du début, pas de rappel »… presque : un tel
  # couple TOMBE dans la fenêtre. C'est `reminded_at` posé à la désignation qui
  # l'exclut (cf. `ScheduleEntry#organizers=` côté composition), sinon la
  # personne recevrait deux notifications à quelques secondes d'intervalle.
  def due_links(now)
    ScheduleEntryOrganizer.not_yet_reminded
      .joins(:schedule_entry)
      # #995 — pas de rappel d'organisation pour une séance d'activité annulée. La
      # règle n'est pas recopiée : on passe par le scope `Project.academy_cancelled`.
      .joins(schedule_entry: :recording)
      .where.not(recordings: { bucket_id: Project.academy_cancelled.select(:id) })
      # ISC-1042 (#1161) — ni pour un événement ANNULÉ. `merge` plutôt qu'un
      # `where` recopié : la jointure sur `recordings` est déjà là, et la règle
      # reste définie à un seul endroit (`Recording.without_cancelled_events`).
      .merge(Recording.without_cancelled_events)
      .where(schedule_entries: { starts_at: now..self.class.window_end(now),
                                 meeting_type_id: MeetingType.where(organizer_reminder_enabled: true).select(:id) })
      .where.not(schedule_entries: { recurrence_role: "series" }) # la série ne commence pas ; ses occurrences si
      .includes(:user, schedule_entry: :recording)
  end
end
