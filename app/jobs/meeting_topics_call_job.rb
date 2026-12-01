# T10 Réunions (ISC-827, #997) — L'APPEL À SUJETS, une semaine avant.
#
# Ce que ça résout : l'ordre du jour appartient aux organisateurs (D2), et les
# autres proposent leurs sujets dans « Propositions », sous l'ordre du jour
# (ISC-1574 ; c'étaient les commentaires jusque-là). Encore faut-il qu'on le leur
# demande — sans invitation, personne n'ouvre spontanément la fiche d'une
# réunion sept jours à l'avance, et les sujets arrivent le matin même.
#
# Distinct des deux rappels existants, et c'est trois publics pour trois
# horizons : `ScheduleReminderJob` (ISC-168) dit « ça commence » aux
# participants la veille ; `OrganizerReminderJob` (#746) dit « tu avais dit que
# tu t'en occupais » aux organisateurs à J-5 ; celui-ci dit « de quoi veux-tu
# qu'on parle ? » à TOUT LE MONDE à J-7. Trois jobs plutôt qu'un job à
# réglages : leurs publics, leurs marqueurs et leurs fenêtres n'ont rien en
# commun sauf de tourner le matin.
#
# **Seulement les réunions TYPÉES, et seulement en MODE RÉUNION.** D1 disait que
# tout événement porte les affordances de réunion, discrètes quand vides ; il a
# été RENVERSÉ le 2026-09-16 (#1255) par une case qu'on active — l'usage réel a
# montré que « discrètes quand vides » ne suffit pas. Deux conditions donc, qui
# s'ajoutent l'une à l'autre : le mode réunion (« ceci EST une réunion ») et le
# type (« ceci est une réunion qui se PRÉPARE »). Inviter à proposer des sujets
# sur chaque événement du hub — chantiers, formations, portes ouvertes —
# noierait le signal.
#
# **Et seulement si le TYPE l'a demandé** (Michael, 2026-11-27 : « trop de
# notifications, "Préparation de réunion" à désactiver, configurable uniquement
# sur certains types d'événements »). `meeting_types.topics_call_enabled`,
# éteint par défaut, se règle dans Réglages du hub › Types de réunion. Une
# réunion d'un type éteint ne pose PAS de marqueur : allumer le type plus tard
# appelle encore ses prochaines éditions.
#
# Une SEULE notification par événement et par personne, tenue par
# `topics_called_at` sur l'événement : le job tourne tous les matins, et sans
# marqueur il inviterait sept matins de suite.
#
# Programmé une fois par jour (config/recurring.yml).
class MeetingTopicsCallJob < ApplicationJob
  queue_as :default

  # Sept jours avant le début — « une semaine avant, on invite à proposer ses
  # sujets » (ISC-827). En JOURS DE CALENDRIER, comme #746 : avec une borne
  # stricte à `now + 7.days`, une réunion du septième jour à 10 h échappait au
  # passage de 8 h et n'était appelée que le lendemain, à J-6.
  LEAD = 7.days

  def self.window_end(now = Time.current) = (now + LEAD).end_of_day

  def perform(now: Time.current)
    due_entries(now).each do |entry|
      recording = entry.recording
      # Un événement archivé ou à la corbeille n'appelle plus personne.
      next unless recording&.status == "active"

      destinataires = (entry.participants.to_a + entry.organizers.to_a).uniq
      # Personne à inviter : on POSE quand même le marqueur. Sans lui, le job
      # rechargerait la même réunion vide chaque matin jusqu'au jour J.
      if destinataires.any?
        recording.notify!(kind: "meeting_topics", actor: recording.creator, recipients: destinataires)
      end
      entry.update_columns(topics_called_at: now)
    end
  end

  private

  # Les réunions TYPÉES qui commencent dans les sept jours et dont l'appel n'est
  # pas encore parti. La borne basse est `now` : une réunion déjà commencée n'a
  # plus de sujets à recueillir. Le parent d'une série ne commence jamais — ses
  # occurrences, si (même exclusion que #746).
  def due_entries(now)
    # ISC-1042 (#1161) — pas d'appel à sujets pour une réunion annulée. La
    # requête part de ScheduleEntry : c'est `not_cancelled` qui porte la même
    # règle de ce côté-ci, et la définition reste unique.
    # ISC-1262 (#1255) — `meeting_mode` s'AJOUTE au type, il ne le remplace pas.
    ScheduleEntry.not_cancelled.where(topics_called_at: nil)
                 .where(meeting_mode: true)
                 .where(meeting_type_id: MeetingType.where(topics_call_enabled: true).select(:id))
                 .where(starts_at: now..self.class.window_end(now))
                 .where.not(recurrence_role: "series")
                 .includes(:participants, :organizers, recording: :creator)
  end
end
