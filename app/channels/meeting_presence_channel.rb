# T3 Réunions (ISC-819) — le canal DÉDIÉ de présence sur la page d'un événement.
# Le client bat toutes les ~15 s (`beat`) ; le serveur enregistre le battement
# (MeetingPresence) et ne rediffuse la section Participants QUE quand
# l'affichage change (arrivée, ou premier battement pendant la réunion — le
# « présent réel » qui s'allume). Le départ ne fait RIEN d'immédiat : marquer
# absent est l'affaire du délai de grâce (PRESENCE_GRACE), qu'un job vient
# solder après coup — un rechargement de page ne fait pas clignoter le rond.
#
# L'accès rejoue la règle de l'écran : le recording de l'événement doit être
# visible du connecté (`Recording.visible_to`), sinon reject — un id forgé d'un
# autre hub n'apprend rien, pas même l'existence de la réunion.
class MeetingPresenceChannel < ApplicationCable::Channel
  def subscribed
    recording = Recording.find_by(id: params[:recording_id])
    entry = recording&.recordable
    return reject unless entry.is_a?(ScheduleEntry) && visible?(recording)

    @entry = entry
    beat
  end

  def beat(_data = nil)
    return unless @entry

    # Recharge à CHAQUE battement : le canal vit longtemps, et la réunion
    # démarre le plus souvent APRÈS l'abonnement — un statut mémorisé à la
    # souscription ne marquerait jamais personne « présent réel » (mesuré).
    @entry.reload
    return unless @entry.touch_presence!(current_user)

    @entry.broadcast_participants!
    # v2 : la page React relit la réunion, ses visages s'allument chez tous.
    @entry.broadcast_meeting_live!
  end

  def unsubscribed
    return unless @entry

    MeetingPresenceSweepJob.set(wait: ScheduleEntry::PRESENCE_GRACE + 1.second).perform_later(@entry)
  end

  private

  def visible?(recording)
    hub = recording.bucket&.hub
    hub.present? && Recording.visible_to(current_user, hub).exists?(recording.id)
  end
end
