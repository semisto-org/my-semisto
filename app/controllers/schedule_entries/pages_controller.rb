module ScheduleEntries
  # G9 — création de la PAGE riche d'un événement calendaire. La page = un
  # `Document` recordable rattaché comme ENFANT de la Recording du `ScheduleEntry`
  # (mécanisme `parent_id`, pas de FK dédiée, pas de migration). Le Document hérite
  # ainsi commentaires/versions/pièces jointes/recherche/API du socle.
  #
  # Ce contrôleur ne porte QUE new/create. Le show/edit/update réutilisent
  # `DocumentsController` (top-level, agnostique du parent) : la mécanique de
  # versions (snapshot dans `document_versions`) n'est pas réinventée.
  class PagesController < ApplicationController
    include RedirigeEvenementVersReact

    before_action :require_hub
    before_action :set_entry

    def new
      # Idempotence UX : si la page existe déjà, on l'ouvre au lieu d'en recréer.
      if (doc = @entry.page)
        return redirect_to document_path(doc.recording)
      end
      # « Créer la page de l'événement » est un geste de la fiche React (la page, puis son éditeur riche) : la page
      # v1 y mène, vers la réunion ou l'événement selon son mode (comme `schedule_entries#show`). `?ancienne=1` garde le
      # formulaire v1 servi : le banc système `lexxy_migration_test` y prouve le collage dans l'éditeur Lexxy partagé.
      return if params[:ancienne].blank? && redirige_evenement_vers_react(@entry_recording, reunion: @entry.meeting_mode?)

      @document = Document.new
    end

    def create
      # Garde d'unicité : une seule page par événement (parité avec l'importeur).
      if (doc = @entry.page)
        return redirect_to document_path(doc.recording), notice: t("flash.event_pages.exists")
      end

      attrs = params.require(:document).permit(:title, :body)
      # La composition vit au MODÈLE (`ScheduleEntry#create_page!`) — l'API y
      # passe aussi, avec le même titre par défaut.
      recording = @entry.create_page!(by: Current.user, title: attrs[:title], body: attrs[:body])
      redirect_to document_path(recording), notice: t("flash.event_pages.created")
    end

    private

    def set_entry
      @entry_recording = visible_recording!("ScheduleEntry", params[:schedule_entry_id])
      @entry = @entry_recording.recordable
    end
  end
end
