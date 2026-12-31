# Une page du Playbook. Son titre vit sur le recording, son parent est le
# recording de son chapitre. Elle porte :
#   - un corps Lexxy (texte, images, vidéos, documents) ;
#   - un statut : Brouillon › À valider › Publié — seule une page publiée est
#     montrée à toute l'équipe ;
#   - ses auteurs, montrés en tête (avatar et prénom), abonnés à la page ;
#   - une date de révision : arrivée à échéance, les auteurs reçoivent un rappel ;
#   - « page clé » : on y demande « J'ai lu » ;
#   - l'historique de ses versions.
class PlaybookPage < ApplicationRecord
  include Recordable
  include BodyMentions

  STATUSES = %w[draft review published].freeze

  has_rich_text :body
  has_many :page_authors, -> { order(:position, :id) }, class_name: "PlaybookPageAuthor", dependent: :destroy
  has_many :authors, through: :page_authors, source: :user
  has_many :versions, -> { order(created_at: :desc, id: :desc) }, class_name: "PlaybookPageVersion", dependent: :destroy
  has_many :reads, class_name: "PlaybookRead", dependent: :destroy

  validates :status, inclusion: { in: STATUSES }

  def published? = status == "published"
  def draft? = status == "draft"

  def chapter = recording&.parent&.recordable

  def editable_by?(user) = chapter&.editable_by?(user) || false

  def visible_to?(user) = published? || editable_by?(user)

  # Composer une page dans un chapitre, en dernière position. L'auteur est
  # posé et abonné ; les co-auteurs du chapitre ne sont pas auteurs d'office.
  def self.compose!(chapter_recording, creator:, title:, body: nil, status: "draft", key_page: false,
                    review_on: nil, author_ids: nil, notion_id: nil)
    position = (chapter_recording.recordable.page_recordings.maximum("playbook_pages.position") || -1) + 1
    page = new(position: position, status: status, key_page: key_page, review_on: review_on, notion_id: notion_id)
    recording = Recording.compose!(bucket: chapter_recording.bucket, creator: creator, parent: chapter_recording,
                                   title: title, recordable: page)
    recording.recordable.update!(body: with_sendings(body)) if body.present?
    recording.recordable.set_authors!(author_ids.presence || [ creator.id ])
    recording.subscribe!(creator)
    recording.record_event!(actor: creator, action: "created")
    recording
  end

  # Modifier une page : la version d'AVANT est gardée (titre et corps), puis
  # le titre, le corps et les réglages. Qui modifie devient auteur.
  def revised!(author:, title: nil, body: nil, **settings)
    body = self.class.with_sendings(body) unless body.nil?
    change_body = !body.nil? && body.to_s != self.body.to_s
    change_title = title.present? && title != recording.title
    if change_body || change_title
      versions.create!(author: author, title: recording.title, body: self.body.to_s)
    end
    recording.update!(title: title) if change_title
    self.body = body if change_body
    assign_attributes(settings.slice(:status, :key_page, :review_on))
    self.review_reminded_on = nil if review_on_changed?
    save!
    add_author!(author) if change_body || change_title
    recording.record_event!(actor: author, action: "updated")
    recording
  end

  # Un fichier envoyé par l'API (`POST /direct_uploads`) s'insère dans le corps
  # par `<action-text-attachment signed-id="…">` : on le change en pièce jointe
  # ActionText (image, vidéo ou document affiché dans la page). C'est la porte
  # de l'import du Manuel depuis Notion. Un identifiant inconnu est retiré.
  def self.with_sendings(html)
    return html unless html.to_s.include?("signed-id")

    fragment = Nokogiri::HTML::DocumentFragment.parse(html.to_s)
    fragment.css("action-text-attachment[signed-id]").each do |node|
      blob = ActiveStorage::Blob.find_signed(node["signed-id"])
      if blob
        record = ActionText::Attachment.from_attachable(blob, caption: node["caption"].presence)
        node.replace(Nokogiri::HTML::DocumentFragment.parse(record.to_html))
      else
        node.remove
      end
    end
    fragment.to_html
  end

  def set_authors!(user_ids)
    ids = Array(user_ids).map(&:to_i).uniq
    transaction do
      page_authors.where.not(user_id: ids).destroy_all
      ids.each_with_index do |id, i|
        page_authors.find_or_initialize_by(user_id: id).update!(position: i)
      end
    end
    page_authors.reset
    authors.reload.each { |u| recording&.subscribe!(u) }
  end

  def add_author!(user)
    return if page_authors.exists?(user: user)

    page_authors.create!(user: user, position: (page_authors.maximum(:position) || -1) + 1)
    recording&.subscribe!(user)
  end

  # Michael : une page supprimée reste TOUJOURS récupérable par les admins.
  # La purge des 30 jours (`TrashPurgeJob`) ne l'emporte donc jamais.
  def purgeable? = false

  def read_by?(user) = user.present? && reads.exists?(user: user)

  def mark_read!(user) = reads.find_or_create_by!(user: user)

  # La date de révision est passée et les auteurs n'ont pas encore été
  # prévenus pour CETTE date.
  def review_due?(today = Date.current)
    review_on.present? && review_on <= today && (review_reminded_on.nil? || review_reminded_on < review_on)
  end
end
