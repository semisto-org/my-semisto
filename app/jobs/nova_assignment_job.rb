class NovaAssignmentJob < ApplicationJob
  queue_as :default

  # Assigner Nova, c'est lui confier le travail (ISC-616) — comme on le ferait
  # avec une collègue. Elle prend connaissance de la tâche (titre, corps, fil)
  # et répond en commentaire sur le recording : le travail fait, ou les
  # questions qui lui manquent pour le faire.
  def perform(recording_id, assigner_id)
    recording = Recording.find_by(id: recording_id) or return
    assigner = User.find_by(id: assigner_id)
    project = recording.bucket
    hub = project&.hub or return

    Current.hub = hub
    prompt = "#{assigner&.display_name || 'Un membre'} vient de t'assigner « #{recording.title} »" \
             " (#{recording.recordable_type} ##{recording.id}, projet « #{project.name} »)." \
             " Traite la demande avec tes outils si tu le peux, sinon pose les questions qui te manquent."
    reply = NovaBrain.respond(prompt: prompt, context: assignment_context(recording),
                              hub: hub, project: project, actor: User.nova,
                              triggered_by: assigner) # ISC-106 (source = projet)
    recording.comment!(creator: User.nova, body: NovaHtml.format(reply))
  ensure
    Current.hub = nil
  end

  private

  def assignment_context(recording)
    lines = [ "Sujet : #{recording.recordable_type} « #{recording.title} »" ]
    recordable = recording.recordable
    if recordable.respond_to?(:body) && recordable.body.respond_to?(:to_plain_text) &&
       (body = recordable.body.to_plain_text.to_s.strip).present?
      lines << body
    end
    recording.comments.order(:created_at).last(NovaCommentReplyJob::CONTEXT_COMMENTS).each do |c|
      lines << "#{c.creator.display_name}: #{c.recordable.body&.to_plain_text.to_s.strip}"
    end
    lines.join("\n")
  end
end
