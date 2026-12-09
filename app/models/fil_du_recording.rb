# v2 : ce que la page d'un recording montre autour de son corps (le fil de
# commentaires, les boosts, les abonnés et mon abonnement), écrit une fois pour
# les pages React d'un message (`MessageDuProjet`) et d'un document
# (`DocumentDuProjet`). L'écriture passe toujours par la spine
# (`POST /recordings/:id/comments`, `subscription`).
#
# Les corps riches sortent en HTML RENDU par ActionText, donc passés par son
# assainisseur : c'est le seul HTML que l'app React injecte.
module FilDuRecording
  def fil(recording, user)
    {
      commentaires: commentaires_de(recording, user),
      commentaires_clos: recording.comments_closed?,
      boosts: recording.boosts.includes(:booster).order(:created_at).map do |b|
        { id: b.id, content: b.content, auteur: personne(b.booster), mine: b.removable_by?(user) }
      end,
      abonnes: recording.subscriptions.includes(:user).order(:created_at).filter_map { |s| personne(s.user) },
      abonne: recording.subscribed?(user),
      references: references_de(recording, user)
    }
  end

  # La note vocale d'un commentaire, d'un message ou d'un document : de quoi la
  # lire (l'adresse signée, le type, la taille), comme la Messagerie
  # (`Messagerie::PourLApi#note_vocale`) ; nul sans note.
  def self.note_vocale(piece)
    return nil unless piece&.attached?

    { url: Rails.application.routes.url_helpers.rails_blob_path(piece, disposition: "inline", only_path: true),
      type: piece.content_type.to_s, taille: piece.byte_size }
  end

  # Un corps riche qui se reprend AVEC ses pièces jointes (messages et documents
  # de projet) : l'éditeur de l'app garde les fichiers existants, en insère et en
  # retire. Il suffit que chaque pièce soit un fichier du stockage ; une pièce
  # d'une autre nature (un contenu de l'éditeur v1) reste réservée à la v1.
  # Méthode de module : les écrans v1 (redirection vers l'éditeur) la partagent.
  def self.source_editable_avec_pieces?(rich_text)
    contenu = rich_text&.body
    contenu.nil? || contenu.attachments.all? { _1.attachable.is_a?(ActiveStorage::Blob) }
  end

  # Le HTML source assaini, pièces jointes comprises (`<action-text-attachment>`),
  # chacune décrite pour l'éditeur (nom, taille, type, et l'adresse d'une image) :
  # ActionText ne stocke que le sgid, le reste vient du fichier.
  def self.source_html_avec_pieces(rich_text)
    sanitizer = Rails::HTML5::SafeListSanitizer
    html = ActionController::Base.helpers.sanitize(
      rich_text&.body&.to_html.to_s,
      tags: sanitizer.allowed_tags.to_a + [ ActionText::Attachment.tag_name ],
      attributes: sanitizer.allowed_attributes.to_a + [ "sgid", "caption", "presentation" ]
    )
    return html unless html.include?(ActionText::Attachment.tag_name)

    fragment = Nokogiri::HTML5.fragment(html)
    fragment.css(ActionText::Attachment.tag_name).each do |noeud|
      blob = GlobalID::Locator.locate_signed(noeud["sgid"].to_s, for: ActionText::Attachable::LOCATOR_NAME)
      next noeud.remove unless blob.is_a?(ActiveStorage::Blob)

      noeud.attribute_nodes.each { noeud.remove_attribute(_1.name) unless %w[sgid caption presentation].include?(_1.name) }
      noeud["filename"] = blob.filename.to_s
      noeud["filesize"] = blob.byte_size.to_s
      noeud["content-type"] = blob.content_type.to_s
      noeud["url"] = Rails.application.routes.url_helpers.rails_blob_path(blob, only_path: true) if blob.image?
    end
    fragment.to_html
  end

  private

  # Les RÉFÉRENCES CROISÉES (« Référencé dans », v1 `shared/_recording_references`) :
  # chaque endroit qui lie ce recording, filtré en SQL par `visible_references_for`
  # (les projets que cette personne a le droit de voir), jamais ici. Un commentaire
  # n'a ni titre ni page : on renvoie vers la chose commentée, que la personne doit
  # elle aussi pouvoir ouvrir, sinon la ligne n'est pas dite.
  def references_de(recording, user)
    hub = Current.hub || recording.bucket.hub
    sources = recording.visible_references_for(user, hub).to_a
    cibles = sources.map { |ref| ref.recordable_type == "Comment" ? (ref.parent || ref) : ref }
    ouvrables = Recording.visible_to(user, hub).active.where(id: cibles.map(&:id)).pluck(:id).to_set
    sources.zip(cibles).filter_map do |ref, cible|
      next unless ouvrables.include?(cible.id)

      { id: cible.id, titre: cible.title.presence || type_libelle(cible.recordable_type),
        genre: type_libelle(ref.recordable_type), projet: ref.bucket.name }
    end
  end

  def type_libelle(type) = I18n.t("search.types.#{type.to_s.underscore}", default: type.to_s.titleize)

  # Chaque commentaire porte aussi ce que lit son menu ••• (`CommentMenuFields`,
  # écrit une fois pour la réunion et la tâche : réactions, droits de corriger
  # et de jeter lus sur les prédicats du modèle, signet, « Prévenus »), et, pour
  # celui que je peux corriger, son texte source avec ses pièces jointes
  # (`source_html`, nul quand une pièce n'est pas un fichier : elle reste à la v1).
  def commentaires_de(recording, user = nil)
    liste = recording.comments.includes(:creator, recordable: [ :rich_text_body, { voice_note_attachment: :blob } ]).to_a
    menu = CommentMenuFields.new(liste, viewer: user, writable: user.present? && recording.bucket.writable_by?(user))
    liste.map do |c|
      commentaire = c.recordable
      champs = menu.for(c)
      {
        id: c.id,
        auteur: commentaire.inbound? ? { id: nil, name: commentaire.author_label } : personne(c.creator),
        created_at: c.created_at.iso8601,
        body_html: html(commentaire.body, "h1" => "h3", "h2" => "h3"),
        nature: commentaire.kind,
        note_vocale: FilDuRecording.note_vocale(commentaire.voice_note),
        source_html: (source_html_avec_pieces(commentaire.body) if champs[:can_edit] && source_editable_avec_pieces?(commentaire.body))
      }.merge(champs)
    end
  end

  def personne(u) = u && { id: u.id, name: u.display_name }

  # Le rendu d'ActionText : pièces jointes comprises, et assaini. Les titres du
  # texte riche descendent sous ceux de la page (`titres` : « h1 » => « h2 »),
  # pour que le plan de la page reste juste au lecteur d'écran.
  def html(rich_text, titres = {})
    return nil if rich_text&.body.blank?

    fragment = Nokogiri::HTML5.fragment(rich_text.to_s)
    titres.each { |de, vers| fragment.css(de).each { _1.name = vers } }
    fragment.to_html
  end

  # Un corps riche se reprend dans l'éditeur de l'app s'il ne porte aucune
  # pièce jointe (fichier, image, mention) : l'éditeur ne sait pas les garder,
  # et le réécrire les perdrait.
  def source_editable?(rich_text)
    contenu = rich_text&.body
    contenu.nil? || contenu.attachments.none?
  end

  # Le HTML source, assaini, que l'éditeur reprend (l'éditeur assainit encore).
  def source_html(rich_text) = ActionController::Base.helpers.sanitize(rich_text&.body&.to_html.to_s)

  def source_editable_avec_pieces?(rich_text) = FilDuRecording.source_editable_avec_pieces?(rich_text)

  def source_html_avec_pieces(rich_text) = FilDuRecording.source_html_avec_pieces(rich_text)
end
