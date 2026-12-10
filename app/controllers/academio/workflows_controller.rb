module Academio
  # 2026-10-28 (Michael) — le WORKFLOW d'un type d'activité : la liste de ses
  # étapes, rangées dans les six phases. On le remplit avec le workflow conseillé
  # ou en copiant celui d'une autre activité ; chaque étape se règle ensuite par
  # formulaire (WorkflowStepsController). Grant academio, hub-scopé (ISC-204).
  class WorkflowsController < InterfaceController
    include Academio::WorkflowCanvas
    self.interface_key = "academio"

    before_action :set_type

    # `?step=` ouvre une étape dans le panneau ; `?new=<phase>` (et `after=`,
    # `add=`) y ouvre une étape neuve, posée après une autre si on l'a dit.
    def show
      # Le workflow est en React (`/app/academy/types/:id/workflow`) : l'éditeur y ouvre ses formulaires
      # à sa place. Le type est celui du hub courant (`set_type`) : un autre hub reste un 404.
      return if redirige_vers_react(id: @type.id)

      load_canvas(selected: selected_step)
    end

    # Qui tient chaque rôle, par défaut, dans les sessions de ce type (chaque
    # session peut le changer dans son onglet « Workflow »).
    def roles
      # Durcissement : les quatre rôles connus, nommément (plus de `permit!`) ;
      # un `roles` qui n'est pas un formulaire ne vaut rien plutôt qu'une erreur.
      roles = params[:roles]
      roles = roles.respond_to?(:permit) ? roles.permit(*WorkflowAction::ROLES).to_h : {}
      @type.update!(workflow_roles: WorkflowRoles.sanitize(current_hub, roles))
      redirect_to academio_type_workflow_path(@type), notice: t("academio.workflow.flash.roles_saved")
    end

    # « Déjà en place » : allumer ou éteindre un email automatique du type
    # depuis sa carte sur la toile (le même réglage que le formulaire du type).
    def lifecycle
      kind = params[:kind].to_s
      return head :unprocessable_entity unless TrainingType::EMAIL_KINDS.include?(kind)

      @type.update!(email_settings: { kind => params[:enabled] })
      redirect_to academio_type_workflow_path(@type, step: params[:step].presence),
                  notice: t("academio.workflow.built_in.flash.#{@type.email_enabled?(kind) ? 'on' : 'off'}",
                            name: t("training.emails.kinds.#{kind}"))
    end

    def seed
      WorkflowTemplate.apply_default!(@type)
      redirect_to academio_type_workflow_path(@type), notice: t("academio.workflow.flash.seeded")
    end

    def copy
      source = current_hub.training_types.find(params[:from])
      WorkflowTemplate.copy!(from: source, to: @type)
      redirect_to academio_type_workflow_path(@type), notice: t("academio.workflow.flash.copied", name: source.name)
    end

    private

    def selected_step
      if WorkflowStep::PHASES.include?(params[:new])
        step = @type.workflow_steps.new(phase: params[:new], anchor: WorkflowStep::PHASE_ANCHORS[params[:new]])
        step.insert_after_id = params[:after].presence
        step.actions.build(kind: WorkflowAction::KINDS.include?(params[:add]) ? params[:add] : "task")
        step
      elsif params[:step].present?
        @type.workflow_steps.find_by(id: params[:step])
      end
    end

    def set_type
      @type = current_hub.training_types.find(params[:type_id])
    end
  end
end
