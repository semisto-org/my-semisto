module Academio
  # 2026-10-28 — les deux gestes de la session sur son workflow, partagés par
  # l'onglet « Workflow » et l'API : LANCER (rien ne part avant) et PUBLIER
  # (seulement quand animateur·rices, lieux, dates et prix sont là — critique
  # UX : des prérequis intégrés plutôt qu'une « porte » à configurer).
  module SessionWorkflow
    PUBLISH_CHECKS = %w[trainers location dates prices].freeze

    module_function

    # :started, :already_started ou :no_steps.
    def start!(project)
      return :already_started if project.workflow_started_at
      return :no_steps if project.training_type.nil? || project.training_type.workflow_steps.none?

      project.update_columns(workflow_started_at: Time.current, updated_at: Time.current)
      WorkflowRunner.new(project).run!
      :started
    end

    def checks(project)
      runner = WorkflowRunner.new(project)
      PUBLISH_CHECKS.index_with { |check| runner.satisfied?(check) }
    end

    # Rend les prérequis manquants ; vide = publiée.
    def publish!(project)
      missing = checks(project).reject { |_check, ok| ok }.keys
      return missing if missing.any?

      project.update!(workflow_published_at: project.workflow_published_at || Time.current, registration_mode: "open")
      WorkflowRunner.new(project).run! if project.workflow_started_at
      []
    end
  end
end
