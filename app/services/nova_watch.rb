# VEILLE DE NOVA — chaque lundi, elle relit un projet et ne parle que si
# quelque chose coince.
#
# Terranova relance déjà beaucoup de choses mécaniquement : le digest, les
# rappels d'échéance J-1, les tâches du lundi. La veille n'en est pas un de plus.
# Elle fait ce qu'une collègue attentive ferait en passant la tête dans le
# projet : remarquer ce qui traîne, et le dire UNE fois, en une note.
#
# ── DEUX TEMPS, ET LE PREMIER EST GRATUIT ────────────────────────────────────
# 1. `signals` : des faits, lus en SQL, sans modèle — tâches et cartes en
#    retard (avec leur responsable, ou l'absence de responsable), messages qui
#    posaient une question et n'ont reçu aucune réponse, projet sans activité
#    alors qu'il reste du travail ouvert.
# 2. S'il n'y a RIEN, on s'arrête là : pas d'appel au modèle, pas de message.
#    Le silence est la réponse la plus fréquente, et elle ne coûte rien.
#    Sinon, Nova rédige une note courte à partir de ces faits, et la poste sur
#    le tableau de messages du projet (les membres abonnés au projet sont
#    prévenus, comme pour tout message).
#
# ── ELLE LIT, ELLE N'AGIT PAS ────────────────────────────────────────────────
# Pendant la veille, Nova n'a que ses outils de LECTURE (`READ_TOOLS`) : elle
# peut aller voir une tâche ou un document pour mieux juger, jamais en créer,
# en cocher ni en réassigner. Elle peut aussi juger que rien ne mérite d'être
# dit et répondre `NovaBrain::SILENCE` : rien n'est posté.
class NovaWatch
  QUESTION_WINDOW = 14.days  # on regarde les questions des deux dernières semaines…
  QUESTION_GRACE = 2.days    # … qui ont eu au moins deux jours pour trouver réponse
  DORMANT_AFTER = 21.days    # trois semaines sans geste, avec du travail ouvert
  MAX_ITEMS = 12             # par catégorie : au-delà, on compte sans lister
  MIN_INTERVAL = 6.days      # au plus une veille par projet et par semaine

  READ_TOOLS = %w[read_project list_todos search_recordings list_documents read_document
                  list_event_minutes read_event_minutes api_operations api_describe api_read].freeze

  RULES = <<~TXT.freeze
    Tu fais la VEILLE HEBDOMADAIRE de ce projet : l'équipe t'a demandé de relire le
    projet chaque lundi et de signaler ce qui coince. On te donne les faits relevés.
    Écris UNE note courte, en français, adressée à l'équipe du projet :
    - commence directement par l'essentiel, sans formule d'introduction ni de politesse ;
    - au plus 5 points, du plus important au moins important, chacun en une phrase,
      en nommant la personne concernée quand il y en a une ;
    - pour chaque point, propose le prochain geste concret (« qui reprend ? »,
      « on décale l'échéance ? », « quelqu'un peut répondre à X ? ») ;
    - n'invente rien au-delà des faits et de ce que tes outils de lecture montrent.
    Tu n'as que des outils de lecture : ne promets aucune action.
    Si, tout bien pesé, rien ne mérite l'attention de l'équipe, réponds EXACTEMENT
    #{NovaBrain::SILENCE} et rien d'autre.
  TXT

  Signals = Data.define(:overdue, :unanswered, :dormant_since) do
    def empty? = overdue.empty? && unanswered.empty? && dormant_since.nil?
  end

  # Le job : tous les projets qui ont activé la veille, dans tous les hubs.
  def self.due(now: Time.current)
    Project.active.where(is_template: false, nova_watch: true)
           .where("nova_watch_ran_at IS NULL OR nova_watch_ran_at < ?", now - MIN_INTERVAL)
  end

  def initialize(project, today: Date.current)
    @project = project
    @today = today
  end

  attr_reader :project, :today

  # Une passe : relève, rédige si besoin, poste. Rend le recording du message
  # posté, ou nil (rien à dire, ou Nova a jugé que rien ne méritait d'être dit).
  def run!
    project.update_columns(nova_watch_ran_at: Time.current)
    found = signals
    return nil if found.empty?

    note = draft(found)
    return nil if note.blank? || silent?(note) || failed?(note)

    post!(note)
  end

  def signals
    Signals.new(overdue: overdue, unanswered: unanswered, dormant_since: dormant_since)
  end

  # Les faits, en texte, tels que le modèle les reçoit.
  def facts(found = signals)
    lines = [ "Projet « #{project.name} » — veille du #{I18n.l(today, format: :long)}." ]
    if found.overdue.any?
      lines.push "", "En retard (#{found.overdue.size}) :"
      found.overdue.first(MAX_ITEMS).each do |item|
        lines << "- #{item[:kind]} « #{item[:title]} » (##{item[:id]}) — échéance #{I18n.l(item[:due_on])}, " \
                 "#{item[:assignees].presence ? "assignée à #{item[:assignees].join(', ')}" : "sans responsable"}"
      end
    end
    if found.unanswered.any?
      lines.push "", "Questions restées sans réponse (#{found.unanswered.size}) :"
      found.unanswered.first(MAX_ITEMS).each do |item|
        lines << "- message « #{item[:title]} » (##{item[:id]}) de #{item[:author]}, posté le #{I18n.l(item[:posted_on])}"
      end
    end
    if found.dormant_since
      lines.push "", "Aucune activité dans le projet depuis le #{I18n.l(found.dormant_since)}, " \
                   "alors qu'il reste #{open_todos.count} tâche(s) ouverte(s)."
    end
    lines.join("\n")
  end

  private

  def hub = project.hub

  def draft(found)
    tools = ReadOnlyTools.new(NovaTools.new(hub: hub, project: project, actor: User.nova))
    NovaBrain.respond(prompt: "Rédige la note de veille de cette semaine.", context: facts(found),
                      hub: hub, project: project, actor: User.nova, tools: tools,
                      extra_system: RULES, task: "veille")
  end

  def post!(note)
    nova = User.nova
    board = board_for(nova)
    Message.post!(board, creator: nova, title: I18n.t("nova_watch.titre", date: I18n.l(today, format: :long)),
                         body: NovaHtml.format(note))
  end

  def board_for(nova)
    project.tools.find_by(kind: "message_board")&.root_recording ||
      project.install_tool!(kind: "message_board", creator: nova).root_recording
  end

  def silent?(note) = note.strip == NovaBrain::SILENCE

  # `NovaBrain.respond` rend une phrase d'excuse quand il échoue (clé absente,
  # panne) : elle n'a rien à faire sur le tableau de messages d'un projet.
  def failed?(note)
    [ NovaBrain::PLACEHOLDER, I18n.t("nova.failure.timeout"), I18n.t("nova.failure.generic") ].include?(note.strip)
  end

  def overdue
    todos = recordings_of("Todo")
            .joins("JOIN todos t ON t.id = recordings.recordable_id")
            .where("t.completed = ? AND t.due_on < ?", false, today)
            .preload(recordable: :assignees).to_a
    cards = recordings_of("Card")
            .joins("JOIN cards c ON c.id = recordings.recordable_id")
            .where("c.due_on < ?", today)
            .preload(parent: :recordable, recordable: :assignees).to_a
            .reject { |r| r.recordable.done? }
    (todos.map { |r| item(r, "tâche") } + cards.map { |r| item(r, "carte") })
      .sort_by { |i| i[:due_on] }
  end

  def item(recording, kind)
    { id: recording.id, kind: kind, title: recording.title.presence || recording.recordable.try(:title).to_s,
      due_on: recording.recordable.due_on,
      assignees: recording.recordable.assignees.reject { |u| u == User.nova }.map(&:display_name) }
  end

  # Un message des deux dernières semaines, posé par un humain, qui posait une
  # question (un « ? » dans le titre ou le corps) et n'a reçu aucun commentaire.
  def unanswered
    from = (today - QUESTION_WINDOW).beginning_of_day
    to = (today - QUESTION_GRACE).end_of_day
    recordings_of("Message").where(created_at: from..to).preload(:creator, :recordable).order(:created_at)
                            .select { |r| r.creator&.human? && question?(r) && r.comments.none? }
                            .map do |r|
      { id: r.id, title: r.title.to_s, author: r.creator.display_name, posted_on: r.created_at.to_date }
    end
  end

  def question?(recording)
    body = recording.recordable.try(:body)
    text = "#{recording.title} #{body.respond_to?(:to_plain_text) ? body.to_plain_text : body}"
    text.include?("?")
  end

  def dormant_since
    return nil unless open_todos.exists?

    last = project.recordings.maximum(:updated_at)
    return nil if last.nil? || last >= today.beginning_of_day - DORMANT_AFTER

    last.to_date
  end

  def open_todos
    recordings_of("Todo").joins("JOIN todos t ON t.id = recordings.recordable_id").where("t.completed = ?", false)
  end

  def recordings_of(type)
    Recording.active.where(bucket: project, recordable_type: type)
  end

  # Les outils de Nova, réduits à la lecture. Ce qui n'est pas listé n'est ni
  # offert au modèle ni exécuté s'il le demande quand même.
  class ReadOnlyTools
    def initialize(tools)
      @tools = tools
    end

    def definitions = @tools.definitions.select { |d| READ_TOOLS.include?(d[:name].to_s) }

    def execute(name, input)
      return "Outil indisponible pendant la veille (lecture seule) : #{name}" unless READ_TOOLS.include?(name.to_s)

      @tools.execute(name, input)
    end

    def close = @tools.close
  end
end
