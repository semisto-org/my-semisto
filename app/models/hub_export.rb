# #813 — l'export complet des données d'un hub. La réversibilité : le jour où
# Terranova ne convient plus, le travail de l'association doit pouvoir sortir
# avec elle.
class HubExport < ApplicationRecord
  STATUSES = %w[pending running ready failed].freeze
  # Une archive qui contient TOUT le travail d'une association ne reste pas
  # téléchargeable indéfiniment : un lien oublié dans une boîte mail est une
  # fuite qui attend son heure.
  RETENTION = 7.days

  belongs_to :hub
  belongs_to :requester, class_name: "User"
  has_one_attached :archive

  validates :status, inclusion: { in: STATUSES }

  scope :recent, -> { order(created_at: :desc) }

  def ready? = status == "ready"
  def failed? = status == "failed"
  def running? = %w[pending running].include?(status)
  def expired? = expires_at.present? && expires_at < Time.current
  # « Téléchargeable » n'est pas « prête » : une archive périmée reste en base
  # (elle dit qu'un export a eu lieu) mais sa porte est fermée.
  def downloadable? = ready? && !expired? && archive.attached?
end
