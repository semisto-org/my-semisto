class HillChartSnapshotsController < ApplicationController
  before_action :require_hub

  # "Discuss" target (ISC-142/145): a single snapshot with its comment thread.
  # Same spine as messages/cards — comments are recordings parented here.
  def show
    @snapshot = visible_recording!("HillChartSnapshot", params[:id])
    @todoset = @snapshot.parent
    @lists_by_id = @todoset.children.where(recordable_type: "Todolist").index_by(&:id)
    @comments = @snapshot.comments.includes(:creator)
    @snapshot.mark_read!(Current.user)
  end
end
