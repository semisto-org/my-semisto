# A shareable, unauthenticated, read-only link to a single Recording
# (Basecamp art. 1098 — "Get a public link"). The token is unguessable and
# unique; deactivating a link (active=false) makes its URL return 404.
#
# Hub isolation is preserved by construction: a token resolves to exactly ONE
# recording, and the public viewer renders that recording alone — never the
# rest of its hub/project. No write path is exposed through the public route.
class PublicLink < ApplicationRecord
  has_secure_token :token, length: 24

  belongs_to :recording
  belongs_to :creator, class_name: "User"

  validates :token, presence: true, uniqueness: true

  scope :active, -> { where(active: true) }

  # Resolve a live (active) public link by its token, or nil. The single entry
  # point used by the unauthenticated viewer — keeps the "active gate" in one place.
  def self.live(token)
    active.find_by(token: token)
  end

  # « Obtenir un lien public » : le lien du recording (créé au premier geste,
  # repris ensuite — un seul lien par recording), ACTIVÉ, avec le choix
  # « inclure les commentaires ». Une case décochée n'envoie aucun paramètre :
  # `cast(nil)` vaut nil, qui écraserait le défaut `false` de la colonne NOT
  # NULL — d'où le `|| false`. Vivait dans `PublicLinksController#create` ;
  # parité interface ↔ API (2026-10-05).
  def self.publish!(recording, creator:, include_comments:)
    link = recording.public_link || recording.build_public_link(creator: creator)
    link.include_comments = ActiveModel::Type::Boolean.new.cast(include_comments) || false
    # An event's public page shows its compte-rendu alone: the comment thread
    # of a meeting is internal discussion, never published (2026-11-27).
    link.include_comments = false if recording.recordable_type == "ScheduleEntry"
    link.active = true
    link.save!
    link
  end

  def deactivate! = update!(active: false)
  def reactivate! = update!(active: true)

  # Comments shown publicly only when the creator opted in.
  def visible_comments
    return Recording.none unless include_comments
    recording.comments.includes(:recordable, :creator)
  end
end
