module Reports
  # ISC-39 — socle de requêtes des rapports « travail » (art. 1161 : Upcoming
  # assignments, Overdue to-dos, Unassigned work, Someone's assignments).
  #
  # Un seul point d'entrée pour deux raisons :
  #   • la **visibilité** — tous les rapports honorent l'appartenance aux projets
  #     (art. 1161 §10.2). Elle passe par `Recording.visible_to`, qui l'enforce en
  #     SQL ; aucun rapport ne refait ce filtrage à la main.
  #   • la **symétrie to-do / carte** — Basecamp traite les deux comme « du
  #     travail ». Les écrans n'ont donc pas à connaître les deux schémas.
  class WorkQuery
    Item = Struct.new(:recording, :kind, :due_on, :assignees, :completed_at, keyword_init: true) do
      def title = recording.title
      def project = recording.bucket
      def overdue?(today = Date.current) = due_on.present? && due_on < today
    end

    def initialize(user:, hub:, today: Date.current)
      @user = user
      @hub = hub
      @today = today
    end

    # Travail ouvert (non terminé) visible par l'utilisateur, to-dos ET cartes.
    def open_work = @open_work ||= open_todos + open_cards

    # Art. 1161 #4 — dû dans les jours/semaines qui viennent (aujourd'hui inclus).
    def upcoming(within: 14.days)
      horizon = @today + within
      open_work.select { |i| i.due_on && i.due_on >= @today && i.due_on <= horizon }
               .sort_by(&:due_on)
    end

    # Art. 1161 #5 — en retard, **groupé par ampleur du retard**. L'ordre des clés
    # est significatif : c'est celui de l'écran.
    def overdue_buckets
      late = open_work.select { |i| i.overdue?(@today) }.sort_by(&:due_on)
      {
        "today" => late.select { |i| i.due_on == @today - 1 },
        "this_week" => late.select { |i| i.due_on < @today - 1 && i.due_on >= @today - 7 },
        "last_week" => late.select { |i| i.due_on < @today - 7 && i.due_on >= @today - 14 },
        "older" => late.select { |i| i.due_on < @today - 14 }
      }
    end

    # Art. 1161 #6 — travail sans personne dessus.
    def unassigned = open_work.select { |i| i.assignees.empty? }

    # Art. 1161 #9 — tout le travail assigné à quelqu'un, tous projets confondus.
    def assigned_to(person)
      return [] if person.blank?
      open_work.select { |i| i.assignees.any? { |u| u.id == person.id } }
    end

    # Personnes à proposer dans les rapports « quelqu'un » : les membres du hub.
    def hub_people = @hub.users.where(kind: "human").par_nom.order(:email_address)

    private

    def visible = Recording.visible_to(@user, @hub).active

    def open_todos
      recordings = visible.where(recordable_type: "Todo").preload(:bucket, recordable: :assignees)
      recordings.filter_map do |r|
        todo = r.recordable
        next if todo.nil? || todo.completed?
        Item.new(recording: r, kind: "todo", due_on: todo.due_on, assignees: todo.assignees.to_a)
      end
    end

    # Une carte est « terminée » quand elle est dans la colonne done (ISC-122) —
    # il n'y a pas de booléen à interroger, c'est l'appartenance qui fait foi.
    def open_cards
      # La colonne d'une carte se lit sur la SPINE : c'est le parent du recording
      # qui la porte, pas une association du recordable. `Card` n'a jamais eu de
      # `card_column` — l'appeler levait `NoMethodError` dès qu'un seul projet
      # visible contenait une carte, et faisait tomber les QUATRE rapports de
      # travail (à venir, en retard, sans assigné, par personne). Les fixtures
      # n'avaient pas de carte : la suite restait verte pendant que les écrans
      # étaient morts en vrai.
      recordings = visible.where(recordable_type: "Card")
                          .preload(:bucket, { recordable: :assignees }, { parent: :recordable })
      recordings.filter_map do |r|
        card = r.recordable
        next if card.nil?
        colonne = r.parent&.recordable
        next if colonne.is_a?(CardColumn) && colonne.done?

        Item.new(recording: r, kind: "card", due_on: card.due_on, assignees: card.assignees.to_a)
      end
    end
  end
end
