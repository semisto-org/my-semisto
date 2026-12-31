# L'outil « Rétrospective » d'un projet (2026-10-27) : la liste de ses rétros.
class RetrospectiveBoardsController < ApplicationController
  before_action :require_hub

  def show
    @board = visible_recording!("RetrospectiveBoard", params[:id])
    # La liste des rétros vit dans l'app React (`ReactRedirect`), sauf pour une session Academy, un outil éteint,
    # la prise d'identité et `?ancienne=1` (la page que mesurent les sondes des lentilles).
    return if redirects_tool_to_react(@board)

    @retrospectives = @board.children.where(recordable_type: "Retrospective").active
                            .includes(:recordable, :creator).order(created_at: :desc)
  end
end
