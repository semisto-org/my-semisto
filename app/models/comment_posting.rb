# Poser et corriger un commentaire, avec ses @mentions — le geste COMPLET du fil.
#
# `Recording#comment!` et `#edit_comment!` savent écrire ; ils ne savent pas QUI
# est cité : la résolution des @handles (bornée à la pièce du projet) se faisait
# dans `CommentsController`. L'API appelait donc `comment!` sans mentions, et un
# « @Marie » posté par jeton ne prévenait personne. Le geste descend ici
# (parité interface ↔ API, 2026-10-05) ; l'écran et le jeton l'appellent.
class CommentPosting
  # 1100 §4.4 — `kind` « reply » fait PARTIR le commentaire par courriel à
  # l'expéditeur d'origine du forward. Liste blanche des kinds COMPOSABLES : un
  # kind inconnu retombe sur interne, jamais une erreur, et jamais « inbound »
  # (#818 — rien ne doit pouvoir se présenter comme venu du client).
  #
  # Un fil clos (ISC-160) lève `ActiveRecord::RecordInvalid` au MODÈLE :
  # l'appelant le dit dans sa langue.
  def self.post!(recording, creator:, body:, hub:, kind: nil)
    kind = Comment::COMPOSABLE_KINDS.include?(kind) ? kind : "internal"
    comment = recording.comment!(creator: creator, body: body, kind: kind,
                                 mentioned: mentioned(recording, body, hub, creator))
    ForwardReplyMailer.with(comment: comment).reply.deliver_later if comment.recordable.reply?
    comment
  end

  # #739 — corriger son commentaire. La garde `editable_by?` reste à l'appelant
  # (il refuse dans sa langue) ; les mentions se recalculent sur le corps neuf.
  def self.edit!(comment, actor:, body:, hub:)
    comment.edit_comment!(body: body, actor: actor, mentioned: mentioned(comment, body, hub, actor))
  end

  # La pièce du projet (bug 2026-08-19) : on ne cite que qui peut VOIR.
  def self.mentioned(recording, body, hub, actor)
    MentionParser.new(hub: hub, text: body, audience: recording.bucket.mentionable_users).users - [ actor ]
  end
  private_class_method :mentioned
end
