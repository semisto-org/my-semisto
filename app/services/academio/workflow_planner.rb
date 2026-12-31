module Academio
  # 2026-10-28 — LE CALENDRIER DU WORKFLOW d'une session : à partir des étapes
  # du type et des séances de la session, l'échéance de chaque action
  # (`WorkflowRun`), datée.
  #
  # Rejouable à volonté (le job le rejoue à chaque passage, l'écran à chaque
  # geste) : il crée ce qui manque, recale ce qui n'a pas encore eu lieu, retire
  # ce qui n'existe plus dans le type et n'a jamais eu lieu. Ce qui a eu lieu
  # n'est jamais touché.
  class WorkflowPlanner
    # Les échéances qu'il recalcule. Une échéance passée à la main (`skipped`)
    # garde sa décision ; une faite, son histoire.
    MOVABLE = %w[planned suspended blocked].freeze

    Occurrence = Data.define(:key, :on)

    def self.sync!(project) = new(project).sync!

    attr_reader :project

    def initialize(project)
      @project = project
    end

    def started? = project.workflow_started_at.present?

    def steps
      @steps ||= project.training_type ? project.training_type.workflow_steps.includes(:actions).to_a : []
    end

    # Les jours de formation de la session, dans l'ordre : chaque jour couvert
    # par une séance vivante (une séance de deux jours en compte deux).
    def days
      @days ||= class_sessions.flat_map do |entry|
        first = entry.starts_at.in_time_zone.to_date
        last = (entry.ends_at || entry.starts_at).in_time_zone.to_date
        last = first if last < first
        (first..last).to_a
      end.uniq.sort
    end

    # Les modules : suites de journées consécutives. Rend leur premier jour.
    def blocks
      @blocks ||= days.slice_when { |a, b| b != a + 1 }.map(&:first)
    end

    def occurrences(anchor)
      case anchor
      when "created" then [ Occurrence.new("created", project.workflow_started_at&.to_date) ]
      when "published" then [ Occurrence.new("published", project.workflow_published_at&.to_date) ]
      when "first_day" then [ Occurrence.new("first_day", days.first) ]
      when "last_day" then [ Occurrence.new("last_day", days.last) ]
      when "each_day" then indexed("each_day", days)
      when "each_block" then indexed("each_block", blocks)
      else []
      end
    end

    # Le moment d'une échéance. Une étape « à la création » ou « à la
    # publication » sans décalage part tout de suite ; les autres, à l'heure de
    # l'étape.
    def due_at(step, occurrence, shift_days = 0)
      return nil if occurrence.on.nil?

      if %w[created published].include?(step.anchor) && step.offset_days.to_i.zero? && shift_days.to_i.zero?
        return step.anchor == "created" ? project.workflow_started_at : project.workflow_published_at
      end

      date = occurrence.on + step.offset_days.to_i + shift_days.to_i
      hours, minutes = step.at_time.to_s.split(":").map(&:to_i)
      Time.zone.local(date.year, date.month, date.day, hours, minutes)
    end

    # Les séances vivantes de la session (annulées exclues, #1161).
    def class_sessions
      @class_sessions ||= Recording.active.without_cancelled_events
               .where(recordable_type: "ScheduleEntry", bucket_id: project.id)
               .joins("JOIN schedule_entries se ON se.id = recordings.recordable_id")
               .where("se.starts_at IS NOT NULL")
               .order(Arel.sql("se.starts_at ASC"))
               .preload(:recordable).map(&:recordable)
    end

    def sync!
      return [] unless started?

      cancelled = project.academy_cancelled?
      existing = project.workflow_runs.to_a.index_by { |run| [ run.workflow_action_id, run.occurrence_key ] }
      kept = Set.new

      WorkflowRun.transaction do
        steps.each do |step|
          step.actions.each do |action|
            occurrences(step.anchor).each do |occ|
              run = existing[[ action.id, occ.key ]] ||
                    project.workflow_runs.new(step: step, action: action, occurrence_key: occ.key, kind: action.kind)
              kept << run.id if run.persisted?
              refresh(run, step, action, occ, cancelled)
            end
          end
        end
        # Ce que le type ne porte plus (étape ou action retirée, module en moins)
        # et qui n'a jamais eu lieu s'en va ; le reste demeure, au passé.
        existing.each_value do |run|
          next if kept.include?(run.id)
          next unless MOVABLE.include?(run.status)

          run.destroy!
        end
      end
      project.workflow_runs.reload
    end

    private

    # « each_block-0 » même sans date : la ligne existe tout de suite (« en
    # attente des dates ») et prendra sa date quand les séances arriveront.
    def indexed(prefix, dates)
      return [ Occurrence.new("#{prefix}-0", nil) ] if dates.empty?

      dates.each_with_index.map { |date, i| Occurrence.new("#{prefix}-#{i}", date) }
    end

    def refresh(run, step, action, occ, cancelled)
      return move_event(run, step, occ) if run.done? && run.kind == "event"
      return unless run.new_record? || MOVABLE.include?(run.status)

      run.assign_attributes(title: action.title, kind: action.kind, step: step, occurrence_on: occ.on,
                            due_at: due_at(step, occ, run.shift_days))
      if cancelled
        run.status = "suspended"
      elsif run.suspended?
        run.status = "planned"
      end
      run.save! if run.new_record? || run.changed?
    end

    # Un événement déjà posé au calendrier suit sa séance quand elle bouge.
    def move_event(run, step, occ)
      due = due_at(step, occ, run.shift_days)
      return if due.nil? || due == run.due_at

      entry = run.schedule_recording&.recordable
      if entry.is_a?(ScheduleEntry)
        length = entry.ends_at && entry.starts_at ? entry.ends_at - entry.starts_at : 1.hour
        entry.update!(starts_at: due, ends_at: due + length)
      end
      run.update!(due_at: due, occurrence_on: occ.on)
    end
  end
end
