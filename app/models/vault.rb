class Vault < ApplicationRecord
  include Recordable

  # ISC-154 — couleurs de dossier (parité Basecamp : une palette dont la première
  # pastille, barrée, retire la couleur). Les valeurs sont des NOMS, pas des codes
  # hex : traduire un nom en pastille appartient au design, et `nil` est une valeur
  # légitime — « aucune couleur » n'est pas une couleur.
  COLORS = %w[yellow orange red pink purple blue green brown].freeze

  # Le rendu de la pastille. En clair plutôt qu'en classes Tailwind : une classe
  # construite dynamiquement échappe au scanner de Tailwind et sortirait sans
  # style en production — même raison qu'`avatar_bg` pour les avatars. Teintes
  # tirées du design « Humus & Prune ».
  COLOR_HEX = {
    "yellow" => "#e3b341", "orange" => "#d98032", "red" => "#c4553d", "pink" => "#c76f8e",
    "purple" => "#8b7bb0", "blue" => "#5b86a8", "green" => "#6f9a5e", "brown" => "#9c7b5a"
  }.freeze

  validates :color, inclusion: { in: COLORS }, allow_nil: true

  def color_hex = COLOR_HEX[color]

  # ISC-158 — archive zip du dossier, produite en asynchrone par VaultZipJob et
  # remise à l'utilisateur via un lien dans le coffre. Remplacée à chaque nouvelle
  # demande (l'ancienne est purgée avant la nouvelle).
  has_one_attached :archive

  # ISC-158 — les trois états de l'archive, nommés une fois ici plutôt que
  # devinés dans la vue. `archive.attached?` seul ne suffisait pas : il répond
  # « oui » pour un blob dont le FICHIER a disparu du disque (base de dev
  # importée), et c'est ce faux « oui » qui produisait un lien répondant 404.
  def archive_ready?     = archive.attached? && archive_file_present?
  def archive_missing?   = archive.attached? && !archive_file_present?
  def archive_preparing? = archive_requested_at.present? && !archive.attached?

  # V2 — « Sort manually » : l'ordre rangé à la main, tous types mêlés, est une
  # donnée du coffre (rangé par l'un, il vaut pour tous). Bornage : on ne
  # réordonne que ce qui est DANS ce coffre — un id glissé dans la requête ne
  # déplace rien d'ailleurs. #1170 (ISC-1072) — `update_all` ne déclenche aucun
  # callback, donc pas la garde d'écriture du modèle : la permission se demande
  # ici, avec le même refus que partout ailleurs.
  #
  # Vivait dans `VaultsController#reorder` ; parité interface ↔ API (2026-10-05).
  def self.reorder_children!(vault_recording, ids, actor:)
    bucket = vault_recording.bucket
    unless bucket&.writable_by?(actor)
      raise Project::ReadOnlyAccess, bucket if bucket.is_a?(Project)
      raise LibraryAccess::AccessDenied, bucket
    end

    ids = Array(ids).map(&:to_i)
    allowed = vault_recording.children.where(id: ids).pluck(:id).to_set
    Recording.transaction do
      ids.each_with_index { |id, i| Recording.where(id: id).update_all(position: i) if allowed.include?(id) }
    end
  end

  private

  def archive_file_present?
    blob = archive.blob
    blob.present? && blob.service.exist?(blob.key)
  rescue StandardError
    false
  end
end
