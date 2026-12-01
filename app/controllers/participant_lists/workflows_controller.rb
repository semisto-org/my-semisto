module ParticipantLists
  # 2026-10-28 — L'ONGLET « WORKFLOW » D'UNE SESSION : ce que le workflow du
  # type d'activité prévoit pour CETTE session, daté d'après ses séances, et où
  # on en est (Academio::WorkflowPlanner / WorkflowRunner).
  #
  # Rien ne part tant que la session n'a pas été LANCÉE : un déploiement ne
  # réveille aucune session existante, chacune se lance d'un clic, après qu'on a
  # vu ce qui allait se passer.
  #
  # Porte Projecto, gardée par la visibilité du recording — aucun grant.
  class WorkflowsController < ApplicationController
    before_action :require_hub
    before_action :set_session
    before_action :require_writer, except: :show

    def show
      @header = Academio::SessionHeader.new(@list)
      @lecture = lecture_seule?(@list)
      @type = @activity.training_type
      @steps = @type ? @type.workflow_steps.includes(:actions).to_a : []
      @runs = @activity.workflow_started_at ? Academio::WorkflowPlanner.sync!(@activity).includes(:step, :action).to_a : []
      @runs_by_phase = @runs.sort_by { |r| [ r.due_at ? 0 : 1, r.due_at || Time.zone.at(0), r.step&.position.to_i, r.id ] }
                            .group_by(&:phase)
      @checks = Academio::SessionWorkflow.checks(@activity)
      @people = @activity.hub.users.where(kind: "human").par_nom.to_a unless @lecture
    end

    def start
      result = Academio::SessionWorkflow.start!(@activity)
      flash_key = result == :no_steps ? :alert : :notice
      redirect_to participant_list_workflow_path(@list), flash_key => t("academio.workflow.session.flash.#{result}")
    end

    def publish
      missing = Academio::SessionWorkflow.publish!(@activity)
      if missing.any?
        labels = missing.map { |c| t("academio.workflow.auto_checks.#{c}") }.join(", ")
        return redirect_to participant_list_workflow_path(@list), alert: t("academio.workflow.session.flash.publish_missing", missing: labels)
      end

      redirect_to participant_list_workflow_path(@list), notice: t("academio.workflow.session.flash.published")
    end

    def roles
      @activity.update_columns(workflow_roles: Academio::WorkflowRoles.sanitize(@activity.hub, params[:roles]&.permit!.to_h),
                               updated_at: Time.current)
      redirect_to participant_list_workflow_path(@list), notice: t("academio.workflow.session.flash.roles_saved")
    end

    private

    def set_session
      @list = visible_recording!("ParticipantList", params[:participant_list_id])
      @activity = @list.bucket
      raise ActiveRecord::RecordNotFound unless @activity.academy?
    end

    def require_writer
      head :forbidden if lecture_seule?(@list)
    end
  end
end
