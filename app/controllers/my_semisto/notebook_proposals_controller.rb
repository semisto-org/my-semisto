module MySemisto
  # 2026-10-23 — Carnets : un membre PROPOSE un sujet de carnet (titre,
  # descriptif), AVANT de l'écrire. Le circuit éditorial (`Notebook::Editorial`)
  # le mène ensuite : sujet validé par les relecteurs, manuscrit envoyé ici
  # (une nouvelle version remplace la précédente), validé, mis en forme,
  # publié. Le membre suit tout dans « Mes propositions ».
  #   new/create  → proposer un sujet.
  #   manuscript  → envoyer (ou renvoyer) son manuscrit.
  #   destroy     → retirer sa proposition tant qu'elle n'est pas en mise en forme.
  class NotebookProposalsController < BaseController
    before_action :require_asbl_member!
    before_action :refuse_impersonation, only: %i[create manuscript destroy]
    before_action :set_hubs, only: %i[new create]

    def new
      return if redirects_to_react

      @notebook = Notebook.new(hub: @hubs.first)
    end

    def create
      hub = @hubs.find_by(id: params.dig(:notebook, :hub_id)) || (@hubs.first if @hubs.one?)
      @notebook = Notebook.propose(member: current_member, hub: hub,
                               attributes: params.fetch(:notebook, {}).permit(*Notebook::EDITABLE_ATTRIBUTES))
      if @notebook.persisted?
        redirect_to my_semisto_path("/notebooks"), notice: t("carnets.proposals.flash.sent")
      else
        render :new, status: :unprocessable_entity
      end
    end

    def manuscript
      notebook = Notebook.proposed_by_member(current_member).find_by(id: params[:id])
      return head(:not_found) unless notebook
      return redirect_to(my_semisto_path("/notebooks"), alert: t("carnets.proposals.flash.manuscript_missing")) if params[:manuscript].blank?

      notebook.submit_manuscript!(params[:manuscript])
      redirect_to my_semisto_path("/notebooks") + "#proposition-#{notebook.id}", notice: t("carnets.proposals.flash.manuscript_sent")
    rescue Notebook::Editorial::StepRefused
      redirect_to my_semisto_path("/notebooks"), alert: t("carnets.workshop.flash.stale")
    rescue ActiveRecord::RecordInvalid
      redirect_to my_semisto_path("/notebooks") + "#proposition-#{notebook.id}", alert: notebook.errors.full_messages.to_sentence
    end

    def destroy
      notebook = Notebook.proposed_by_member(current_member).find_by(id: params[:id])
      return head(:not_found) unless notebook&.withdrawable?

      notebook.destroy!
      redirect_to my_semisto_path("/notebooks"), notice: t("carnets.proposals.flash.withdrawn")
    end

    private

    def set_hubs
      @hubs = Hub.where(id: current_member.member_enrollments.select(:hub_id)).order(:name)
    end

    def refuse_impersonation
      redirect_to my_semisto_path("/notebooks"), alert: t("carnets.impersonation_refused") if impersonating?
    end
  end
end
