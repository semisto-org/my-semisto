# frozen_string_literal: true

# v2 : la page d'un message de la section « Discussions » du collectif. La forme
# est celle de la page d'un message de projet (`MessageDuProjet`), le seau en
# guise de projet, pour que les écrans React partagent le fil (commentaires,
# abonnés, « Lu par »).
#
# Accès : un message que `Recording.visible_to` ne laisse pas passer (restreint
# à des groupes dont je ne suis pas) répond 404, comme un message absent.
# Écrire (commenter, suivre) : tout membre actif qui le lit. Modifier :
# l'auteur ou un admin du hub (`Message#editable_by?`). Épingler : les admins.
class MessageDuCollectif
  include FilDuRecording

  attr_reader :user, :library, :hub, :message

  def initialize(user, library, message_id)
    @user = user
    @library = library
    @hub = library.hub
    @tableau = library.ensure_message_board!(user)
    @message = Recording.visible_to(user, hub)
                        .where(parent_id: @tableau.id, recordable_type: "Message")
                        .where.not(status: "trashed")
                        .includes(:creator, recordable: [ :message_category, :rich_text_body ])
                        .find(message_id)
  end

  def as_json(*)
    {
      projet: MessagesDuCollectif.projet_json(library, user),
      tableau: { id: @tableau.id, title: MessagesDuCollectif.titre, premier: true },
      admin: MessagesDuCollectif.admin?(user, hub),
      message: corps_du_message,
      **fil(message, user),
      lecteurs: lecteurs,
      edit: edit
    }
  end

  def body_editable? = FilDuRecording.source_editable_avec_pieces?(message.recordable.body)

  private

  # « Lu par » (Michael, 2026-12-15 : visible de tous) et « Pas encore lu » :
  # l'audience est celle du message (tous les membres actifs, ou ses groupes).
  def lecteurs
    seen = RecordingReaders.new(message).vus
    already = seen.map { |l| l.user.id } << message.creator_id
    not_seen = Bibliotheque.audience_du_message(message).where(kind: "human").where.not(id: already).par_nom.to_a
    {
      vus: seen.map { |l| { id: l.user.id, name: l.user.display_name, first_seen_at: l.first_seen_at.iso8601 } },
      pas_vus: not_seen.map { |u| { id: u.id, name: u.display_name } }
    }
  end

  def edit
    m = message.recordable
    return nil unless library.writable_by?(user) && m.editable_by?(user)

    {
      body_editable: body_editable?,
      body_source_html: (source_html_avec_pieces(m.body) if body_editable?),
      categories: MySemisto::NouvellesDuMois.proposees(MessagesDuCollectif.categories(library), user, garder: m.message_category)
                                            .map { |c| { id: c.id, label: c.label, news: MySemisto::NouvellesDuMois.categorie?(c) } },
      groupes: MessagesDuCollectif.groupes_du_hub(hub, user)
    }
  end

  def corps_du_message
    m = message.recordable
    label = m.category_label.presence
    {
      id: message.id,
      title: message.title,
      status: message.status,
      category: label && { id: m.message_category&.id, label: label },
      auteur: personne(message.creator),
      created_at: message.created_at.iso8601,
      body_html: html(m.body, "h1" => "h2"),
      epingle: m.pinned?,
      note_vocale: nil,
      groupes: AudienceDuMessage.json(message)
    }
  end
end
