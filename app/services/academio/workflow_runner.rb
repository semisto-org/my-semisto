module Academio
  # 2026-10-28 — LE MOTEUR DU WORKFLOW d'une session : il fait, à l'heure dite,
  # ce que chaque échéance (`WorkflowRun`) annonce.
  #
  #   • une TÂCHE naît dans l'outil Tâches de la session, liste « Workflow »,
  #     assignée à qui tient le rôle, avec son échéance. Si la donnée qui la
  #     coche existe déjà (lieu, dates…), elle n'est pas créée : c'est fait.
  #     Une tâche ouverte se coche toute seule quand la donnée arrive.
  #   • un ÉVÉNEMENT se pose dans le calendrier du QG Academy dès qu'il a sa
  #     date (jamais dans la session : il y compterait comme une séance).
  #   • un EMAIL part de formations@, personnalisé, un par participant·e ; à
  #     l'équipe, un seul. En mode « relire », il attend « Envoyer » (et une
  #     tâche le rappelle) ; une variable sans valeur le retient (et une tâche
  #     dit quoi compléter). Une inscription tardive reçoit ce qu'elle a manqué
  #     quand l'email le prévoit.
  #
  # Leçon de #1077 : un email dont la date était déjà passée quand le workflow
  # a été lancé (ou l'étape ajoutée) ne part JAMAIS tout seul — un lancement
  # sur une session en cours n'envoie pas une salve de messages périmés.
  class WorkflowRunner
    LATE_GRACE = 1.hour

    def self.tick!(now: Time.current)
      Project.where(kind: "academy").where.not(workflow_started_at: nil).find_each do |project|
        new(project).run!(now: now)
      rescue StandardError => e
        Rails.error.report(e, handled: true, context: { project_id: project.id })
      end
    end

    attr_reader :project

    def initialize(project)
      @project = project
    end

    def planner = @planner ||= WorkflowPlanner.new(project)

    # Le moteur agit en SYSTÈME, comme le job qui le fait tourner (garde
    # ISC-1072, borne 1 : pas d'acteur, pas de politique d'acteur), même quand
    # un clic le déclenche (« Lancer », « Envoyer ») : le contrôleur a déjà
    # vérifié que la personne écrit dans la session, et ce que le moteur pose
    # ailleurs (l'événement au calendrier du QG) est décidé par le workflow.
    def self.as_system(&) = Current.set(user: nil, session: nil, writable_projects: nil, &)

    def run!(now: Time.current) = self.class.as_system { run_all(now) }

    def run_all(now)
      runs = WorkflowPlanner.sync!(project)
      @planner = nil
      return runs if project.academy_cancelled?

      runs.each do |run|
        next unless run.action

        case run.status
        when "planned" then execute(run, now) if due?(run, now)
        when "blocked" then try_email(run)
        when "done" then follow_up(run)
        end
      end
      runs
    end

    # ── Les gestes de l'écran ────────────────────────────────────────────────

    # « Envoyer » sur un email à relire (ou « Réessayer » après un échec).
    def send_now!(run)
      return false unless run.action&.email? && %w[review failed blocked planned].include?(run.status)

      self.class.as_system { deliver(run) }
    end

    def skip!(run)
      return false unless run.open?

      run.update!(status: "skipped", error: nil)
      self.class.as_system { close_todo(run) }
    end

    def restore!(run)
      return false unless run.skipped?

      run.update!(status: "planned")
      WorkflowPlanner.sync!(project)
    end

    def shift!(run, days)
      return false unless WorkflowPlanner::MOVABLE.include?(run.status) || run.review?

      run.update!(shift_days: run.shift_days + days.to_i, status: run.review? ? "planned" : run.status)
      WorkflowPlanner.sync!(project)
    end

    def satisfied?(check)
      case check
      when "trainers" then project.facilitator_ids.present?
      when "location" then project.training_location_id.present? || (planner.class_sessions.any? && planner.class_sessions.all? { |e| e.location.present? })
      when "dates" then planner.days.any?
      when "prices" then priced?
      when "website" then project.training_type&.website_url.present?
      when "expenses" then project.expenses_received?
      when "payments" then paid_up?
      else false
      end
    end

    private

    def due?(run, now)
      return false if run.due_at.nil?
      return true if run.kind == "event" # posé dès qu'il a sa date

      run.due_at <= now
    end

    def execute(run, now)
      case run.kind
      when "task" then create_task(run)
      when "event" then create_event(run)
      when "email"
        if run.due_at < [ project.workflow_started_at, run.action.created_at ].compact.max - LATE_GRACE
          run.update!(status: "missed", executed_at: now)
        else
          try_email(run)
        end
      end
    end

    # ── Tâches ───────────────────────────────────────────────────────────────

    def create_task(run)
      action = run.action
      if action.auto_check.present? && satisfied?(action.auto_check)
        return run.update!(status: "done", executed_at: Time.current, error: nil)
      end

      due_on = [ run.due_at.to_date + action.due_offset_days.to_i, Date.current ].max
      recording = add_todo(run.title, role: action.assignee_role, due_on: due_on)
      run.update!(status: "done", executed_at: Time.current, todo_recording: recording, error: nil)
    end

    def follow_up(run)
      action = run.action
      if run.kind == "task" && action.auto_check.present? && run.todo && !run.todo.completed? && satisfied?(action.auto_check)
        run.todo.complete!(by: WorkflowRoles.holder(project, action.assignee_role))
      elsif run.kind == "email" && action.catch_up && action.recipients.include?("participants")
        catch_up(run)
      end
    end

    def add_todo(title, role:, due_on:)
      holder = WorkflowRoles.holder(project, role)
      project.project_memberships.find_or_create_by!(user: holder)
      root = SessionTasks.todoset!(project, creator: holder)
      TodoComposer.add!(workflow_list(root, holder), creator: holder,
                        attrs: { title: title, due_on: due_on, assignee_ids: [ holder.id ] })
    end

    def workflow_list(root, creator)
      title = I18n.t("academio.workflow.run.todo_list")
      root.children.active.where(recordable_type: "Todolist").find_by(title: title) ||
        Recording.compose!(bucket: root.bucket, creator: creator, parent: root, recordable: Todolist.new, title: title,
                           position: (root.children.where(recordable_type: "Todolist").maximum(:position) || -1) + 1)
    end

    def close_todo(run)
      todo = run.todo
      todo.complete!(by: WorkflowRoles.holder(project, "coordination")) if todo && !todo.completed?
      true
    end

    def priced?
      list = project.tools.find_by(kind: "participant_list")&.root_recording or return false
      Recording.active.where(parent_id: list.id, recordable_type: "ParticipantCategory")
               .joins("JOIN participant_categories pc ON pc.id = recordings.recordable_id")
               .where("pc.price_cents > 0").exists?
    end

    def paid_up?
      enrolled = TrainingMessages.recipients_for(project).map(&:participant)
      enrolled.any? && enrolled.all? { |pa| pa.paid_cents >= pa.expected_cents }
    end

    # ── Événements ───────────────────────────────────────────────────────────

    def create_event(run)
      hq = project.hub.poles.find_by(canonical_key: "academy")&.home_project
      return run.update!(status: "blocked", error: I18n.t("academio.workflow.run.no_hq")) unless hq

      holder = WorkflowRoles.holder(project, "coordination")
      length = (run.action.duration_minutes.presence || 60).minutes
      recording = Recording.compose!(
        bucket: hq, creator: holder, parent: hq.schedule_root!(creator: holder),
        recordable: ScheduleEntry.new(starts_at: run.due_at, ends_at: run.due_at + length, all_day: false,
                                      meeting_mode: false),
        title: "#{run.title} · #{project.name}".truncate(200)
      )
      run.update!(status: "done", executed_at: Time.current, schedule_recording: recording, error: nil)
    end

    # ── Emails ───────────────────────────────────────────────────────────────

    def try_email(run)
      action = run.action
      missing = WorkflowVariables.new(run, planner: planner).missing(action)
      if missing.any?
        labels = missing.map { |name| I18n.t("academio.workflow.run.variables.#{name}", default: name) }
        run.update!(status: "blocked", error: labels.join(", "))
        unless run.todo_recording_id
          rec = add_todo(I18n.t("academio.workflow.run.complete_todo", title: run.title, missing: labels.join(", ")),
                         role: "coordination", due_on: Date.current)
          run.update!(todo_recording: rec)
        end
        return false
      end

      if action.send_mode == "review" && !run.review?
        rec = add_todo(I18n.t("academio.workflow.run.review_todo", title: run.title), role: "coordination", due_on: Date.current)
        close_todo(run)
        return run.update!(status: "review", error: nil, todo_recording: rec)
      end

      deliver(run)
    end

    def deliver(run)
      action = run.action
      vars = WorkflowVariables.new(run, planner: planner)
      author = WorkflowRoles.holder(project, "coordination")
      journal = run.journal_message ||
                project.training_messages.create!(hub: project.hub, author: author, workflow_run: run,
                                                  subject: vars.subject(action).truncate(200), body: vars.body(action),
                                                  recipients_mode: "bcc", status: "sending")
      channel = nil
      if action.recipients.include?("participants")
        done = journal.recipients.pluck(:participant_id).to_set
        TrainingMessages.recipients_for(project).select(&:emailable?).each do |c|
          next if done.include?(c.participant.id)

          channel = send_to_participant(run, journal, c, vars)
        end
      end
      team = team_addresses(action)
      if team.any? && journal.sent_at.nil?
        message = transient(journal, vars.subject(action), vars.body(action))
        TrainingMessages.send_one!(message, to: team, cc: [], bcc: []) { |ch, _id, _note| channel = ch }
        journal.update!(cc_addresses: team)
      end
      journal.update!(status: "sent", sent_at: journal.sent_at || Time.current, channel: channel || journal.channel || "mailer")
      run.update!(status: "done", executed_at: Time.current, error: nil)
      close_todo(run)
    rescue StandardError => e
      Rails.error.report(e, handled: true, context: { workflow_run_id: run.id })
      run.update_columns(status: "failed", error: e.message.truncate(500), updated_at: Time.current)
      false
    end

    # Les inscriptions arrivées après l'envoi reçoivent l'email, tant que la
    # session n'est pas finie.
    def catch_up(run)
      journal = run.journal_message or return
      return unless journal.sent?
      return if planner.days.last && Date.current > planner.days.last

      vars = WorkflowVariables.new(run, planner: planner)
      done = journal.recipients.pluck(:participant_id).to_set
      TrainingMessages.recipients_for(project).select(&:emailable?).each do |c|
        send_to_participant(run, journal, c, vars, catch_up: true) unless done.include?(c.participant.id)
      end
    rescue StandardError => e
      Rails.error.report(e, handled: true, context: { workflow_run_id: run.id })
    end

    def send_to_participant(run, journal, candidate, vars, catch_up: false)
      first_name = candidate.participant.contact&.first_name.presence || candidate.name.to_s.split.first
      message = transient(journal, vars.subject(run.action, first_name: first_name), vars.body(run.action, first_name: first_name))
      channel = nil
      TrainingMessages.send_one!(message, to: [ candidate.email ], cc: [], bcc: [], login_email: candidate.email) do |ch, _id, _note|
        channel = ch
        journal.recipients.create!(participant: candidate.participant, email: candidate.email, catch_up: catch_up, sent_at: Time.current)
      end
      channel
    end

    def transient(journal, subject, body)
      TrainingMessage.new(hub: project.hub, project: project, author: journal.author,
                          subject: subject.truncate(200), body: body, recipients_mode: "visible")
    end

    def team_addresses(action)
      addresses = []
      addresses += TrainingMessages.facilitator_addresses(project) if action.recipients.include?("trainers")
      addresses << TrainingMessageMailer::ACADEMY_INBOX if action.recipients.include?("coordination")
      addresses.compact.uniq
    end
  end
end
