module Academio
  # 2026-10-28 (Michael) — OÙ EN EST LE WORKFLOW, d'un coup d'œil, sur la page
  # Activités : une ligne par carte de session, et « Cette semaine » au-dessus
  # des cartes.
  #
  # Lecture seule, en deux requêtes pour toute la page : les échéances
  # (`WorkflowRun`) telles que le moteur les a posées à son dernier passage
  # (toutes les 15 min). Rien n'est recalculé ici — un GET n'écrit pas.
  class WorkflowGlance
    # state : :to_start (le type a un workflow, la session ne l'a pas lancé),
    #         :running, :finished (plus rien d'ouvert).
    # phase : la phase de la prochaine échéance ouverte.
    # attention : échéances qui attendent quelqu'un (en retard, à relire,
    #             retenues, en échec).
    Line = Data.define(:state, :phase, :next_run, :attention)

    WEEK = 7.days

    def self.lines(projects, now: Time.current)
      projects = projects.reject(&:academy_cancelled?)
      runs = WorkflowRun.open.where(project_id: projects.map(&:id)).includes(:step).chronological.group_by(&:project_id)
      typed = typed_with_steps(projects)

      projects.each_with_object({}) do |project, out|
        if project.workflow_started_at.nil?
          out[project.id] = Line.new(:to_start, nil, nil, 0) if typed.include?(project.training_type_id)
          next
        end

        open = runs.fetch(project.id, [])
        next out[project.id] = Line.new(:finished, nil, nil, 0) if open.empty?

        upcoming = open.find(&:planned?) || open.first
        out[project.id] = Line.new(:running, upcoming.phase, upcoming, open.count { |r| attention?(r, now) })
      end
    end

    # Ce qui demande quelqu'un d'ici sept jours, en retard ou en attente
    # compris, toutes sessions confondues.
    def self.this_week(projects, now: Time.current)
      started = projects.reject(&:academy_cancelled?).select(&:workflow_started_at)
      return [] if started.empty?

      WorkflowRun.open.where(project_id: started.map(&:id))
                 .where("workflow_runs.status <> 'planned' OR workflow_runs.due_at <= ?", now + WEEK)
                 .where.not(due_at: nil)
                 .includes(:step, :action, project: { tools: :root_recording })
                 .chronological.to_a
    end

    def self.attention?(run, now) = !run.planned? || run.overdue?(now)

    def self.typed_with_steps(projects)
      ids = projects.map(&:training_type_id).compact.uniq
      return Set.new if ids.empty?

      WorkflowStep.where(training_type_id: ids).distinct.pluck(:training_type_id).to_set
    end
  end
end
