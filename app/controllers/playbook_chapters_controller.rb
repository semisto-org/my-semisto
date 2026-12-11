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
    @chapitre = playbook_chapter!(params[:id])
    # Le formulaire React (`/app/playbook/chapitres/:id/modifier`) garde le descriptif avec ses pièces jointes ; un
    # descriptif qu'il ne sait pas garder (vidéo, cadre intégré) et `?ancienne=1` gardent le formulaire v1.
    return if params[:ancienne].blank? && EditeurRiche.relisible_avec_pieces?(@chapitre.recordable.description) && redirige_vers_react(id: @chapitre.id)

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
