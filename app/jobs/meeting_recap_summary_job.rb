# ISC-1091 (#1173) — « REGÉNÉRER LE RÉSUMÉ », le geste isolé.
#
# Le chemin ORDINAIRE du résumé narratif n'est pas ici : c'est `MeetingMinutesJob`
# qui le produit, dans le même appel que le compte rendu et à partir de la même
# matière (`MeetingMinutes.parse_summary`). Ce job-ci répond à l'autre moitié du
# besoin, celle que la rédaction ne couvre pas :
#
#   • un compte rendu écrit À LA MAIN — Nova n'a jamais été appelée, il n'y a
#     donc aucun résumé, et « La dernière fois » vit sur le repli déterministe ;
#   • un compte rendu retouché depuis, dont le résumé de Nova parle encore de la
#     version d'avant (`write_minutes_by_hand!` l'efface pour cette raison) ;
#   • une réunion ANTÉRIEURE à cette issue, qui n'a pas de résumé et dont on ne
#     veut pas re-rédiger le compte rendu pour en obtenir un.
#
# Il ne touche donc JAMAIS au compte rendu : il le LIT, et n'écrit que le résumé.
# C'est ce qui le rend sans danger là où `MeetingMinutesJob` doit se protéger
# d'un écrasement (`MinutesOverwriteError`).
class MeetingRecapSummaryJob < ApplicationJob
  queue_as :default

  def perform(entry_id, requester_id)
    entry = ScheduleEntry.find_by(id: entry_id) or return
    return unless entry.meeting_mode? # ISC-1262 (#1255)
    return unless entry.minutes?

    recording = entry.recording or return
    hub = recording.bucket&.hub or return
    requester = User.find_by(id: requester_id)

    Current.hub = hub
    reply = NovaBrain.respond(
      prompt: MeetingMinutes.summary_prompt(entry.minutes.body.to_plain_text),
      context: "", hub: hub, project: recording.bucket,
      actor: User.nova, triggered_by: requester
    )

    entry.write_recap_summary!(MeetingMinutes.parse_summary(reply))
  ensure
    Current.hub = nil
  end
end
