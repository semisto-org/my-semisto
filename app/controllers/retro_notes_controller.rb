# Les post-its d'une rétro (2026-10-27) : on les colle et on vote
# pour les pistes KISS. On les retire par la corbeille de la spine
# (`PATCH /recordings/:id/trash`), comme tout le reste.
class RetroNotesController < ApplicationController
  before_action :require_hub

  def create
    retro = visible_recording!("Retrospective", params[:retrospective_id])
    p = params.require(:retro_note).permit(:kind, :text)
    if p[:text].present? && RetroNote::KINDS.include?(p[:kind])
      retro.recordable.add_note!(kind: p[:kind], text: p[:text], creator: Current.user)
    end
    redirect_to retrospective_path(retro, step: RetroNote::KISS_KINDS.include?(p[:kind].to_s) ? "kiss" : "timeline")
  end

  # Un post-it n'a pas de page à lui : il vit sur sa rétro.
  def show
    note = visible_recording!("RetroNote", params[:id])
    redirect_to retrospective_path(note.parent, step: note.recordable.step, anchor: "retro_note_#{note.id}")
  end

  def vote
    note = visible_recording!("RetroNote", params[:id])
    on = !note.recordable.voted_by?(Current.user)
    unless note.recordable.vote!(Current.user, on: on)
      flash[:alert] = t("retrospectives.flash.no_votes_left", count: Retrospective::VOTES_PER_PERSON)
    end
    redirect_to retrospective_path(note.parent, step: "kiss")
  end
end
