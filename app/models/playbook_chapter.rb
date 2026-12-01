# Un chapitre du Playbook (« L'essence de Semisto », « Notre gouvernance »…).
# Son titre vit sur le recording, comme pour tout recordable ; il porte un
# chapeau riche (règle de Michael : tout descriptif a un éditeur WYSIWYG) et la
# liste des co-auteurs que Michael lui accorde.
class PlaybookChapter < ApplicationRecord
  include Recordable

  has_rich_text :description
  has_many :coauthorships, class_name: "PlaybookChapterCoauthor", dependent: :destroy
  has_many :coauthors, through: :coauthorships, source: :user

  # Composer un chapitre dans le QG du hub, en dernière position.
  def self.compose!(hub:, creator:, title:, description: nil)
    bucket = Playbook.bucket_for(hub) or raise ActiveRecord::RecordNotFound, "QG introuvable"
    position = (Playbook.recordings(hub, "PlaybookChapter").joins(
      "INNER JOIN playbook_chapters ON playbook_chapters.id = recordings.recordable_id"
    ).maximum("playbook_chapters.position") || -1) + 1
    recording = Recording.compose!(bucket: bucket, creator: creator, title: title,
                                   recordable: new(position: position))
    recording.recordable.update!(description: description) if description.present?
    recording.record_event!(actor: creator, action: "created")
    recording
  end

  # Michael : une page supprimée reste TOUJOURS récupérable par les admins.
  # La purge des 30 jours (`TrashPurgeJob`) ne l'emporte donc jamais.
  def purgeable? = false

  def coauthor?(user) = user.present? && coauthorships.exists?(user: user)

  def editable_by?(user, hub = recording&.bucket&.hub)
    Playbook.gestionnaire?(user, hub) || coauthor?(user)
  end

  # Les pages vivantes du chapitre, dans leur ordre.
  def page_recordings
    return Recording.none unless recording

    recording.children.active.where(recordable_type: "PlaybookPage")
      .joins("INNER JOIN playbook_pages ON playbook_pages.id = recordings.recordable_id")
      .preload(:recordable)
      .order("playbook_pages.position ASC, recordings.id ASC")
  end

  # Ce que `user` voit du chapitre : les pages publiées, et toutes les autres
  # s'il peut écrire ici.
  def visible_page_recordings(user)
    pages = page_recordings
    return pages if editable_by?(user)

    pages.where(playbook_pages: { status: "published" })
  end
end
