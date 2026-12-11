# v2 : les commentaires de « Tout » > Commentaires, chacun en entier (corps,
# note vocale, réactions, droits du menu •••), comme sur le fil d'une page. Les
# commentaires viennent de plusieurs projets : les droits d'écriture se lisent
# donc projet par projet (`writable_by?`), et un projet que je ne fais que lire
# ne montre ni réaction ni correction. Le dessin d'un commentaire est celui du
# fil (`FilDuRecording#commentaire_en_hash`), écrit une fois.
class CommentairesDeTout
  include FilDuRecording

  def initialize(user)
    @user = user
  end

  # { id du recording => commentaire } pour les recordings qui sont des
  # commentaires ; les autres (une réponse de check-in…) restent des lignes
  # génériques.
  def pour(recordings)
    commentaires = recordings.select { |r| r.recordable_type == "Comment" }
    return {} if commentaires.empty?

    ActiveRecord::Associations::Preloader.new(
      records: commentaires, associations: [ :creator, { recordable: [ :rich_text_body, { voice_note_attachment: :blob }, { attachments_attachments: :blob } ] } ]
    ).call
    commentaires.group_by(&:bucket_id).flat_map do |_, lot|
      menu = CommentMenuFields.new(lot, viewer: @user, writable: @user.present? && lot.first.bucket.writable_by?(@user))
      lot.map { |c| [ c.id, commentaire_en_hash(c, menu.for(c)).merge(pieces: pieces(c.recordable)) ] }
    end.to_h
  end

  private

  # Les fichiers d'une réponse ENTRANTE (v1 `shared/_comment_line`) : rien
  # d'autre n'en attache, la question ne se pose que là.
  def pieces(commentaire)
    return [] unless commentaire.inbound?

    commentaire.attachments.map do |a|
      { nom: a.filename.to_s, taille: a.byte_size, type: a.content_type.to_s,
        url: Rails.application.routes.url_helpers.rails_blob_path(a, disposition: "attachment", only_path: true) }
    end
  end
end
