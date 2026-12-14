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

  # Un corps riche se reprend dans l'éditeur de l'app avec ses pièces jointes, de
  # n'importe quelle nature : l'éditeur les garde, en insère et en retire (voir
  # `EditeurRiche`). Seul un contenu qu'il dépouillerait (une vidéo brute, un cadre
  # intégré) reste en lecture seule. Méthode de module : les écrans v1 (redirection
  # vers l'éditeur) la partagent.
  def self.source_editable_avec_pieces?(rich_text)
    EditeurRiche.relisible_avec_pieces?(rich_text)
  end


  # Les RÉFÉRENCES CROISÉES (« Référencé dans », v1 `shared/_recording_references`) :
  # chaque endroit qui lie ce recording, filtré en SQL par `visible_references_for`
  # (les projets que cette personne a le droit de voir), jamais ici. Un commentaire
  # n'a ni titre ni page : on renvoie vers la chose commentée, que la personne doit
  # elle aussi pouvoir ouvrir, sinon la ligne n'est pas dite. Méthode de module :
  # la page d'une tâche, qui a son propre fil, la partage.
  def self.references(recording, user)
    hub = Current.hub || recording.bucket.hub
    sources = recording.visible_references_for(user, hub).to_a
    # Le projet et le parent de chaque ligne en une requête chacun, pas une par ligne.
    ActiveRecord::Associations::Preloader.new(records: sources, associations: %i[bucket parent]).call
    cibles = sources.map { |ref| ref.recordable_type == "Comment" ? (ref.parent || ref) : ref }
    ouvrables = Recording.visible_to(user, hub).active.where(id: cibles.map(&:id)).pluck(:id).to_set
    sources.zip(cibles).filter_map do |ref, cible|
      next unless ouvrables.include?(cible.id)

      { id: cible.id, titre: cible.title.presence || type_libelle(cible.recordable_type),
        genre: type_libelle(ref.recordable_type), projet: ref.bucket.name }
    end
  end

  def self.type_libelle(type) = I18n.t("search.types.#{type.to_s.underscore}", default: type.to_s.titleize)

  private

  def references_de(recording, user) = FilDuRecording.references(recording, user)

  # Chaque commentaire porte aussi ce que lit son menu ••• (`CommentMenuFields`,
  # écrit une fois pour la réunion et la tâche : réactions, droits de corriger
  # et de jeter lus sur les prédicats du modèle, signet, « Prévenus »), et, pour
  # celui que je peux corriger, son texte source avec ses pièces jointes
  # (`source_html`, nul quand une pièce n'est pas un fichier : elle reste à la v1).
  def commentaires_de(recording, user = nil)
    liste = recording.comments.includes(:creator, recordable: [ :rich_text_body, { voice_note_attachment: :blob } ]).to_a
    menu = CommentMenuFields.new(liste, viewer: user, writable: user.present? && recording.bucket.writable_by?(user))
    liste.map { |c| commentaire_en_hash(c, menu.for(c)) }
  end

  # Un commentaire tel que le disent les écrans React : son auteur (le courrier
  # pour une réponse entrante), son corps, sa nature, sa note vocale, son texte
  # source quand il est corrigeable, et les champs de son menu (`champs`, de
  # `CommentMenuFields`). Écrit une fois pour le fil d'une page et pour « Tout »
  # > Commentaires, où les commentaires de plusieurs projets se côtoient.
  def commentaire_en_hash(c, champs)
    commentaire = c.recordable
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

  # Le HTML source assaini, pièces jointes comprises (`<action-text-attachment>`),
  # chacune décrite pour l'éditeur (nom, taille, type, et l'adresse d'une image) :
  # ActionText ne stocke que le sgid, le reste vient du fichier.
  def source_html_avec_pieces(rich_text) = CorpsRicheAvecPieces.source_html(rich_text)
end
