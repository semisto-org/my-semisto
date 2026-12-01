# L'outil « Rétrospective » d'un projet (2026-10-27) : la liste de ses rétros.
class RetrospectiveBoardsController < ApplicationController
  before_action :require_hub

  def show
    @board = visible_recording!("RetrospectiveBoard", params[:id])
    @retrospectives = @board.children.where(recordable_type: "Retrospective").active
                            .includes(:recordable, :creator).order(created_at: :desc)
  end
end
