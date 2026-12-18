# Les SLIDES d'un point (Michael, 2026-12-17, vue réunion en cours).
#
# Un PDF, ou des images dans l'ordre où on les a choisies. Joindre, remplacer
# ou retirer les slides, avancer d'une slide, projeter : tout cela est ouvert à
# quiconque peut ÉCRIRE au projet de l'événement (`ProjectWriteGuarded`), parce
# que celui qui projette n'est pas forcément celui qui présente le point.
#
# La slide courante est PARTAGÉE : elle vit en base et chaque geste la diffuse
# sur le direct de la réunion (`MeetingChannel`), avec juste ce qu'il faut pour
# que les autres pages suivent sans tout relire.
class AgendaSlideDeck < ApplicationRecord
  include ProjectWriteGuarded

  PDF = "application/pdf"
  IMAGES = %w[image/png image/jpeg image/webp image/gif].freeze
  MAX_IMAGES = 80
  MAX_PAGES = 500

  belongs_to :agenda_item
  belongs_to :uploaded_by, class_name: "User"
  belongs_to :moved_by, class_name: "User", optional: true
  belongs_to :projector, class_name: "User", optional: true

  has_many_attached :files

  validate :fichiers_valides
  validates :page_count, numericality: { greater_than: 0, less_than_or_equal_to: MAX_PAGES }

  after_commit -> { entry&.broadcast_meeting_live! }, on: [ :create, :destroy ]

  def pdf? = files.first&.content_type == PDF

  # Le nom qu'on montre : celui du PDF, ou « 12 images ».
  def label
    return files.first.filename.to_s if pdf?

    n = files.size
    n == 1 ? files.first.filename.to_s : "#{n} images"
  end

  # Remplacer les slides : nouveaux fichiers, compteur, retour à la première.
  def replace!(blobs:, page_count:, by:)
    transaction do
      self.files = blobs
      self.page_count = blobs.first&.content_type == PDF ? page_count.to_i : blobs.size
      self.uploaded_by = by
      self.current_index = 0
      self.moved_by = nil
      save!
    end
    entry.broadcast_meeting_live!
    self
  end

  # Avancer (ou reculer) : la slide courante de TOUTE la réunion.
  def move_to!(index, by:)
    update!(current_index: index.to_i.clamp(0, page_count - 1), moved_by: by)
    diffuser_position!
    self
  end

  def project!(by:)
    update!(projector: by)
    entry.broadcast_meeting_live!
  end

  def stop_projecting!
    update!(projector: nil)
    entry.broadcast_meeting_live!
  end

  private

  def entry = agenda_item&.schedule_entry

  def projet_garde_ecriture = entry&.bucket

  # Le signal porte la position : les pages ouvertes la posent sans relire la
  # réunion entière (la même chose que ce que l'API rend à ces lecteurs).
  def diffuser_position!
    stream = entry.meeting_live_stream
    payload = { type: "slide", agenda_item_id: agenda_item_id, index: current_index, moved_by: moved_by&.display_name, moved_by_id: moved_by_id }
    ActiveRecord.after_all_transactions_commit { ActionCable.server.broadcast(stream, payload) }
  end

  def fichiers_valides
    types = files.map(&:content_type)
    if types.empty?
      errors.add(:files, :blank)
    elsif types.include?(PDF)
      errors.add(:files, "un seul PDF à la fois") unless types.size == 1
    elsif !types.all? { |t| IMAGES.include?(t) }
      errors.add(:files, "PDF ou images seulement")
    elsif types.size > MAX_IMAGES
      errors.add(:files, "#{MAX_IMAGES} images au plus")
    end
    errors.add(:agenda_item, "une pause n'a pas de slides") if agenda_item&.pause?
  end
end
