# Une rétrospective (2026-10-27) — la page guidée qui suit la trame : préparation,
# timeline, After Action Review, KISS, décisions, suivi. Les champs s'enregistrent
# un par un, sans bouton (`retro_autosave_controller.js`).
class RetrospectivesController < ApplicationController
  before_action :require_hub

  def new
    @board = visible_recording!("RetrospectiveBoard", params[:retrospective_board_id])
    # Le formulaire vit dans l'app React (`RedirectionReact`), sauf pour une session Academy ou un
    # outil éteint : la page v1 reste alors servie.
    return if redirige_recording_vers_react(@board)

    @members = @board.bucket.assignable_users.reject(&:ai?)
  end

  def create
    board = visible_recording!("RetrospectiveBoard", params[:retrospective_board_id])
    p = params.fetch(:retrospective, {}).permit(:title, :kind, :held_on, :facilitator_id)
    recording = Retrospective.start!(board, creator: Current.user, title: p[:title], kind: p[:kind],
                                            held_on: p[:held_on], facilitator_id: p[:facilitator_id])
    redirect_to retrospective_path(recording), notice: t("retrospectives.flash.created")
  end

  def show
    @recording = visible_recording!("Retrospective", params[:id])
    # La rétrospective guidée vit dans l'app React (`RedirectionReact`), sauf pour une session
    # Academy ou un outil éteint : la page v1 reste alors servie. Le tableau est celui de la rétro.
    return if redirige_recording_vers_react(@recording, board: @recording.parent_id)

    @retro = @recording.recordable
    @project = @recording.bucket
    @members = @project.assignable_users.reject(&:ai?)
    @notes = @retro.notes.group_by { |r| r.recordable.kind }
    @actions = @retro.actions
    @votes_left = @retro.votes_left(Current.user)
    @comments = @recording.comments.includes(:recordable, :creator)
    @steps = @retro.steps
    @step = params[:step].presence_in(@steps) || @steps.first
  end

  # Un champ (ou quelques-uns) à la fois. En JSON pour l'enregistrement en
  # direct ; sans JS, le formulaire revient à la page.
  def update
    recording = visible_recording!("Retrospective", params[:id])
    retro = recording.recordable
    attrs = params.fetch(:retrospective, {}).permit(
      :title, :kind, :held_on, :facilitator_id, :follow_up_on, *Retrospective::TEXT_FIELDS,
      project_sheet: Retrospective::SHEET_ROWS.index_with { Retrospective::SHEET_COLUMNS },
      aar: Retrospective::AAR_AXES.index_with { Retrospective::AAR_COLUMNS },
      checklist: Retrospective::CHECKLIST_ITEMS,
      follow_up_observations: Retrospective::OBSERVATIONS
    )
    recording.update!(title: attrs[:title]) if attrs[:title].present?
    retro.apply_fields!(attrs.except(:title))
    respond_to do |format|
      format.json { render json: { ok: true } }
      format.html { redirect_to retrospective_path(recording, step: params[:step].presence), notice: t("retrospectives.flash.saved") }
    end
  end

  def follow_up
    recording = visible_recording!("Retrospective", params[:id])
    followed = recording.recordable.start_follow_up!(creator: Current.user)
    redirect_to retrospective_path(followed), notice: t("retrospectives.flash.follow_up_created")
  end
end
