# Les chapitres du Playbook : les admins du hub les créent, les renomment et
# les ordonnent. Les écrans sont en React (`/app/playbook`, API
# `MyPlaybookEditionController`) ; reste ici le formulaire v1, pour une
# présentation qui porte des pièces jointes, et les gestes qu'il poste.
class PlaybookChaptersController < ApplicationController
  include PlaybookAccess

  before_action :require_playbook_manager

  def create
    attrs = params.require(:playbook_chapter).permit(:title, :description)
    return redirect_to new_playbook_chapter_path, alert: t("playbook.flash.titre_requis") if attrs[:title].blank?

    recording = PlaybookChapter.compose!(hub: current_hub, creator: Current.user,
                                         title: attrs[:title], description: attrs[:description])
    redirect_to playbook_chapter_path(recording), notice: t("playbook.flash.chapitre_cree")
  end

  def edit
    @chapter = playbook_chapter!(params[:id])
    # Le formulaire React (`/app/playbook/chapters/:id/edit`) garde le descriptif avec ses pièces jointes ; un
    # descriptif qu'il ne sait pas garder (vidéo, cadre intégré) et `?ancienne=1` gardent le formulaire v1.
    return if params[:ancienne].blank? && RichEditor.readable_back_with_attachments?(@chapter.recordable.description) && redirects_to_react(id: @chapter.id)

    load_table_of_contents
    @members = current_hub.users.where(kind: "human").par_nom.to_a
  end

  def update
    chapter = playbook_chapter!(params[:id])
    attrs = params.require(:playbook_chapter).permit(:title, :description)
    chapter.update!(title: attrs[:title]) if attrs[:title].present?
    chapter.recordable.update!(description: attrs[:description]) if attrs.key?(:description)
    chapter.record_event!(actor: Current.user, action: "updated")
    redirect_to playbook_chapter_path(chapter), notice: t("playbook.flash.chapitre_modifie")
  end

  # Monter ou descendre un chapitre d'un cran.
  def deplacer
    chapter = playbook_chapter!(params[:id])
    PlaybookOrder.deplacer!(Playbook.chapters(current_hub).to_a, chapter, params[:direction])
    redirect_back fallback_location: playbook_path
  end
end
