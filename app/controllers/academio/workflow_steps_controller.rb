module Academio
  # 2026-10-28 — une étape du workflow d'un type : son nom, sa phase, son moment
  # et ce qu'elle crée (tâches, emails, événements), dans un seul formulaire.
  # « + Tâche / + Email / + Événement » rechargent le formulaire avec une action
  # vide de plus (`add=`), sans JavaScript ni perte de saisie.
  class WorkflowStepsController < InterfaceController
    include Academio::WorkflowCanvas
    self.interface_key = "academio"

    before_action :set_type
    before_action :set_step, only: %i[edit update destroy move]

    # L'étape s'ouvre dans le panneau de la toile : ces deux adresses y mènent.
    def new
      phase = WorkflowStep::PHASES.include?(params[:phase]) ? params[:phase] : "before"
      redirect_to academio_type_workflow_path(@type, new: phase, after: params[:after].presence, add: params[:add].presence)
    end

    def edit
      redirect_to academio_type_workflow_path(@type, step: @step.id)
    end

    def create
      @step = @type.workflow_steps.new(step_params)
      return render_canvas if adding_action?

      saved = WorkflowStep.transaction do
        place_new_step
        @step.save
      end
      return render_canvas unless saved

      redirect_to academio_type_workflow_path(@type, step: @step.id), notice: t("academio.workflow.flash.created")
    end

    def update
      @step.assign_attributes(step_params)
      return render_canvas if adding_action?
      return render_canvas unless @step.save

      redirect_to academio_type_workflow_path(@type, step: @step.id), notice: t("academio.workflow.flash.updated")
    end

    def destroy
      @step.destroy!
      redirect_to academio_type_workflow_path(@type), notice: t("academio.workflow.flash.deleted")
    end

    # Monter ou descendre d'un cran dans sa phase — au clavier comme à la souris,
    # sans glisser-déposer.
    def move
      siblings = @type.workflow_steps.where(phase: @step.phase).order(:position, :id).to_a
      index = siblings.index(@step)
      target = params[:direction] == "up" ? index - 1 : index + 1
      if target.between?(0, siblings.size - 1)
        siblings[index], siblings[target] = siblings[target], siblings[index]
        WorkflowStep.transaction do
          siblings.each_with_index { |s, i| s.update_column(:position, i) unless s.position == i }
        end
      end
      redirect_to academio_type_workflow_path(@type, step: @step.id)
    end

    private

    def set_type
      @type = current_hub.training_types.find(params[:type_id])
    end

    def set_step
      @step = @type.workflow_steps.find(params[:id])
    end

    def adding_action? = WorkflowAction::KINDS.include?(params[:add])

    # La toile, avec l'étape telle que saisie dans le panneau (une action vide
    # de plus pour « + Tâche / + Email / + Événement », ou ses erreurs).
    def render_canvas
      @step.actions.build(kind: params[:add]) if adding_action?
      load_canvas(selected: @step)
      render "academio/workflows/show", status: :unprocessable_entity
    end

    # « + » entre deux étapes : la neuve se glisse juste après la précédente ;
    # sinon, en fin de phase.
    def place_new_step
      siblings = @type.workflow_steps.where(phase: @step.phase).order(:position, :id).to_a
      after = siblings.find { |s| s.id == @step.insert_after_id.to_i }
      index = after ? siblings.index(after) + 1 : siblings.size
      siblings.insert(index, @step)
      siblings.each_with_index do |s, i|
        s.persisted? ? (s.update_column(:position, i) unless s.position == i) : s.position = i
      end
    end

    def step_params
      params.require(:workflow_step).permit(
        :title, :phase, :anchor, :offset_amount, :offset_direction, :at_time, :insert_after_id,
        actions_attributes: [ :id, :_destroy, :kind, :position, :title, :assignee_role, :due_offset_days,
                              :auto_check, :subject, :body, :send_mode, :catch_up, :duration_minutes, { recipients: [] } ]
      )
    end
  end
end
