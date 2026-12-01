# L'accueil du Playbook : les chapitres et leurs pages, et la corbeille des
# admins (une page supprimée reste toujours récupérable).
class PlaybookController < ApplicationController
  include PlaybookAccess

  before_action :require_playbook_manager, only: :corbeille

  def index
    load_sommaire
    @a_lire = cles_a_lire
  end

  def corbeille
    load_sommaire
    @jetes = Playbook.recordings(current_hub, %w[PlaybookPage PlaybookChapter])
                     .where(status: "trashed").includes(:recordable, :creator, :parent)
                     .order(trashed_at: :desc)
  end

  private

  # Les pages clés publiées que la personne n'a pas encore marquées « lues ».
  def cles_a_lire
    Playbook.recordings(current_hub, "PlaybookPage").active
            .joins("INNER JOIN playbook_pages ON playbook_pages.id = recordings.recordable_id")
            .where(playbook_pages: { key_page: true, status: "published" })
            .where.not(recordable_id: PlaybookRead.where(user: Current.user).select(:playbook_page_id))
            .preload(:recordable).order(:id).to_a
  end
end
