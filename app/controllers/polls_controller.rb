# LES SONDAGES (2026-10-22, ouverts à toute l'équipe le 2026-10-27) : des dates
# façon Doodle (oui / peut-être / non) ou des réponses libres à plusieurs
# questions. Nés dans l'Academy, ils servent à tous les membres actifs
# (Michael, 2026-10-27) : la barre les range dans « Outils ». Hub-scopé via
# `current_hub.polls` (ISC-204) ; on crée le sondage, on partage son lien
# ouvert, on lit les réponses ; les membres invités voient un rappel dans My
# Semisto. Tout membre du hub lit et crée ; modifier, clôturer et supprimer
# restent à l'auteur, aux admins du hub et à la coordination Academy.
class PollsController < ApplicationController
  before_action :require_hub
  before_action :require_hub_member
  before_action :set_poll, only: %i[show edit update destroy close reopen]
  before_action :require_poll_manager, only: %i[edit update destroy close reopen]
  helper_method :poll_manager?

  def index
    @polls = current_hub.polls.recent_first.includes(:items)
    @response_counts = PollResponse.where(poll_id: @polls.map(&:id)).group(:poll_id).count
  end

  def new
    @poll = current_hub.polls.new(kind: Poll::KINDS.include?(params[:kind]) ? params[:kind] : "dates")
    load_form
  end

  def create
    @poll = current_hub.polls.new(created_by: Current.user)
    if @poll.apply(poll_params, rows: item_rows, member_ids: member_ids)
      redirect_to poll_path(@poll), notice: t("flash.polls.created")
    else
      load_form
      render :new, status: :unprocessable_entity
    end
  end

  def show
    @responses = @poll.responses.includes(:answers, :member)
    @tally = @poll.tally if @poll.dates?
    @invited = @poll.invited_members.order(Arel.sql("lower(coalesce(members.name, members.email))"))
    @answered_member_ids = @responses.filter_map(&:member_id)
  end

  def edit
    load_form
  end

  def update
    if @poll.apply(poll_params.except(:kind), rows: item_rows, member_ids: member_ids)
      redirect_to poll_path(@poll), notice: t("flash.polls.updated")
    else
      load_form
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    @poll.destroy!
    redirect_to polls_path, notice: t("flash.polls.deleted", title: @poll.title)
  end

  def close
    @poll.close!
    redirect_to poll_path(@poll), notice: t("flash.polls.closed")
  end

  def reopen
    @poll.reopen!
    redirect_to poll_path(@poll), notice: t("flash.polls.reopened")
  end

  private

  def require_hub_member
    head :not_found unless current_membership
  end

  def poll_manager?(poll = @poll)
    poll.created_by_id == Current.user.id || current_membership&.admin? || Current.user.granted?("academio")
  end

  def require_poll_manager
    redirect_to poll_path(@poll), alert: t("flash.polls.managers_only") unless poll_manager?
  end

  def set_poll
    @poll = current_hub.polls.find(params[:id])
  end

  def load_form
    @candidates = Poll.invitable_members(current_hub)
    @rows = @poll.items.to_a
    @rows = item_rows.map { |r| PollItem.new(r.except(:id)) } if params[:poll] && params.dig(:poll, :items)
  end

  def poll_params
    params.require(:poll).permit(*Poll::EDITABLE_ATTRIBUTES)
  end

  def item_rows
    raw = params.dig(:poll, :items)
    return [] if raw.blank?

    list = raw.respond_to?(:values) ? raw.values : raw
    list.map { |r| r.permit(:id, :date, :start_time, :end_time, :label).to_h.symbolize_keys }
  end

  # Le champ des invités envoie toujours sa liste (même vide) : l'absence du
  # champ laisse les invités tels quels.
  def member_ids
    params.dig(:poll, :member_ids) ? Array(params[:poll][:member_ids]) : nil
  end
end
