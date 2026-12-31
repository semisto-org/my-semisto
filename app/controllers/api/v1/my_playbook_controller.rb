module Api
  module V1
    # v2 : le Playbook du hub courant (`PlaybookView`), ce que lisent les écrans
    # v1 `PlaybookController#index`, `PlaybookChaptersController#show`,
    # `PlaybookPagesController#show` et `#historique`, plus le « J'ai lu » d'une
    # page clé (`PlaybookPagesController#lu`). Un jeton doit porter `projecto`.
    #
    # Les droits sont ceux de la v1 (`PlaybookAccess`) : qui n'est pas lecteur du
    # Playbook du hub (pas membre, ou pas de projet QG) reçoit 404 ; une page en
    # brouillon ou à valider n'existe pas pour qui ne peut pas l'écrire (404).
    # Ouvrir un chapitre ou une page compte une visite, comme la v1. « J'ai lu » est refusé en
    # prise d'identité (403 `impersonation_refused`) : ce serait dire qu'un autre
    # a lu la page.
    class MyPlaybookController < BaseController
      before_action -> { require_scope!(:projecto) }
      before_action :require_reader!
      before_action :load_chapter, only: :chapter
      before_action :load_page, only: %i[page history read]
      before_action :refuse_impersonation!, only: :read

      def index
        render json: { playbook: view.accueil }
      end

      def chapter
        note_visit(@recording)
        render json: { playbook_chapter: view.chapter(@recording) }
      end

      def page
        note_visit(@recording)
        render json: { playbook_page: view.page(@recording) }
      end

      def history
        render json: { playbook_history: view.history(@recording) }
      end

      # « J'ai lu » : seulement sur une page clé publiée, comme le bouton de la v1.
      def read
        page = @recording.recordable
        return render_error("not_a_key_page", :unprocessable_content) unless page.key_page && page.published?

        page.mark_read!(Current.user)
        render json: { playbook_page: PlaybookView.new(Current.user, current_hub).page(@recording), notice: I18n.t("playbook.flash.lu") }
      end

      private

      def view = @view ||= PlaybookView.new(Current.user, current_hub)

      def require_reader!
        return if performed?
        render_not_found unless current_hub && view.reader?
      end

      def load_chapter
        return if performed?
        @recording = view.recording_chapter(params[:id])
        render_not_found unless @recording
      end

      def load_page
        return if performed?
        @recording = view.page_recording(params[:id])
        render_not_found unless @recording
      end

      def refuse_impersonation!
        return if performed? || Current.impersonation.nil?
        render_error("impersonation_refused", :forbidden, message: I18n.t("playbook.impersonation_refused"))
      end

      # Comme la v1 : ouvrir une page compte une visite. Une trace de confort
      # n'échoue jamais la lecture.
      def note_visit(recording)
        RecordingVisit.touch_visit(user: Current.user, recording: recording)
      rescue StandardError
        nil
      end
    end
  end
end
