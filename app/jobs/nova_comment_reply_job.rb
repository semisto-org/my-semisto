class NovaCommentReplyJob < ApplicationJob
  queue_as :default

  CONTEXT_COMMENTS = 12

  # Nova répond à une mention dans un commentaire de la spine — n'importe quel
  # recording commentable (tâche, message, document…), pas seulement le Chat
  # (ISC-615). Même contrat que NovaReplyJob : scope hub/projet du lieu où elle
  # est convoquée, réponse signée Nova, coût attribué au déclencheur. Elle lit
  # les pièces jointes du commentaire (embeds ActionText → NovaFiles) et répond
  # en commentaire sur le MÊME recording — le fil reste l'unique conversation.
  #
  # #753 — `follow_up:` : le commentaire déclencheur ne la mentionne PAS, elle
  # suit simplement un fil où elle a déjà été appelée. Deux conséquences ici :
  # le cadrage donné au modèle change (`addressed: false`), et Nova peut se TAIRE
  # en renvoyant la sentinelle — qu'on intercepte AVANT de poster, pour qu'elle
  # n'atteigne jamais un commentaire visible.
  def perform(comment_recording_id, follow_up: false)
    comment = Recording.find_by(id: comment_recording_id)
    return unless comment&.recordable_type == "Comment"

    parent = comment.parent or return
    project = parent.bucket
    hub = project&.hub or return

    # ISC-1172 (#1185) — JAMAIS DEUX COMMENTAIRES DE NOVA DE SUITE. Deux messages postés coup sur coup, sans une
    # phrase humaine entre les deux, ne sont plus une conversation mais un
    # monologue. La garde ne vaut que pour le SUIVI : interpellée directement,
    # elle répond, même si elle vient de parler.
    return if follow_up && derniere_voix_est_une_ia?(parent)

    Current.hub = hub
    reply = NovaBrain.respond(prompt: plain_body(comment), context: thread_context(parent),
                              hub: hub, project: project, actor: User.nova,
                              files: attachments(comment),
                              triggered_by: comment.creator, # ISC-106 (source = projet)
                              addressed: !follow_up)
    # Le silence est une réponse. Le coût de l'appel a déjà été enregistré par
    # `NovaBrain.respond` (`NovaUsageEvent`, attribué au déclencheur) : se taire
    # coûte, et cette dépense doit se voir comme les autres.
    return if silent?(reply)

    parent.comment!(creator: User.nova, body: NovaHtml.format(reply))
  ensure
    Current.hub = nil
  end

  private

  def derniere_voix_est_une_ia?(parent)
    parent.comments.order(:created_at).last&.creator&.ai?
  end

  # La sentinelle, seule, éventuellement entourée d'espaces ou de ponctuation que
  # le modèle aurait ajoutée. On compare sur le texte NU : un « [SILENCE]. » doit
  # se taire aussi, sinon la sentinelle finirait à l'écran pour un point de trop.
  def silent?(reply)
    reply.to_s.strip.delete_suffix(".").strip == NovaBrain::SILENCE
  end

  # Le sujet d'abord (titre + corps du recording commenté), puis le fil — sans
  # eux, Nova répondrait à un commentaire orphelin de son contexte.
  def thread_context(parent)
    lines = [ "Sujet : #{parent.recordable_type} « #{parent.title} »" ]
    if (body = recordable_text(parent)).present?
      lines << body
    end
    parent.comments.order(:created_at).last(CONTEXT_COMMENTS).each do |c|
      lines << "#{c.creator.display_name}: #{plain_body(c)}"
    end
    lines.join("\n")
  end

  def plain_body(comment_recording)
    comment_recording.recordable.body&.to_plain_text.to_s.strip
  end

  def recordable_text(recording)
    recordable = recording.recordable
    return unless recordable.respond_to?(:body) && recordable.body.respond_to?(:to_plain_text)

    recordable.body.to_plain_text.to_s.strip
  end

  def attachments(comment_recording)
    comment_recording.recordable.body&.embeds || []
  rescue
    []
  end
end
