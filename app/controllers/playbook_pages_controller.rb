# Les pages du Playbook. Tout le monde lit les pages publiées et les commente ;
# un admin ou un co-auteur du chapitre les ajoute, les modifie, les ordonne et
# les supprime (corbeille de la spine, récupérable par les admins).
class PlaybookPagesController < ApplicationController
  include PlaybookAccess

  before_action :set_page, only: %i[lu]
  before_action :set_page_editable, only: %i[edit update deplacer]

  def create
    chapter = editable_chapter!(params[:playbook_chapter_id])
    attrs = page_params
    return redirect_to new_playbook_chapter_playbook_page_path(chapter), alert: t("playbook.flash.titre_requis") if attrs[:title].blank?

    recording = PlaybookPage.compose!(chapter, creator: Current.user, title: attrs[:title], body: attrs[:body],
                                                status: attrs[:status].presence || "draft",
                                                key_page: attrs[:key_page] == "1", review_on: attrs[:review_on].presence,
                                                author_ids: chosen_authors(attrs))
    redirect_to playbook_page_path(recording), notice: t("playbook.flash.page_creee")
  end

  def edit
    # Le formulaire React (`/app/playbook/pages/:id/edit`) garde le texte avec ses pièces jointes ; un texte qu'il ne
    # sait pas garder (vidéo, cadre intégré) et `?ancienne=1` gardent le formulaire v1.
    return if params[:ancienne].blank? && RichEditor.readable_back_with_attachments?(@page.recordable.body) && redirects_to_react(id: @page.id)

    load_table_of_contents
    @chapter = @page.parent
    @members = membres
  end

  def update
    attrs = page_params
    page = @page.recordable
    page.revised!(author: Current.user, title: attrs[:title], body: attrs[:body],
                 status: attrs[:status].presence || page.status, key_page: attrs[:key_page] == "1",
                 review_on: attrs[:review_on].presence)
    page.set_authors!(chosen_authors(attrs)) if attrs.key?(:author_ids)
    redirect_to playbook_page_path(@page), notice: t("playbook.flash.page_modifiee")
  end

  def deplacer
    PlaybookOrder.deplacer!(@page.parent.recordable.page_recordings.to_a, @page, params[:direction])
    redirect_back fallback_location: playbook_chapter_path(@page.parent)
  end

  # « J'ai lu » — sur une page clé.
  def lu
    @page.recordable.mark_read!(Current.user)
    redirect_to playbook_page_path(@page), notice: t("playbook.flash.lu")
  end

  private

  def set_page = @page = playbook_page!(params[:id])

  def set_page_editable
    @page = playbook_page!(params[:id])
    head :forbidden unless @page.recordable.editable_by?(Current.user)
  end

  def editable_chapter!(id)
    chapter = playbook_chapter!(id)
    raise ActiveRecord::RecordNotFound unless chapter.recordable.editable_by?(Current.user)

    chapter
  end

  def page_params
    params.require(:playbook_page).permit(:title, :body, :status, :key_page, :review_on, author_ids: [])
  end

  # Les auteurs choisis, bornés aux membres du hub ; au moins un.
  def chosen_authors(attrs)
    ids = Array(attrs[:author_ids]).compact_blank.map(&:to_i)
    ids = current_hub.users.where(id: ids).pluck(:id).sort_by { |id| ids.index(id) }
    ids.presence || [ Current.user.id ]
  end

  def membres = current_hub.users.where(kind: "human").par_nom.to_a
end
