# Les chapitres du Playbook : les admins du hub les créent, les renomment et
# les ordonnent ; chacun y lit les pages publiées.
class PlaybookChaptersController < ApplicationController
  include PlaybookAccess

  before_action :require_playbook_manager, except: :show

  def show
    @chapitre = playbook_chapter!(params[:id])
    note_visit(@chapitre)
    load_sommaire
    @pages = @pages_par_chapitre[@chapitre.id] || []
  end

  def new
    load_sommaire
  end

  def create
    attrs = params.require(:playbook_chapter).permit(:title, :description)
    return redirect_to new_playbook_chapter_path, alert: t("playbook.flash.titre_requis") if attrs[:title].blank?

    recording = PlaybookChapter.compose!(hub: current_hub, creator: Current.user,
                                         title: attrs[:title], description: attrs[:description])
    redirect_to playbook_chapter_path(recording), notice: t("playbook.flash.chapitre_cree")
  end

  def edit
    @chapitre = playbook_chapter!(params[:id])
    load_sommaire
    @membres = current_hub.users.where(kind: "human").par_nom.to_a
  end

  def update
    chapitre = playbook_chapter!(params[:id])
    attrs = params.require(:playbook_chapter).permit(:title, :description)
    chapitre.update!(title: attrs[:title]) if attrs[:title].present?
    chapitre.recordable.update!(description: attrs[:description]) if attrs.key?(:description)
    chapitre.record_event!(actor: Current.user, action: "updated")
    redirect_to playbook_chapter_path(chapitre), notice: t("playbook.flash.chapitre_modifie")
  end

  # Monter ou descendre un chapitre d'un cran.
  def deplacer
    chapitre = playbook_chapter!(params[:id])
    PlaybookOrdre.deplacer!(Playbook.chapitres(current_hub).to_a, chapitre, params[:sens])
    redirect_back fallback_location: playbook_path
  end
end
