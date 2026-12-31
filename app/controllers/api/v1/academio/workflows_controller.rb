module Api
  module V1
    module Academio
      # 2026-10-28 — le WORKFLOW d'un type d'activité, jumeau de
      # `::Academio::WorkflowsController` et `::Academio::WorkflowStepsController`.
      # Même garde (grant `academio`), mêmes champs, même modèle de remplissage
      # (`WorkflowTemplate`). Une étape porte ses actions (`actions`) : on les
      # écrit avec l'étape, comme le formulaire (`id` pour garder une action,
      # `_destroy: true` pour la retirer).
      class WorkflowsController < BaseController
        before_action :set_type

        # Le message d'un email garde ses fichiers joints (l'éditeur de l'écran) :
        # gardés, neufs (envoi direct) ou retirés, comme un message de projet.
        rescue_from ApiDirectUpload::Refused do |e|
          render_error(e.code, :unprocessable_content, field: "body")
        end

        def show
          render json: { workflow: serialize_workflow }
        end

        def seed
          WorkflowTemplate.apply_default!(@type)
          render json: { workflow: serialize_workflow }
        end

        def copy
          source = Current.hub.training_types.find(params[:from])
          WorkflowTemplate.copy!(from: source, to: @type)
          render json: { workflow: serialize_workflow }
        end

        def create_step
          step = @type.workflow_steps.new(step_params)
          after = nil
          if params[:insert_after_id].present?
            # Le « + » entre deux étapes (v1 `place_new_step`) : l'étape d'avant doit
            # être de CE type (donc de ce hub) ; sinon 422, jamais une fuite.
            after = @type.workflow_steps.find_by(id: params[:insert_after_id])
            return render_error("invalid_insert_after", :unprocessable_content, field: "insert_after_id") unless after
          end
          WorkflowStep.transaction do
            place_new_step(step, after)
            step.save!
          end
          render json: { step: serialize_step(step) }, status: :created
        end

        def update_step
          step = find_step
          step.update!(step_params(step))
          render json: { step: serialize_step(step.reload) }
        end

        def destroy_step
          find_step.destroy!
          head :no_content
        end

        # Monter ou descendre d'un cran dans sa phase, comme le panneau v1
        # (`WorkflowStepsController#move`). En bout de phase, rien ne bouge.
        def move_step
          direction = params[:direction].to_s
          return render_error("invalid_direction", :unprocessable_content) unless %w[up down].include?(direction)

          step = find_step
          siblings = @type.workflow_steps.where(phase: step.phase).order(:position, :id).to_a
          index = siblings.index(step)
          target = direction == "up" ? index - 1 : index + 1
          if target.between?(0, siblings.size - 1)
            siblings[index], siblings[target] = siblings[target], siblings[index]
            WorkflowStep.transaction do
              siblings.each_with_index { |s, i| s.update_column(:position, i) unless s.position == i }
            end
          end
          render json: { workflow: serialize_workflow }
        end

        # Qui tient chaque rôle par défaut dans les sessions de ce type
        # (`WorkflowsController#roles`) : { role => user_id }, nettoyé par
        # `WorkflowRoles.sanitize` (rôles connus, membres du hub). Un rôle absent
        # ou vide revient à la règle par défaut.
        def roles
          raw = params[:roles].respond_to?(:permit) ? params[:roles].permit(*WorkflowAction::ROLES).to_h : {}
          @type.update!(workflow_roles: ::Academio::WorkflowRoles.sanitize(Current.hub, raw))
          render json: { roles: @type.workflow_roles }
        end

        private

        # La neuve se glisse juste après `after` si elle est dans la même phase ;
        # sinon, en fin de phase. Les positions de la phase sont renumérotées.
        def place_new_step(step, after)
          siblings = @type.workflow_steps.where(phase: step.phase).order(:position, :id).to_a
          index = after && siblings.include?(after) ? siblings.index(after) + 1 : siblings.size
          siblings.insert(index, step)
          siblings.each_with_index do |s, i|
            s.persisted? ? (s.update_column(:position, i) unless s.position == i) : s.position = i
          end
        end

        def set_type = @type = Current.hub.training_types.find(params[:type_id])
        def find_step = @type.workflow_steps.find(params[:id])

        def step_params(step = nil)
          params.permit(:title, :phase, :anchor, :offset_days, :at_time,
                        actions: [ :id, :_destroy, :kind, :position, :title, :assignee_role, :due_offset_days,
                                   :auto_check, :subject, :body, :send_mode, :catch_up, :duration_minutes, { recipients: [] } ])
                .tap { |p| p[:actions_attributes] = p.delete(:actions) if p.key?(:actions) }
                .tap { |p| p[:actions_attributes] = normalized_actions(p[:actions_attributes]).map { |a| body_with_attachments(a, step) } if p.key?(:actions_attributes) }
        end

        # Les actions arrivent en tableau ou en forme indexée ({ "0" => {...} }) :
        # on les ramène toujours à un tableau pour que la garde des pièces
        # s'applique aux deux formes.
        def normalized_actions(raw)
          list = raw.respond_to?(:values) ? raw.values : Array(raw)
          list.select { |a| a.respond_to?(:key?) }
        end

        # Le message d'une action : ses pièces gardées (celles de CETTE action),
        # neuves ou retirées.
        def body_with_attachments(action, step)
          kept = step && action[:id].present? ? step.actions.find_by(id: action[:id]) : nil
          require_readable_body!("body_not_editable", "body", action.key?(:body), kept&.body) if kept
          return action unless action[:body].present?

          action[:body] = RichBodyWithAttachments.resolve(action[:body].to_s, user: Current.user, hub: Current.hub,
                                                        existing: RichBodyWithAttachments.sgids_of(kept&.body))
          action
        end

        def serialize_workflow
          { type_id: @type.id, type_name: @type.name,
            steps: @type.workflow_steps.includes(actions: :rich_text_body).map { |s| serialize_step(s) } }
        end

        def serialize_step(step)
          {
            id: step.id, phase: step.phase, position: step.position, title: step.title,
            anchor: step.anchor, offset_days: step.offset_days, at_time: step.at_time,
            moment: step.moment_sentence,
            actions: step.actions.map do |a|
              { id: a.id, kind: a.kind, position: a.position, title: a.title,
                assignee_role: a.assignee_role, due_offset_days: a.due_offset_days, auto_check: a.auto_check,
                recipients: a.recipients, subject: a.subject, body: RichHtml.sanitized_html(a.body), send_mode: a.send_mode,
                catch_up: a.catch_up, duration_minutes: a.duration_minutes, unknown_variables: a.unknown_variables }
            end
          }
        end
      end
    end
  end
end
