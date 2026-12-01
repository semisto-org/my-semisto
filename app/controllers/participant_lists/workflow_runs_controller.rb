module ParticipantLists
  # 2026-10-28 — les gestes sur UNE échéance du workflow d'une session :
  # envoyer un email à relire (ou réessayer), passer, rétablir, décaler.
  # Porte Projecto, gardée par la visibilité du recording — aucun grant.
  class WorkflowRunsController < ApplicationController
    before_action :require_hub
    before_action :set_run

    def deliver
      done = @runner.send_now!(@run)
      back(done && @run.reload.done? ? :sent : :not_sent)
    end

    def skip
      back(@runner.skip!(@run) ? :skipped : :refused)
    end

    def restore
      back(@runner.restore!(@run) ? :restored : :refused)
    end

    def shift
      days = params[:days].to_i
      return back(:refused) if days.zero? || days.abs > 365

      back(@runner.shift!(@run, days) ? :shifted : :refused)
    end

    private

    def set_run
      @list = visible_recording!("ParticipantList", params[:participant_list_id])
      @activity = @list.bucket
      raise ActiveRecord::RecordNotFound unless @activity.academy?
      return head(:forbidden) if lecture_seule?(@list)

      @run = @activity.workflow_runs.find(params[:id])
      @runner = Academio::WorkflowRunner.new(@activity)
    end

    def back(key)
      flash_key = %i[refused not_sent].include?(key) ? :alert : :notice
      redirect_to participant_list_workflow_path(@list, anchor: "run-#{@run.id}"),
                  flash_key => t("academio.workflow.session.flash.#{key}")
    end
  end
end
