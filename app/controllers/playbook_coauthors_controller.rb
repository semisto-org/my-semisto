# Les co-auteurs d'un chapitre — accordés et retirés par un admin du hub.
class PlaybookCoauthorsController < ApplicationController
  include PlaybookAccess

  before_action :require_playbook_manager

  def create
    chapitre = playbook_chapter!(params[:playbook_chapter_id])
    user = current_hub.users.find(params.require(:user_id))
    chapitre.recordable.coauthorships.find_or_create_by!(user: user) { |c| c.granted_by = Current.user }
    redirect_to edit_playbook_chapter_path(chapitre), notice: t("playbook.flash.coauteur_ajoute", nom: user.display_name)
  end

  def destroy
    chapitre = playbook_chapter!(params[:playbook_chapter_id])
    chapitre.recordable.coauthorships.where(user_id: params[:id]).destroy_all
    redirect_to edit_playbook_chapter_path(chapitre), notice: t("playbook.flash.coauteur_retire")
  end
end
