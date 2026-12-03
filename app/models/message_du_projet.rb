# v2 : la page d'un message d'un tableau de messages (`MessagesController#show`
# en v1), pour l'app React.
#
# Aucune règle d'accès n'est réécrite ici :
#   · le projet arrive déjà résolu dans `Project.openable_by` de SON hub (le
#     contrôleur, comme pour l'onglet) ;
#   · le message doit vivre sous l'un des tableaux VISIBLES du projet
#     (`MessagesDuProjet#tableaux` : outil allumé, racine active), ce qui tient
#     aussi la règle v1 « outil éteint par le hub = introuvable » ;
#   · on n'offre d'écrire (commenter, suivre) que là où `Project#writable_by?`
#     le dit, comme `lecture_seule?` à l'écran ; l'écriture elle-même passe par
#     la spine (`POST /recordings/:id/comments`, `subscription`), où
#     `ProjectWriteGuarded` refuse au modèle.
#
# Les corps riches sortent en `body_html` RENDU par ActionText, donc passés par
# son assainisseur (`render_action_text_content`, la liste blanche de l'écran) :
# c'est le seul HTML que l'app React injecte. Le `body` brut de la spine
# (`to_html`, non assaini) n'est jamais montré tel quel.
class MessageDuProjet
  attr_reader :user, :projet, :hub, :message

  def initialize(user, projet, hub, message_id)
    @user = user
    @projet = projet
    @hub = hub
    @tableaux = MessagesDuProjet.new(user, projet, hub).tableaux
    @message = Recording.where(bucket: projet, recordable_type: "Message", parent_id: @tableaux.map(&:id))
                        .where.not(status: "trashed")
                        .includes(:creator, recordable: [ :message_category, :rich_text_body ])
                        .find(message_id)
  end

  def as_json(*)
    writable = projet.writable_by?(user)
    {
      projet: {
        id: projet.id, name: projet.name, hub_id: projet.hub_id,
        archived: projet.status == "archived", writable: writable
      },
      tableau: { id: tableau.id, title: tableau.title, premier: tableau == @tableaux.first },
      message: corps_du_message,
      commentaires: commentaires,
      commentaires_clos: message.comments_closed?,
      boosts: message.boosts.includes(:booster).order(:created_at).map do |b|
        { id: b.id, content: b.content, auteur: personne(b.booster) }
      end,
      abonnes: message.subscriptions.includes(:user).order(:created_at).filter_map { |s| personne(s.user) },
      abonne: message.subscribed?(user),
      edit: edit(writable)
    }
  end

  private

  # « Modifier » (`messages#edit`) : offert là où l'écran l'offre, à l'auteur
  # ou à un admin du hub (`Message#editable_by?`), dans un projet où j'écris.
  # Le corps ne se reprend dans l'éditeur de l'app que s'il ne porte aucune
  # pièce jointe (fichier, image, mention) : l'éditeur ne sait pas les garder,
  # et réécrire le corps les perdrait. Le titre et la catégorie, eux, bougent
  # toujours.
  def edit(writable)
    m = message.recordable
    return nil unless writable && m.editable_by?(user)

    {
      body_editable: body_editable?,
      body_source_html: (ActionController::Base.helpers.sanitize(m.body&.body&.to_html.to_s) if body_editable?),
      categories: MessageComposer.categories_for(projet, user, keep: m.message_category).map { |c| categorie(c) }
    }
  end

  public

  # Le corps se réécrit sans rien perdre : il ne porte aucune pièce jointe. La
  # même règle garde le PATCH (`my_project_messages#update`), pas seulement l'écran.
  def body_editable?
    contenu = message.recordable.body&.body
    contenu.nil? || contenu.attachments.none?
  end

  private

  def categorie(c) = { id: c.id, label: c.label, news: MySemisto::NouvellesDuMois.categorie?(c) }

  def tableau = @tableau ||= @tableaux.find { |t| t.id == message.parent_id }

  def corps_du_message
    m = message.recordable
    libelle = m.category_label.presence
    {
      id: message.id,
      title: message.title,
      status: message.status,
      category: libelle && { id: m.message_category&.id, label: libelle },
      auteur: personne(message.creator),
      created_at: message.created_at.iso8601,
      body_html: html(m.body, "h1" => "h2"),
      epingle: m.pinned?,
      note_vocale: m.respond_to?(:voice_note) && m.voice_note.attached?
    }
  end

  def commentaires
    message.comments.includes(:creator, recordable: [ :rich_text_body, { voice_note_attachment: :blob } ]).map do |c|
      commentaire = c.recordable
      {
        id: c.id,
        auteur: commentaire.inbound? ? { id: nil, name: commentaire.author_label } : personne(c.creator),
        created_at: c.created_at.iso8601,
        body_html: html(commentaire.body, "h1" => "h3", "h2" => "h3"),
        nature: commentaire.kind,
        note_vocale: commentaire.voice_note.attached?
      }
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
end
