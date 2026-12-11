class InboxesController < ApplicationController
  before_action :require_hub

  def show
    @recording = visible_recording!("Inbox", params[:id])
    # La boîte vit dans l'app React (`RedirectionReact`), sauf pour une session Academy, un outil éteint, la prise
    # d'identité et `?ancienne=1` (la page que mesurent les sondes des lentilles).
    return if redirige_outil_vers_react(@recording)

    @inbox = @recording.recordable
    # Polymorphic delegated_type → preload the recordable + its rich-text body
    # and the creator so the list renders without N+1 (snippet, from, par {X}).
    @forwards = @recording.children
                          .where(recordable_type: "InboxForward")
                          .includes(:creator, recordable: { rich_text_body: {} })
                          .order(created_at: :desc)
    # Comment counts in one query (avoid N+1 on the list's 💬 badge).
    @comment_counts = Recording.where(parent_id: @forwards.map(&:id), recordable_type: "Comment")
                               .group(:parent_id).count
  end
end
