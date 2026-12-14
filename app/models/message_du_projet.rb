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
  include FilDuRecording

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
      **fil(message, user),
      lecteurs: lecteurs,
      edit: edit(writable)
    }
  end

  private

  # « Vu par » et « Pas encore vu » (`shared/_readers`, que la v1 ne rend que sur
  # la page d'un message) : la règle vit dans `RecordingReaders` (auteur et Nova
  # exclus, la seconde liste réservée aux membres du projet, ou au hub pour le
  # QG). La visite en cours est déjà notée quand on arrive ici.
  def lecteurs
    lecteurs = RecordingReaders.new(message)
    {
      vus: lecteurs.vus.map { |l| { id: l.user.id, name: l.user.display_name, first_seen_at: l.first_seen_at.iso8601 } },
      pas_vus: lecteurs.pas_vus.map { |u| { id: u.id, name: u.display_name } }
    }
  end

  # « Modifier » (`messages#edit`) : offert là où l'écran l'offre, à l'auteur
  # ou à un admin du hub (`Message#editable_by?`), dans un projet où j'écris.
  # Le corps se reprend dans l'éditeur de l'app avec ses fichiers joints (il les
  # garde, en insère, en retire). Seule une pièce d'une autre nature (un contenu
  # de l'éditeur v1) le garde à la v1. Le titre et la catégorie bougent toujours.
  def edit(writable)
    m = message.recordable
    return nil unless writable && m.editable_by?(user)

    {
      body_editable: body_editable?,
      body_source_html: (source_html_avec_pieces(m.body) if body_editable?),
      categories: MessageComposer.categories_for(projet, user, keep: m.message_category).map { |c| categorie(c) }
    }
  end

  public

  # Le corps se réécrit sans rien perdre : ses pièces sont des fichiers. La
  # même règle garde le PATCH (`my_project_messages#update`), pas seulement l'écran.
  def body_editable? = source_editable_avec_pieces?(message.recordable.body)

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
      note_vocale: (FilDuRecording.note_vocale(m.voice_note) if m.respond_to?(:voice_note))
    }
  end
end
