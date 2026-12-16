# v2 : le direct de la page d'une réunion, en JSON. Quand l'organisateur
# démarre la réunion, passe à un point de l'ordre du jour (ou le termine), ou
# termine la réunion, chaque page ouverte reçoit un signal et relit la réunion
# (`ScheduleEntry#broadcast_meeting_live!`). Le signal ne porte aucune donnée :
# la page relit par l'API, avec les droits de la personne connectée.
#
# L'accès rejoue la règle de l'écran, comme `MeetingPresenceChannel` : le
# recording de l'événement doit être visible du connecté, sinon refus (un id
# forgé ou d'un autre hub n'apprend rien, pas même que la réunion existe).
class MeetingChannel < ApplicationCable::Channel
  def subscribed
    recording = Recording.find_by(id: params[:recording_id])
    entry = recording&.recordable
    return reject unless entry.is_a?(ScheduleEntry) && visible?(recording)

    stream_from entry.meeting_live_stream
  end

  private

  def visible?(recording)
    hub = recording.bucket&.hub
    hub.present? && Recording.visible_to(current_user, hub).exists?(recording.id)
  end
end
