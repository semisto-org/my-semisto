module Public
  # Renders a single recording read-only for an unauthenticated visitor, keyed
  # solely on the public-link token (Basecamp art. 1098). GET-only.
  #
  # Security boundary:
  #   * A token resolves to exactly ONE recording — no hub/project listing leaks.
  #   * Inactive/unknown tokens, and trashed/archived recordings, return 404.
  #   * Only Document, Message and ScheduleEntry recordables are renderable
  #     publicly. Any other type returns 404 — a token never exposes an
  #     unintended recordable kind.
  #   * A ScheduleEntry shows its MINUTES (compte-rendu) and nothing else of the
  #     meeting: no agenda, notes, transcript, comments or links. Without
  #     minutes, it is not shareable at all (2026-11-27, Michael: « passer le
  #     compte-rendu à une personne extérieure »).
  class RecordingsController < BaseController
    VIEWABLE_TYPES = %w[Document Message ScheduleEntry].freeze

    # The single gate both the share control and the viewer read: a type the
    # viewer can render, and, for an event, a compte-rendu to show.
    def self.shareable?(recording)
      return false unless recording && VIEWABLE_TYPES.include?(recording.recordable_type)
      return true unless recording.recordable_type == "ScheduleEntry"

      recording.recordable&.minutes? || false
    end

    def show
      @public_link = PublicLink.live(params[:token])
      return unavailable unless @public_link

      @recording = @public_link.recording
      return unavailable unless @recording&.status == "active"
      return unavailable unless self.class.shareable?(@recording)

      return render(:minutes) if @recording.recordable_type == "ScheduleEntry"

      @comments = @public_link.visible_comments
    end

    private

    # ISC-156 — un lien révoqué (ou inconnu, ou pointant une chose mise à la
    # corbeille) rendait un 404 NU : le destinataire voyait la page d'erreur du
    # navigateur et ne pouvait pas distinguer « ce lien a été retiré » d'une
    # application en panne. Il reçoit maintenant une page qui le dit.
    #
    # Une SEULE page pour tous les motifs, volontairement : distinguer « jeton
    # inconnu » de « lien révoqué » confirmerait à un visiteur qu'un jeton a
    # existé. Le statut reste 404 — la ressource n'est pas là.
    def unavailable
      render :unavailable, status: :not_found
    end
  end
end
