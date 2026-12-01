module Academio
  # 2026-10-28 — LA TOILE DU WORKFLOW d'un type (design de la maquette, demande
  # de Michael) : la frise des phases au centre, l'étape choisie dans un
  # panneau à droite. La page et le formulaire d'une étape rendent le même
  # écran : on règle une étape sans quitter son workflow.
  module WorkflowCanvas
    extend ActiveSupport::Concern

    private

    # `selected` : l'étape ouverte dans le panneau (neuve ou existante), nil
    # pour la première du workflow.
    def load_canvas(selected: nil)
      @steps = @type.workflow_steps.includes(actions: :rich_text_body).to_a
      @steps_by_phase = @steps.group_by(&:phase)
      @copy_sources = current_hub.training_types.where.not(id: @type.id)
                                 .where(id: WorkflowStep.select(:training_type_id)).order(:name)
      @people = current_hub.users.where(kind: "human").par_nom.to_a
      @selected = selected || @steps.first
      @replaces_reminder = LifecycleEmails.type_replaces_reminder?(@type)
    end
  end
end
