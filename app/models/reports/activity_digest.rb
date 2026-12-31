module Reports
  # 2026-10-28 (Michael) — L'ESSENTIEL D'UNE PÉRIODE, la lecture par défaut de
  # « Activité » (page du hub et onglet de chaque projet).
  #
  # « Imaginons quelqu'un qui revient de vacances après 2 semaines » : le fil
  # lui rendait chaque tâche créée, chaque événement déplacé de projet, et ce
  # qui comptait s'y noyait. Ce qui l'intéresse tient en quatre questions :
  # qu'a-t-on publié (tableau de messages), qu'est-ce qui a eu lieu (et avec
  # qui), qu'a-t-on terminé, combien d'heures a-t-on prestées. Chacune est lue
  # ICI, directement dans ses tables, plutôt que reconstituée depuis les
  # `Event` : un événement qui a eu lieu n'a pas d'`Event` le jour où il se
  # tient, et des heures pointées pour hier ne sont pas « d'hier » dans le fil.
  #
  # Le fil complet ne disparaît pas — il reste derrière « Voir tout le fil ».
  #
  # LA VISIBILITÉ est celle du reste de l'app : `Recording.visible_to` borne au
  # hub et à l'accès projet, en SQL. Rien ici ne l'élargit.
  class ActivityDigest
    PERIODS = [ 7, 14, 30 ].freeze
    DEFAULT_PERIOD = 7

    # Au-delà, une section se replie derrière « Voir les N autres » : un
    # retour de trois semaines ne doit pas rendre une page de trois mètres.
    TODOS_PER_PROJECT = 6

    Held = Struct.new(:recording, :entry, :people, :attended, keyword_init: true)
    Hours = Struct.new(:user, :hours, :projects, keyword_init: true)

    attr_reader :period, :from, :to

    def initialize(user:, hub:, period: nil, project: nil, person: nil, now: Time.current)
      @user = user
      @hub = hub
      @period = PERIODS.include?(period.to_i) ? period.to_i : DEFAULT_PERIOD
      @project = project
      @person = person
      @to = now
      @from = (now.to_date - (@period - 1)).beginning_of_day
    end

    def empty?
      messages.empty? && events.empty? && completed_todos.empty? && hours.empty?
    end

    # ── Messages publiés (outil « Tableau de messages ») ──────────────────────
    def messages
      @messages ||= begin
        scope = spine.where(recordable_type: "Message", created_at: @from..@to)
        scope = scope.where(creator_id: @person) if @person
        scope.includes(:creator, bucket: :pole, recordable: :rich_text_body)
             .order(created_at: :desc, id: :desc).to_a
      end
    end

    def comment_counts
      @comment_counts ||= Recording.active.where(recordable_type: "Comment", parent_id: messages.map(&:id))
                                   .group(:parent_id).count
    end

    # ── Événements qui ont eu lieu ────────────────────────────────────────────
    # Commencés dans la période ET avant maintenant ; ni annulés, ni parents de
    # série (le parent ne porte que la règle, ses occurrences sont les vraies
    # dates — même règle que le calendrier, #1673).
    #
    # QUI Y ÉTAIT : les présents réels quand on les connaît (réunion lancée dans
    # l'app, ou heures pointées sur l'événement, #1140) ; à défaut, les
    # personnes invitées — et la vue le dit, pour ne pas faire passer une
    # invitation pour une présence.
    def events
      @events ||= begin
        scope = spine.where(recordable_type: "ScheduleEntry")
                     .joins("INNER JOIN schedule_entries ON schedule_entries.id = recordings.recordable_id")
                     .where(schedule_entries: { cancelled_at: nil, starts_at: @from..@to })
                     .where.not(schedule_entries: { recurrence_role: "series" })
        if @person
          scope = scope.where(<<~SQL.squish, p: @person)
            EXISTS (SELECT 1 FROM schedule_entry_participants sp WHERE sp.schedule_entry_id = schedule_entries.id AND sp.user_id = :p)
            OR EXISTS (SELECT 1 FROM schedule_entry_organizers so WHERE so.schedule_entry_id = schedule_entries.id AND so.user_id = :p)
            OR EXISTS (SELECT 1 FROM meeting_presences mp WHERE mp.schedule_entry_id = schedule_entries.id AND mp.user_id = :p AND mp.attended_at IS NOT NULL)
          SQL
        end
        recordings = scope.includes(bucket: :pole, recordable: [ :participants, :organizers ])
                          .order("schedule_entries.starts_at DESC").to_a
        held_from(recordings)
      end
    end

    # ── Tâches terminées ──────────────────────────────────────────────────────
    def completed_todos
      @completed_todos ||= begin
        scope = spine.where(recordable_type: "Todo")
                     .joins("INNER JOIN todos ON todos.id = recordings.recordable_id")
                     .where(todos: { completed: true, completed_at: @from..@to })
        scope = scope.where(todos: { completer_id: @person }) if @person
        scope.includes(bucket: :pole, recordable: :completer)
             .order("todos.completed_at DESC").to_a
      end
    end

    # [[projet, [tâches…]], …] — les projets qui ont le plus terminé d'abord.
    def completed_todos_by_project
      completed_todos.group_by(&:bucket).sort_by { |project, todos| [ -todos.size, project.name.to_s.downcase ] }
    end

    # ── Heures prestées ───────────────────────────────────────────────────────
    # Par la DATE DE TRAVAIL (`worked_on`), pas par la date de saisie : des
    # heures pointées lundi pour vendredi appartiennent à vendredi.
    def hours
      @hours ||= begin
        scope = spine.where(recordable_type: "Timesheet")
                     .joins("INNER JOIN timesheets ON timesheets.id = recordings.recordable_id")
                     .where("timesheets.worked_on BETWEEN ? AND ?", @from.to_date, @to.to_date)
        scope = scope.where(timesheets: { user_id: @person }) if @person
        rows = scope.group("timesheets.user_id", "recordings.bucket_id")
                    .pluck(Arel.sql("timesheets.user_id"), Arel.sql("recordings.bucket_id"), Arel.sql("SUM(timesheets.hours)"))
        people = User.where(id: rows.map(&:first).uniq).index_by(&:id)
        projects = Project.where(id: rows.map(&:second).uniq).includes(:pole).index_by(&:id)

        rows.group_by(&:first).filter_map do |user_id, rows_list|
          next unless people[user_id]

          by_project = rows_list.map { |(_u, p, h)| [ projects[p], h.to_f ] }.select(&:first).sort_by { |(_p, h)| -h }
          Hours.new(user: people[user_id], hours: by_project.sum(&:last), projects: by_project)
        end.sort_by { |row| [ -row.hours, row.user.display_name.to_s.downcase ] }
      end
    end

    def total_hours = hours.sum(&:hours)

    private

    def spine
      scope = Recording.visible_to(@user, @hub).active.outside_demo
      @project ? scope.where(bucket_id: @project) : scope
    end

    def held_from(recordings)
      ids = recordings.map(&:recordable_id)
      present = MeetingPresence.attended.where(schedule_entry_id: ids).pluck(:schedule_entry_id, :user_id)
      tips = Timesheet.where(schedule_entry_id: ids).distinct.pluck(:schedule_entry_id, :user_id)
      actual = (present + tips).group_by(&:first).transform_values { |pairs| pairs.map(&:last).uniq }
      people_list = User.where(id: actual.values.flatten.uniq).index_by(&:id)

      recordings.map do |recording|
        entry = recording.recordable
        attended = Array(actual[entry.id]).filter_map { |id| people_list[id] }
        people = attended.presence || (entry.organizers.to_a | entry.participants.to_a)
        Held.new(recording: recording, entry: entry, people: people.sort_by { |u| u.display_name.to_s.downcase },
                 attended: attended.any?)
      end
    end
  end
end
