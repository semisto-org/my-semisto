module Reports
  # ISC-39 (art. 1161 #7) — « Tasks added/completed » : combien de travail est
  # créé et terminé au fil du temps, filtrable par type (to-do / carte) et par
  # période.
  #
  # Les deux séries sont renvoyées ensemble parce que c'est leur écart qui
  # informe : « on en crée plus qu'on n'en termine » ne se lit pas sur une courbe
  # isolée. Chaque jour de la fenêtre est présent, même à zéro — un trou dans la
  # série se lit comme une absence de données, pas comme une absence d'activité.
  class ThroughputQuery
    Day = Struct.new(:date, :added, :completed, keyword_init: true)

    KINDS = { "todo" => %w[Todo], "card" => %w[Card], "all" => %w[Todo Card] }.freeze

    def initialize(user:, hub:, days: 30, kind: "all", today: Date.current)
      @user = user
      @hub = hub
      @days = days
      @types = KINDS.fetch(kind, KINDS["all"])
      @today = today
    end

    def series
      window = (@today - (@days - 1))..@today
      added = counts_by_day(created_counts)
      completed = counts_by_day(completed_counts)

      window.map do |date|
        { date: date, added: added[date] || 0, completed: completed[date] || 0 }
      end
    end

    private

    def from = (@today - (@days - 1)).beginning_of_day

    def visible = Recording.visible_to(@user, @hub).where(recordable_type: @types)

    # Créations : datées par le Recording, qui est le fait métier (« un travail a
    # été ajouté au projet »).
    def created_counts
      visible.where(created_at: from..).pluck(:created_at)
    end

    # Complétions : datées par le recordable, seul porteur de `completed_at`.
    # Les archivés/corbeille comptent quand même — les avoir terminés reste vrai.
    def completed_counts
      stamps = []
      stamps += Todo.where(id: recordable_ids("Todo"), completed_at: from..).pluck(:completed_at) if @types.include?("Todo")
      stamps += Card.where(id: recordable_ids("Card"), completed_at: from..).pluck(:completed_at) if @types.include?("Card")
      stamps
    end

    def recordable_ids(type)
      Recording.visible_to(@user, @hub).where(recordable_type: type).select(:recordable_id)
    end

    # Les horodatages arrivent en UTC ; le regroupement se fait dans le fuseau de
    # l'application, sinon un événement de 23 h tombe le lendemain (piège prod
    # déjà payé sur le calendrier : conteneur en UTC, Time.zone en Brussels).
    def counts_by_day(timestamps)
      timestamps.compact.group_by { |t| t.in_time_zone.to_date }.transform_values(&:size)
    end
  end
end
