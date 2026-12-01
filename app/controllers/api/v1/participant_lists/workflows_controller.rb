module Api
  module V1
    module ParticipantLists
      # Parité (2026-10-28) — LE WORKFLOW D'UNE SESSION, jumeau de
      # `::ParticipantLists::WorkflowsController` et `WorkflowRunsController` :
      # mêmes gestes (Academio::SessionWorkflow, WorkflowRunner), même garde
      # (appartenance au projet ; lecteur seul → 403 read_only_project).
      class WorkflowsController < TrainingToolController
        def show
          list = openable_recordings.where(recordable_type: "ParticipantList").find(params[:participant_list_id])
          raise ActiveRecord::RecordNotFound unless list.bucket.academy?

          render json: payload(list.bucket)
        end

        def start
          activity = activity!
          result = ::Academio::SessionWorkflow.start!(activity)
          return render_error("no_steps", :unprocessable_content) if result == :no_steps

          render json: payload(activity.reload)
        end

        def publish
          activity = activity!
          missing = ::Academio::SessionWorkflow.publish!(activity)
          return render_error("prerequisites_missing", :unprocessable_content, missing: missing) if missing.any?

          render json: payload(activity.reload)
        end

        def roles
          activity = activity!
          activity.update_columns(workflow_roles: ::Academio::WorkflowRoles.sanitize(activity.hub, params[:roles]&.permit!.to_h),
                                  updated_at: Time.current)
          render json: payload(activity)
        end

        def deliver = run_gesture { |runner, run| runner.send_now!(run) && run.reload.done? }
        def skip = run_gesture { |runner, run| runner.skip!(run) }
        def restore = run_gesture { |runner, run| runner.restore!(run) }

        def shift
          days = params[:days].to_i
          return render_error("invalid_days", :unprocessable_content) if days.zero? || days.abs > 365

          run_gesture { |runner, run| runner.shift!(run, days) }
        end

        private

        def activity! = find_list!(params[:participant_list_id], academy_only: true).bucket

        def run_gesture
          activity = activity!
          run = activity.workflow_runs.find(params[:run_id])
          ok = yield(::Academio::WorkflowRunner.new(activity), run)
          return render_error("refused", :unprocessable_content, run: serialize_run(run.reload)) unless ok

          render json: { run: serialize_run(run.reload) }
        end

        def payload(activity)
          runs = activity.workflow_started_at ? ::Academio::WorkflowPlanner.sync!(activity).includes(:step, :action).chronological : []
          {
            started_at: activity.workflow_started_at, published_at: activity.workflow_published_at,
            checks: ::Academio::SessionWorkflow.checks(activity),
            roles: WorkflowAction::ROLES.index_with do |role|
              holder = ::Academio::WorkflowRoles.holder(activity, role)
              { user_id: holder&.id, name: holder&.full_name, chosen: ::Academio::WorkflowRoles.chosen_id(activity, role).present? }
            end,
            runs: runs.map { |run| serialize_run(run) }
          }
        end

        def serialize_run(run)
          {
            id: run.id, kind: run.kind, title: run.title, status: run.status, display_status: run.display_status, phase: run.phase,
            step_id: run.workflow_step_id, action_id: run.workflow_action_id, occurrence_key: run.occurrence_key,
            occurrence_on: run.occurrence_on, due_at: run.due_at, shift_days: run.shift_days,
            executed_at: run.executed_at, error: run.error, todo_recording_id: run.todo_recording_id,
            schedule_recording_id: run.schedule_recording_id, message_id: run.journal_message&.id
          }
        end
      end
    end
  end
end
