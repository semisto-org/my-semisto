module Reports
  # ISC-39 (art. 1161 #1 et §10.3) — le **Lineup** : ce qui est en jeu à travers
  # les projets sur les semaines passées et à venir, jalons et échéances compris.
  #
  # §10.4 dit qu'un projet doit exposer une « étendue planifiable ». Terranova n'a
  # pas de champ de dates de projet, et en inventer un obligerait à le saisir deux
  # fois. L'étendue est donc **dérivée** de ce que le projet contient déjà de daté :
  # échéances de to-dos et de cartes, et événements du calendrier. Un projet sans
  # rien de daté n'a pas de barre — il n'est pas « en jeu », et l'afficher vide
  # ferait du bruit.
  class LineupQuery
    Bar = Struct.new(:project, :starts_on, :ends_on, :milestones, keyword_init: true) do
      # Position et largeur en pourcentage de la fenêtre, pour un rendu CSS pur.
      def offset_percent(from, to) = ((starts_on - from).to_f / (to - from) * 100).clamp(0, 100)
      def width_percent(from, to) = (((ends_on - starts_on).to_f + 1) / (to - from) * 100).clamp(1, 100)
    end

    Milestone = Struct.new(:date, :title, :kind, keyword_init: true)

    def initialize(user:, hub:, from:, to:)
      @user = user
      @hub = hub
      @from = from
      @to = to
    end

    def bars
      dated_by_project.filter_map do |project, milestones|
        dates = milestones.map(&:date)
        Bar.new(
          project: project,
          starts_on: [ dates.min, @from ].max,
          ends_on: [ dates.max, @to ].min,
          milestones: milestones.sort_by(&:date)
        )
      end.sort_by { |bar| [ bar.starts_on, bar.project.name ] }
    end

    private

    def dated_by_project
      grouped = Hash.new { |h, k| h[k] = [] }

      each_dated_recording do |recording, date, kind|
        next unless date&.between?(@from, @to)
        grouped[recording.bucket] << Milestone.new(date: date, title: recording.title.to_s, kind: kind)
      end

      grouped
    end

    def each_dated_recording
      visible.where(recordable_type: "Todo").preload(:bucket, :recordable).find_each do |r|
        yield(r, r.recordable&.due_on, "todo")
      end
      visible.where(recordable_type: "Card").preload(:bucket, :recordable).find_each do |r|
        yield(r, r.recordable&.due_on, "card")
      end
      visible.where(recordable_type: "ScheduleEntry").without_series_rules.preload(:bucket, :recordable).find_each do |r|
        yield(r, r.recordable&.starts_at&.in_time_zone&.to_date, "event")
      end
    end

    def visible = Recording.visible_to(@user, @hub).active
  end
end
