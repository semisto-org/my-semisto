# Les écrans du Playbook : l'équipe du hub y lit, les admins et les co-auteurs
# de chapitre y écrivent (`Playbook`). Le sommaire (chapitres et pages visibles)
# est chargé pour la colonne de gauche.
module PlaybookAccess
  extend ActiveSupport::Concern

  included do
    before_action :require_hub
    before_action :require_playbook_reader
    helper_method :playbook_manager?
  end

  private

  def require_playbook_reader
    head :not_found unless Playbook.lecteur?(Current.user, current_hub) && Playbook.bucket_for(current_hub)
  end

  def playbook_manager? = Playbook.gestionnaire?(Current.user, current_hub)

  def require_playbook_manager
    redirect_to playbook_path, alert: t("playbook.flash.admins_only") unless playbook_manager?
  end

  def load_table_of_contents
    @chapters = Playbook.chapitres(current_hub).to_a
    @pages_by_chapter = @chapters.to_h do |c|
      [ c.id, c.recordable.visible_page_recordings(Current.user).to_a ]
    end
  end

  def playbook_chapter!(id)
    Playbook.recordings(current_hub, "PlaybookChapter").active.find(id)
  end

  # Une page qu'on ne peut pas encore lire (brouillon, à valider) n'existe pas
  # pour qui ne peut pas l'écrire.
  def playbook_page!(id)
    recording = Playbook.recordings(current_hub, "PlaybookPage").active.find(id)
    raise ActiveRecord::RecordNotFound unless recording.recordable.visible_to?(Current.user)

    recording
  end
end
