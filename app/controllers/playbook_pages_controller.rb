# Les pages du Playbook. Tout le monde lit les pages publiées et les commente ;
# un admin ou un co-auteur du chapitre les ajoute, les modifie, les ordonne et
# les supprime (corbeille de la spine, récupérable par les admins).
class PlaybookPagesController < ApplicationController
  include PlaybookAccess

  before_action :set_page, only: %i[show lu historique]
  before_action :set_page_editable, only: %i[edit update deplacer]

  def show
    note_visit(@page)
    load_sommaire
    @chapitre = @page.parent
    @comments = @page.comments.includes(:recordable, :creator)
    pages = @pages_par_chapitre[@chapitre.id] || []
    i = pages.index { |p| p.id == @page.id }
    @precedente = pages[i - 1] if i&.positive?
    @suivante = pages[i + 1] if i
  end

  def new
    @chapitre = chapitre_editable!(params[:playbook_chapter_id])
    load_sommaire
    @membres = membres
  end

  def create
    chapitre = chapitre_editable!(params[:playbook_chapter_id])
    attrs = page_params
    return redirect_to new_playbook_chapter_playbook_page_path(chapitre), alert: t("playbook.flash.titre_requis") if attrs[:title].blank?

    recording = PlaybookPage.compose!(chapitre, creator: Current.user, title: attrs[:title], body: attrs[:body],
                                                status: attrs[:status].presence || "draft",
                                                key_page: attrs[:key_page] == "1", review_on: attrs[:review_on].presence,
                                                author_ids: auteurs_choisis(attrs))
    redirect_to playbook_page_path(recording), notice: t("playbook.flash.page_creee")
  end

  def edit
    load_sommaire
    @chapitre = @page.parent
    @membres = membres
  end

  def update
    attrs = page_params
    page = @page.recordable
    page.revise!(author: Current.user, title: attrs[:title], body: attrs[:body],
                 status: attrs[:status].presence || page.status, key_page: attrs[:key_page] == "1",
                 review_on: attrs[:review_on].presence)
    page.set_authors!(auteurs_choisis(attrs)) if attrs.key?(:author_ids)
    redirect_to playbook_page_path(@page), notice: t("playbook.flash.page_modifiee")
  end

  def deplacer
    PlaybookOrdre.deplacer!(@page.parent.recordable.page_recordings.to_a, @page, params[:sens])
    redirect_back fallback_location: playbook_chapter_path(@page.parent)
  end

  # « J'ai lu » — sur une page clé.
  def lu
    @page.recordable.mark_read!(Current.user)
    redirect_to playbook_page_path(@page), notice: t("playbook.flash.lu")
  end

  def historique
    load_sommaire
    @chapitre = @page.parent
    @versions = PlaybookHistorique.new(@page).entrees
  end

  private

  def set_page = @page = playbook_page!(params[:id])

  def set_page_editable
    @page = playbook_page!(params[:id])
    head :forbidden unless @page.recordable.editable_by?(Current.user)
  end

  def chapitre_editable!(id)
    chapitre = playbook_chapter!(id)
    raise ActiveRecord::RecordNotFound unless chapitre.recordable.editable_by?(Current.user)

    chapitre
  end

  def page_params
    params.require(:playbook_page).permit(:title, :body, :status, :key_page, :review_on, author_ids: [])
  end

  # Les auteurs choisis, bornés aux membres du hub ; au moins un.
  def auteurs_choisis(attrs)
    ids = Array(attrs[:author_ids]).compact_blank.map(&:to_i)
    ids = current_hub.users.where(id: ids).pluck(:id).sort_by { |id| ids.index(id) }
    ids.presence || [ Current.user.id ]
  end

  def membres = current_hub.users.where(kind: "human").par_nom.to_a
end
