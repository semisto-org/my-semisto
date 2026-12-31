module MySemisto
  # 2026-10-23 — Carnets, phase 2 : les DEMANDES de sujets. Un membre demande un
  # carnet sur un sujet, les autres votent pour ; les plus demandées montent.
  #   index         → les demandes ouvertes (par votes), puis celles réalisées.
  #   create        → poser une demande (son auteur vote d'office).
  #   vote/unvote   → voter, retirer son vote.
  #   destroy       → retirer SA demande, tant que personne d'autre n'a voté.
  class NotebookRequestsController < BaseController
    before_action :require_asbl_member!
    before_action :refuse_impersonation, only: %i[create vote unvote destroy]
    before_action :set_hubs, only: %i[index create]
    before_action :set_request, only: %i[vote unvote destroy]

    def index
      return if redirects_to_react

      @new_request = NotebookRequest.new(hub: @hubs.first)
      load_lists
    end

    def create
      hub = @hubs.find_by(id: params.dig(:notebook_request, :hub_id)) || (@hubs.first if @hubs.one?)
      @new_request = NotebookRequest.new(hub: hub, member: current_member,
                                   **params.fetch(:notebook_request, {}).permit(:title, :description).to_h.symbolize_keys)
      if hub && @new_request.save
        redirect_to my_semisto_path("/notebooks/requests"), notice: t("carnets.requests.flash.created")
      else
        @new_request.errors.add(:hub, :blank) unless hub
        load_lists
        render :index, status: :unprocessable_entity
      end
    end

    def vote
      @notebook_request.vote!(current_member)
      redirect_back_to_list
    end

    def unvote
      @notebook_request.unvote!(current_member)
      redirect_back_to_list
    end

    def destroy
      unless @notebook_request.member_id == current_member.id && @notebook_request.open? &&
             !@notebook_request.votes.where.not(member_id: current_member.id).exists?
        return redirect_back_to_list(alert: t("carnets.requests.flash.cannot_withdraw"))
      end

      @notebook_request.destroy!
      redirect_back_to_list(notice: t("carnets.requests.flash.withdrawn"))
    end

    private

    def load_lists
      visible = NotebookRequest.visible_to(current_member)
      @open_requests = visible.unresolved.by_votes.includes(:member, :rich_text_description).to_a
      @fulfilled = visible.where(status: "fulfilled").order(resolved_at: :desc).includes(:notebook).limit(20).to_a
      @my_votes = NotebookRequestVote.where(member: current_member, carnet_request_id: @open_requests.map(&:id)).pluck(:carnet_request_id).to_set
    end

    def set_hubs
      @hubs = Hub.where(id: current_member.member_enrollments.select(:hub_id)).order(:name)
    end

    def set_request
      @notebook_request = NotebookRequest.visible_to(current_member).find_by(id: params[:id])
      head :not_found unless @notebook_request
    end

    def redirect_back_to_list(**flash)
      redirect_to my_semisto_path("/notebooks/requests") + (@notebook_request ? "#demande-#{@notebook_request.id}" : ""), **flash
    end

    def refuse_impersonation
      redirect_to my_semisto_path("/notebooks/requests"), alert: t("carnets.impersonation_refused") if impersonating?
    end
  end
end
