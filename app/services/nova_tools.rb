# Nova's internal tools (Claude tool-use). Everything here is STRICTLY scoped to a
# single hub (ISC-32 + ISC-40 isolation) — except `network_experience`, the governed
# cross-hub bridge that only ever reads projects explicitly opted in (ISC-33).
# `create_todo` is Nova ACTING (ISC-48): attributed to Nova, tracked in activity,
# undoable via the normal trash, bounded to projects she belongs to. #1130 closes
# the loop — `complete_todo` and `update_todo` let her check off and correct what
# she opened, behind the spine's own guard (`Recording.visible_to`).
class NovaTools
  MAX_RESULTS = 25

  # ── ISC-1168/1169/1171 (#1185) — LES OUTILS DU TERRANOVA BUILDER ────────────
  #
  # `human` est LA personne qui parle (jamais Nova) : c'est à son nom qu'une
  # demande est déposée par `create_builder_request`. Sans elle, l'outil n'est
  # même pas proposé — une demande née « de Nova » n'aurait ni auteur à prévenir,
  # ni personne à qui poser la question de clarification.
  #
  # `source` dit OÙ se tient la conversation (son nom, sa route, son chemin) :
  # c'est le contexte de capture d'une demande née dans un fil, l'équivalent de
  # ce que le navigateur envoie depuis la modale (B2).
  #
  # `builder_request` + `duplicate_candidates` n'existent que le temps du triage
  # (`BuilderTriageJob`) : ils ouvrent trois outils de plus, et ces trois-là
  # n'ont aucun sens ailleurs.
  Source = Struct.new(:label, :route, :path, keyword_init: true)

  TAG_DOUBLON = "Doublon possible".freeze
  MAX_TAGS_NOVA = 3
  MAX_DOUBLONS_CITES = 2
  EXTRAIT_DOUBLON = 140

  def initialize(hub:, project: nil, actor: User.nova, human: nil, source: nil,
                 builder_request: nil, duplicate_candidates: [])
    @hub = hub
    @project = project
    @actor = actor
    @human = human
    @source = source
    @builder_request = builder_request
    @duplicate_candidates = Array(duplicate_candidates)
    @reported_duplicates = []
    @applied_tags = []
  end

  attr_reader :hub, :project, :actor, :human, :source, :builder_request, :duplicate_candidates
  # Ce que le triage a RÉELLEMENT obtenu du modèle — lu par le job après coup
  # pour composer sa phrase. Des faits, pas des intentions : les tags sont déjà
  # posés, les doublons déjà notés quand ces listes se remplissent.
  attr_reader :reported_duplicates, :applied_tags

  # Claude tool-use schema (the contract sent to the model).
  def definitions
    [
      tool("list_projects", "Liste les projets du hub courant accessibles à Nova (id, nom, type).",
           {}),
      tool("read_project", "Détaille un projet : ses outils et ses contenus récents.",
           { project_id: int("id du projet") }, %w[project_id]),
      tool("search_recordings", "Recherche dans tous les contenus du hub courant par titre.",
           { query: str("texte recherché") }, %w[query]),
      tool("list_documents", "Liste les fichiers et documents de « Docs & Files » des projets accessibles (id, type, titre) pour pouvoir en lire le contenu.",
           {}),
      tool("read_document", "Lit le CONTENU d'un Document ou d'un fichier (Upload) de « Docs & Files » par son id (texte, PDF ou image). Lecture seule.",
           { recording_id: int("id du Document/Upload (cf. list_documents)") }, %w[recording_id]),
      tool("list_todos", "Liste les tâches ouvertes d'un projet, avec assignés et échéance.",
           { project_id: int("id du projet") }, %w[project_id]),
      tool("create_todo", "Crée une tâche (to-do) dans un projet. Action attribuée à Nova, traçée et annulable.",
           { project_id: int("id du projet"), title: str("intitulé de la tâche"),
             assignee_email: str("email d'un membre à assigner (optionnel)"),
             due_on: str("échéance AAAA-MM-JJ (optionnel)") }, %w[project_id title]),
      # #1130 — Nova REFERME ce qu'elle ouvre. Sans ces deux outils elle créait
      # du travail sans jamais pouvoir le clore ni le corriger.
      tool("complete_todo", "Coche une tâche existante (la marque terminée), ou la rouvre. L'id est celui rendu par list_todos ou par create_todo.",
           { recording_id: int("id de la tâche (cf. list_todos)"),
             completed: bool("true = marquer terminée (défaut), false = rouvrir") }, %w[recording_id]),
      tool("update_todo", "Modifie une tâche existante : son intitulé, son échéance, sa personne assignée. Seuls les champs transmis changent ; une chaîne vide retire l'échéance ou l'assignation.",
           { recording_id: int("id de la tâche (cf. list_todos)"),
             title: str("nouvel intitulé (optionnel)"),
             due_on: str("nouvelle échéance AAAA-MM-JJ, chaîne vide pour la retirer (optionnel)"),
             assignee_email: str("email du membre à assigner, chaîne vide pour désassigner (optionnel)") },
           %w[recording_id]),
      # ISC-617 — Nova LIVRE du travail, pas seulement des réponses : une page
      # rédigée dans « Docs & Fichiers », commentable et versionnée comme les autres.
      tool("create_document", "Crée un document (une page rédigée) dans « Docs & Fichiers » d'un projet — pour livrer un texte long : draft, compte-rendu, proposition. Corps en markdown léger (## titres, - listes, **gras**). Action attribuée à Nova, traçée et annulable.",
           { project_id: int("id du projet"), title: str("titre du document"),
             body: str("contenu du document, markdown léger") }, %w[project_id title body]),
      tool("network_experience", "Retour d'expérience d'AUTRES hubs : seulement les projets explicitement partagés au réseau.",
           { topic: str("sujet recherché") }, %w[topic]),
      # ISC-445 — les comptes-rendus d'événements sont la mémoire vivante de
      # Semisto : ce qui s'est dit en réunion, en séance, sur le terrain. C'est la
      # matière qui manquait à Nova pour connaître l'association autrement que par
      # ses tâches et ses documents.
      tool("list_event_minutes", "Liste les événements (réunions, séances, chantiers) dont le COMPTE-RENDU a été rédigé — la mémoire des rencontres de l'association. Rend id, date, titre et projet.",
           { since: str("ne garder que les événements à partir de cette date, AAAA-MM-JJ (optionnel)"),
             query: str("filtre sur le titre de l'événement (optionnel)") }),
      tool("read_event_minutes", "Lit le COMPTE-RENDU d'un événement par son id (cf. list_event_minutes) : ce qui s'y est réellement dit. Lecture seule.",
           { recording_id: int("id de l'événement (cf. list_event_minutes)") }, %w[recording_id])
    ] + memory_definitions + api_definitions + builder_definitions
  end

  # La mémoire d'équipe : Nova PROPOSE, un admin du hub valide (cf. `NovaSkill`).
  # Pas pendant le triage du Builder, où elle n'a qu'une demande à classer.
  def memory_definitions
    return [] if builder_request

    [ tool("propose_knowledge",
           "Propose un SAVOIR à retenir durablement pour ce hub : une décision prise, une préférence de l'équipe, un tarif, " \
           "une procédure, un contact clé. Il n'entre dans ta mémoire qu'après validation par un admin du hub. " \
           "Ne propose que ce qui restera vrai dans des mois, jamais une info passagère, et jamais ce que tes savoirs " \
           "chargés disent déjà. Dis à la personne que tu l'as proposé et qu'un admin doit le valider dans Réglages → Nova.",
           { title: str("le savoir en quelques mots, ex. « Tarif régie 2026 »"),
             body: str("le savoir lui-même, complet et autonome (qui, quoi, depuis quand, d'où ça vient)"),
             usage: str("quand t'en servir, en une phrase (optionnel)") },
           %w[title body]) ]
  end

  # Toute l'API (cf. `NovaApi`), à côté des gestes écrits à la main. Pas pendant
  # le triage du Builder : là, Nova n'a qu'une demande à classer, et rien à
  # écrire ailleurs.
  def api_definitions
    return [] if builder_request

    api.definitions(method(:tool))
  end

  def api = @api ||= NovaApi.new(hub: hub, user: actor)

  # Appelé par `NovaBrain.respond` en fin de réponse : révoque le jeton API
  # éphémère s'il a servi.
  def close = @api&.close

  # ISC-1171 — « @nova, note ça comme demande » n'est offert QU'À un humain : la
  # demande naît au nom de celui qui parle, et Nova n'est pas celui qui parle.
  # ISC-1168/1169 — les trois outils de triage n'existent que pendant le triage,
  # et `report_duplicates` seulement s'il y a des candidats à désigner.
  def builder_definitions
    outils = []
    if human&.human?
      outils << tool("create_builder_request",
                     "Note une demande d'évolution de Terranova (un bug, un besoin, une idée, une question) dans le Terranova Builder, AU NOM de la personne qui te parle. Utilise-le quand on te dit « note ça », « c'est une demande », « il faudrait que Terranova fasse ça ». Ne l'utilise jamais pour une tâche de projet (create_todo).",
                     { title: str("la demande en une phrase courte"),
                       kind: str("bug (quelque chose ne marche pas), need (il manque quelque chose), idea (une idée), question (je ne sais pas comment faire)"),
                       body: str("ce que la personne a raconté : ce qu'elle faisait, ce qu'elle attendait, ce qui s'est passé") },
                     %w[title kind body])
    end
    return outils if builder_request.nil?

    if duplicate_candidates.any?
      outils << tool("report_duplicates",
                     "Signale que cette demande redemande LA MÊME CHOSE qu'une ou plusieurs demandes existantes de la liste qu'on t'a donnée. Le même écran ne suffit pas : il faut la même demande. Ne fusionne rien — tu signales, des humains décideront.",
                     { ids: { type: "array", items: { type: "integer" },
                              description: "les numéros des demandes identiques, pris dans la liste fournie" },
                       reason: str("en dix mots, pourquoi c'est la même chose") },
                     %w[ids])
    end
    outils << tool("apply_tags",
                   "Pose jusqu'à trois étiquettes EXISTANTES sur cette demande, prises dans la liste qu'on t'a donnée. Tu n'en inventes aucune : une étiquette qui te manque se propose dans ta réponse, elle ne se crée pas.",
                   { names: { type: "array", items: { type: "string" },
                              description: "les noms d'étiquettes, tels qu'écrits dans la liste fournie" } },
                   %w[names])
    outils << tool("suggest_kind",
                   "Signale que le type choisi par la personne te semble faux (par exemple : elle a dit « idée » et c'est un bug). Tu ne changes rien — tu le notes pour l'équipe.",
                   { kind: str("bug, need, idea ou question") }, %w[kind])
    outils
  end

  # Dispatch a tool call → a human/string result fed back to Claude.
  def execute(name, input)
    input = (input || {}).with_indifferent_access
    case name
    when "list_projects"      then list_projects
    when "read_project"       then read_project(input[:project_id])
    when "search_recordings"  then search_recordings(input[:query])
    when "list_documents"     then list_documents
    when "read_document"      then read_document(input[:recording_id])
    when "list_todos"         then list_todos(input[:project_id])
    when "create_todo"        then create_todo(input)
    when "complete_todo"      then complete_todo(input)
    when "update_todo"        then update_todo(input)
    when "create_document"    then create_document(input)
    when "network_experience" then network_experience(input[:topic])
    when "list_event_minutes" then list_event_minutes(input[:since], input[:query])
    when "read_event_minutes" then read_event_minutes(input[:recording_id])
    when "create_builder_request" then create_builder_request(input)
    when "report_duplicates"  then report_duplicates(input)
    when "apply_tags"         then apply_tags(input[:names])
    when "suggest_kind"       then suggest_kind(input[:kind])
    when "propose_knowledge"  then builder_request ? "Outil inconnu : #{name}" : propose_knowledge(input)
    when *NovaApi::NAMES      then builder_request ? "Outil inconnu : #{name}" : api.execute(name, input)
    else "Outil inconnu : #{name}"
    end
  rescue => e
    "Erreur de l'outil #{name} : #{e.message}"
  end

  private

  # ---- read tools (hub-scoped) -------------------------------------------------

  def accessible_projects
    Project.in_hub(hub).active.where(is_template: false)
           .where(id: ProjectMembership.where(user: actor).select(:project_id))
  end

  def list_projects
    rows = accessible_projects.order(:name).map { |p| "##{p.id} #{p.name} (#{p.kind})" }
    rows.any? ? rows.join("\n") : "Aucun projet accessible dans ce hub."
  end

  def find_project(id)
    accessible_projects.find_by(id: id) ||
      Project.in_hub(hub).active.find_by(id: id) # readable in-hub even if Nova not a member
  end

  def read_project(id)
    p = find_project(id) or return "Projet introuvable dans ce hub."
    tools = p.tools.order(:position).map { |t| "#{t.kind}:#{t.name || t.kind}" }.join(", ")
    recent = Recording.in_hub(hub).active.where(bucket_id: p.id)
                      .order(updated_at: :desc).limit(10).map { |r| "- #{r.recordable_type}: #{r.title}" }
    "Projet ##{p.id} « #{p.name} » (#{p.kind})\nOutils: #{tools.presence || '—'}\nContenus récents:\n#{recent.join("\n").presence || '—'}"
  end

  # ---- Comptes-rendus d'événements (ISC-445, lecture seule) --------------------
  # Même périmètre que les autres outils : hub courant ∩ projets où Nova est
  # membre (`accessible_projects`). Un compte-rendu d'un projet dont elle n'a pas
  # l'accès n'existe pas pour elle — le pont réseau reste gouverné par ailleurs.

  def event_minutes_scope
    Recording.where(recordable_type: "ScheduleEntry", bucket_id: accessible_projects.select(:id))
             .active
             .joins("JOIN schedule_entries se ON se.id = recordings.recordable_id")
             .joins("JOIN action_text_rich_texts rt ON rt.record_type = 'ScheduleEntry' " \
                    "AND rt.record_id = se.id AND rt.name = 'minutes'")
             .where("rt.body IS NOT NULL AND rt.body != ''")
  end

  def list_event_minutes(since = nil, query = nil)
    scope = event_minutes_scope
    if since.present?
      date = Date.parse(since.to_s) rescue nil
      scope = scope.where("se.starts_at >= ?", date.beginning_of_day) if date
    end
    scope = scope.where("recordings.title ILIKE ?", "%#{query.to_s.strip}%") if query.present?

    rows = scope.includes(:bucket, :recordable).order("se.starts_at DESC").limit(MAX_RESULTS).map do |r|
      on = r.recordable.starts_at
      "- ##{r.id} #{on ? I18n.l(on.to_date) : "sans date"} — #{r.title} [#{r.bucket.name}]"
    end
    return "Aucun événement avec compte-rendu#{" depuis #{since}" if since.present?} dans ce hub." if rows.empty?

    "Événements dont le compte-rendu est rédigé (le plus récent d'abord) :\n#{rows.join("\n")}"
  end

  def read_event_minutes(recording_id)
    r = event_minutes_scope.includes(:bucket, recordable: :minutes).find_by(id: recording_id)
    return "Aucun compte-rendu accessible pour l'événement ##{recording_id}." unless r

    e = r.recordable
    entete = [ r.title, (I18n.l(e.starts_at.to_date) if e.starts_at), r.bucket.name ].compact.join(" · ")
    "#{entete}\n\n#{e.minutes.body.to_plain_text.strip}"
  end

  def search_recordings(query)
    return "Précise un texte à rechercher." if query.to_s.strip.blank?
    like = "%#{query.to_s.strip}%"
    rows = Recording.in_hub(hub).active.where("recordings.title ILIKE ?", like)
                    .includes(:bucket).order(updated_at: :desc).limit(MAX_RESULTS)
                    .map { |r| "- [#{r.bucket.name}] #{r.recordable_type}: #{r.title}" }
    rows.any? ? rows.join("\n") : "Aucun contenu ne correspond à « #{query} » dans ce hub."
  end

  # ---- Docs & Files reading (read-only) ----------------------------------------
  # Hub-scoped + project-access scoped via accessible_projects (ISC-101/102/103) ;
  # never writes (ISC-104). read_document returns content blocks (text/PDF/image)
  # so Claude reads the actual file, not just its title (ISC-95/96/98).

  def list_documents
    rows = Recording.in_hub(hub).active
                    .where(bucket_id: accessible_projects.select(:id), recordable_type: %w[Document Upload])
                    .includes(:bucket).order(updated_at: :desc).limit(MAX_RESULTS)
                    .map { |r| "##{r.id} [#{r.bucket.name}] #{r.recordable_type} : #{r.title}" }
    rows.any? ? rows.join("\n") : "Aucun document accessible dans « Docs & Files »."
  end

  def read_document(id)
    r = Recording.in_hub(hub).active
                 .where(bucket_id: accessible_projects.select(:id), recordable_type: %w[Document Upload])
                 .find_by(id: id)
    return "Document introuvable ou hors de ton accès." unless r

    rec = r.recordable
    blocks = []
    if rec.respond_to?(:body)
      text = rec.body.to_plain_text.to_s.strip
      blocks << { type: "text", text: "« #{r.title} » :\n#{text}" } if text.present?
      blocks.concat(embedded_blocks(rec.body))
    end
    blocks << NovaFiles.block_for(rec.file.blob) if rec.respond_to?(:file) && rec.file.attached?
    blocks.presence || "« #{r.title} » est vide."
  end

  # ActiveStorage blobs embedded inside an ActionText body (ISC-98), count-bounded (ISC-100).
  def embedded_blocks(rich_text)
    rich_text.embeds.first(5).map { |att| NovaFiles.block_for(att.blob) }
  rescue
    []
  end

  def list_todos(id)
    p = find_project(id) or return "Projet introuvable dans ce hub."
    todos = Recording.in_hub(hub).active.where(bucket_id: p.id, recordable_type: "Todo")
                     .includes(:recordable).order(:created_at).limit(MAX_RESULTS)
                     .select { |r| !r.recordable.completed }
    return "Aucune tâche ouverte dans « #{p.name} »." if todos.empty?
    # #1130 — l'id est RENDU : sans lui, `complete_todo` et `update_todo` n'ont
    # rien à viser, et Nova en serait réduite à deviner un numéro.
    todos.map do |r|
      who = r.recordable.assignees.map(&:display_name).join(", ").presence || "non assignée"
      due = r.recordable.due_on ? " — échéance #{r.recordable.due_on}" : ""
      "- ##{r.id} #{r.title} (#{who})#{due}"
    end.join("\n")
  end

  # ---- acting (ISC-48) ---------------------------------------------------------

  def create_todo(input)
    p = accessible_projects.find_by(id: input[:project_id]) ||
        (return "Nova n'a pas accès à ce projet pour y agir.")
    title = input[:title].to_s.strip
    return "Un intitulé de tâche est requis." if title.blank?

    list = todolist_for(p)
    recording = Recording.compose!(
      bucket: p, creator: actor, parent: list,
      recordable: Todo.new(due_on: parse_date(input[:due_on])), title: title
    )
    if (email = input[:assignee_email]).present?
      if (member = p.assignable_users.find_by(email_address: email))
        recording.recordable.assignee_ids = [ member.id ]
      end
    end
    recording.subscribe!(actor)
    recording.record_event!(actor: actor, action: "created", details: { by_nova: true })
    "✅ Tâche créée dans « #{p.name} » : « #{title} » (recording ##{recording.id}). Annulable via la corbeille."
  end

  # ---- refermer et corriger une tâche (#1130) ---------------------------------
  #
  # La garde n'est pas réécrite ici : c'est `Recording.visible_to` (ISC-179/180),
  # LE scope de la spine — dans le hub courant ET (projet all_access, ou membre,
  # ou admin du hub), enforcé en SQL. Un id d'un autre hub ou d'un projet fermé
  # ne résout donc rien du tout, et Nova le dit en français plutôt que d'inventer
  # un succès : c'est le seul défaut qu'on ne lui pardonnera pas.
  #
  # Les gestes eux-mêmes sont ceux du modèle — `Todo#complete!` (qui pose
  # l'événement, prévient les guetteurs #600 et les abonnés de la carte porteuse)
  # et `Todo#reopen!` (dont l'événement « reopened » se pose ici, exactement
  # comme le fait la spine API). Rien de parallèle.

  def visible_todo(id)
    Recording.visible_to(actor, hub).active.where(recordable_type: "Todo").find_by(id: id)
  end

  def todo_hors_portee(id)
    "Tâche ##{id} introuvable ou hors de ton accès — je ne peux pas agir dessus. " \
      "Vérifie l'id avec list_todos, ou demande à être ajoutée au projet."
  end

  def complete_todo(input)
    recording = visible_todo(input[:recording_id]) || (return todo_hors_portee(input[:recording_id]))
    todo = recording.recordable
    # #601 — une SÉRIE ne se coche pas : ce sont ses occurrences qui s'accomplissent.
    if todo.series?
      return "« #{recording.title} » est une tâche récurrente : ce sont ses occurrences qui se cochent, pas la série."
    end

    voulu = input.key?(:completed) ? ActiveModel::Type::Boolean.new.cast(input[:completed]) : true
    if voulu
      return "« #{recording.title} » était déjà terminée — rien n'a changé." if todo.completed?
      todo.complete!(by: actor)
      "✅ Tâche terminée : « #{recording.title} » (recording ##{recording.id})."
    else
      return "« #{recording.title} » n'était pas terminée — rien n'a changé." unless todo.completed?
      todo.reopen!
      recording.record_event!(actor: actor, action: "reopened", details: { by_nova: true })
      "↩️ Tâche rouverte : « #{recording.title} » (recording ##{recording.id})."
    end
  end

  def update_todo(input)
    recording = visible_todo(input[:recording_id]) || (return todo_hors_portee(input[:recording_id]))
    todo = recording.recordable
    faits = []

    if input.key?(:title)
      titre = input[:title].to_s.squish
      return "Un intitulé de tâche ne peut pas être vide." if titre.blank?
      if titre != recording.title
        recording.update!(title: titre)
        faits << "intitulé « #{titre} »"
      end
    end

    # Les deux champs restants répondent `[:ok, mention]`, `[:erreur, phrase]`
    # ou rien (valeur déjà en place). Un refus interrompt tout de suite.
    if input.key?(:due_on)
      etat, phrase = apply_due_on(todo, input[:due_on])
      return phrase if etat == :erreur
      faits << phrase if etat == :ok
    end

    if input.key?(:assignee_email)
      etat, phrase = apply_assignee(recording, todo, input[:assignee_email])
      return phrase if etat == :erreur
      faits << phrase if etat == :ok
    end

    return "Rien à modifier sur « #{recording.title} » : précise un intitulé, une échéance ou une assignation." if faits.empty?

    recording.record_event!(actor: actor, action: "updated", details: { by_nova: true })
    "✅ Tâche ##{recording.id} mise à jour : #{faits.join(", ")}."
  end

  # Une chaîne vide RETIRE l'échéance.
  def apply_due_on(todo, brut)
    valeur = brut.to_s.strip
    if valeur.blank?
      return nil if todo.due_on.nil?
      todo.update!(due_on: nil)
      return [ :ok, "échéance retirée" ]
    end

    date = parse_date(valeur)
    return [ :erreur, "Échéance illisible : « #{valeur} ». Attendu AAAA-MM-JJ." ] if date.nil?
    return nil if todo.due_on == date

    todo.update!(due_on: date)
    # #601 — déplacer l'ancre d'une SÉRIE reprojette ses occurrences futures,
    # comme à l'écran et par l'API : sans ça, la série annoncerait un planning
    # que ses occurrences ne suivent plus.
    TodoSeries.new(todo).requeue! if todo.series?
    [ :ok, "échéance #{date}" ]
  end

  # Le bornage aux MEMBRES du projet est celui de `create_todo` : une personne
  # hors projet recevrait une tâche qu'elle ne peut pas ouvrir.
  def apply_assignee(recording, todo, brut)
    email = brut.to_s.strip
    if email.blank?
      return nil if todo.assignees.empty?
      todo.assignee_ids = []
      return [ :ok, "assignation retirée" ]
    end

    membre = recording.bucket.assignable_users.find_by(email_address: email)
    unless membre
      return [ :erreur, "« #{email} » n'est pas membre de « #{recording.bucket.name} » : " \
                        "je ne peux pas lui assigner cette tâche." ]
    end
    return nil if todo.assignee_ids == [ membre.id ]

    todo.assignee_ids = [ membre.id ]
    [ :ok, "assignée à #{membre.display_name}" ]
  end

  # ISC-617 — livrer une page rédigée. Même contrat qu'une création à l'écran
  # (documents_controller#create) : compose! sous le Vault, corps ActionText,
  # abonnement, trace d'activité — donc commentaires, versions, corbeille et
  # recherche hérités. Le markdown de Nova passe par NovaHtml (échappé, borné).
  def create_document(input)
    p = accessible_projects.find_by(id: input[:project_id]) ||
        (return "Nova n'a pas accès à ce projet pour y agir.")
    title = input[:title].to_s.strip
    return "Un titre de document est requis." if title.blank?

    recording = Recording.compose!(bucket: p, creator: actor, parent: vault_for(p),
                                   recordable: Document.new, title: title)
    recording.recordable.update!(body: NovaHtml.format(input[:body]))
    recording.subscribe!(actor)
    recording.record_event!(actor: actor, action: "created", details: { by_nova: true })
    "✅ Document créé dans « #{p.name} » : « #{title} » (recording ##{recording.id}). Annulable via la corbeille."
  end

  # The Vault a document must hang under; install lazily (like todolist_for).
  def vault_for(project)
    project.tools.find_by(kind: "vault")&.root_recording ||
      project.install_tool!(kind: "vault", creator: actor).root_recording
  end

  # The Todoset/Todolist tree a todo must hang under; install/create lazily.
  def todolist_for(project)
    set = project.tools.find_by(kind: "todoset")&.root_recording ||
          project.install_tool!(kind: "todoset", creator: actor).root_recording
    # ISC-598 — la todolist système des tâches libres est écartée : Nova pose
    # ses tâches dans une liste VISIBLE, comme avant l'arrivée du bloc de tête.
    set.children.where(recordable_type: "Todolist").without_loose_todolist.active.order(:position, :created_at).first ||
      Recording.compose!(bucket: project, creator: actor, parent: set,
                         recordable: Todolist.new, title: "Tâches")
  end

  # ---- governed cross-hub bridge (ISC-33) -------------------------------------

  def network_experience(topic)
    return "Précise un sujet." if topic.to_s.strip.blank?
    like = "%#{topic.to_s.strip}%"
    shared = Project.network_shared.where.not(hub_id: hub.id) # other hubs, opt-in only
    rows = Recording.where(bucket_id: shared.select(:id)).active
                    .where("recordings.title ILIKE ?", like)
                    .includes(bucket: :hub).order(updated_at: :desc).limit(MAX_RESULTS)
                    .map { |r| "- [#{r.bucket.hub.name} / #{r.bucket.name}] #{r.recordable_type}: #{r.title}" }
    rows.any? ? "Retours d'expérience du réseau :\n#{rows.join("\n")}" :
                "Aucun retour d'expérience partagé par le réseau sur « #{topic} »."
  end

  # ---- Terranova Builder (ISC-1168/1169/1171) ---------------------------------

  # ISC-1171 — « @nova, note ça comme demande ». La demande naît AU NOM de
  # l'humain : c'est lui l'auteur, c'est lui qu'on préviendra, c'est lui qui
  # pourra la corriger tant qu'elle est neuve. Nova ne fait que tenir le stylo,
  # et les notes internes le disent en toutes lettres.
  #
  # `triaged_at` est posé D'EMBLÉE : l'accusé de réception (ISC-1167) n'a pas
  # lieu d'être ici — Nova est déjà dans la conversation, elle répond dans le fil
  # avec le lien. S'accuser réception à elle-même serait une réponse de plus à
  # lire pour rien.
  def create_builder_request(input)
    return "Je ne dépose pas de demande en mon propre nom." unless human&.human?

    titre = input[:title].to_s.strip
    return "Un titre est nécessaire pour noter une demande." if titre.blank?

    recording = composer_la_demande(titre, input)
    demande = recording.recordable
    demande.note_interne!("Créée par Nova à la demande de #{human.display_name} " \
                          "depuis « #{source&.label.presence || 'une conversation'} »")
    "✅ C'est noté : « #{titre} » → #{chemin_de_la_demande(recording)}"
  end

  def composer_la_demande(titre, input)
    route = source&.route.presence
    demande = BuilderRequest.new(
      kind: BuilderRequest::KINDS.include?(input[:kind].to_s) ? input[:kind].to_s : "need",
      triaged_at: Time.current, route: route, page_url: source&.path.presence,
      screen: (BuilderScreen.label(route) if route), interface: "projecto", origin_hub: hub)
    recording = Recording.compose!(bucket: Project.builder, creator: human, recordable: demande, title: titre)
    demande.update!(body: NovaHtml.format(input[:body]))
    # Les deux gestes que tout recordable posé « à la main » doit faire, exactement
    # comme le contrôleur de dépôt : l'auteur SUIT sa demande, et la naissance
    # entre dans l'activité.
    recording.subscribe!(human)
    recording.record_event!(actor: human, action: "created")
    recording
  end

  def chemin_de_la_demande(recording)
    Rails.application.routes.url_helpers.builder_request_path(recording)
  end

  # ISC-1168 — SIGNALER, JAMAIS FUSIONNER. La fusion transfère des voix et des
  # abonnements et ne se défait pas (B3) : ce n'est pas un geste qu'on confie à
  # un modèle. Nova pose une étiquette, écrit une ligne aux bâtisseurs, et la
  # décision reste humaine.
  def report_duplicates(input)
    # IDEMPOTENT (ISC-1172) : le triage peut RÉGÉNÉRER son texte, donc rappeler
    # l'outil. Sans cette garde, la seconde passe réécrirait les mêmes lignes
    # dans les notes internes des bâtisseurs.
    return "C'est déjà signalé." if reported_duplicates.any?

    ids = Array(input[:ids]).map(&:to_i)
    retenus = duplicate_candidates.select { |recording| ids.include?(recording.id) }
    return "Aucune de ces demandes n'était dans la liste que je t'ai donnée." if retenus.empty?

    @reported_duplicates = retenus.first(MAX_DOUBLONS_CITES)
    builder_request.tag!([ TAG_DOUBLON ], by: actor)
    raison = input[:reason].to_s.strip.presence
    retenus.each do |recording|
      builder_request.note_interne!(
        "Nova : doublon possible de ##{recording.id} « #{recording.title} »#{" — #{raison}" if raison}")
    end
    "Noté : #{retenus.size} doublon(s) possible(s) signalé(s), étiquette « #{TAG_DOUBLON} » posée. Rien n'a été fusionné."
  end

  # ISC-1169 — Nova pose des étiquettes, elle n'en crée aucune. Le vocabulaire
  # du Builder appartient à l'équipe : une IA qui invente des noms d'étiquettes
  # produit trois synonymes en une semaine et une barre de filtres illisible.
  # Ce qu'elle aurait voulu créer part en note interne — une proposition, que
  # quelqu'un accepte ou non.
  def apply_tags(names)
    return "C'est déjà fait." if @tags_traites # idempotent, cf. `report_duplicates`

    demandes = Array(names).map { |n| n.to_s.strip }.reject(&:blank?)
    return "Aucune étiquette à poser." if demandes.empty?

    @tags_traites = true

    connus = tags_du_hub_produit
    existants, inconnus = demandes.partition { |nom| connus.any? { |t| t.casecmp?(nom) } }
    retenus = existants.first(MAX_TAGS_NOVA)
    @applied_tags = builder_request.tag!(retenus, by: actor) if retenus.any?
    inconnus.each { |nom| builder_request.note_interne!("Nova : suggère une étiquette « #{nom} »") }
    ignores = existants.drop(MAX_TAGS_NOVA)
    [ retenus.any? ? "Étiquettes posées : #{retenus.join(', ')}." : "Aucune étiquette existante ne correspondait.",
      ("Au-delà de trois, je n'en pose pas : #{ignores.join(', ')} restent de côté." if ignores.any?),
      ("Proposé à l'équipe (pas créé) : #{inconnus.join(', ')}." if inconnus.any?) ].compact.join(" ")
  end

  def tags_du_hub_produit
    Tag.where(hub_id: Hub.product!.id).pluck(:name)
  end

  # ISC-1169 — LE TYPE NE BOUGE PAS. Il a été choisi par la personne, il oriente
  # le triage, et le rebattre après coup ferait mentir ce sur quoi les autres se
  # sont prononcés. L'avis de Nova va aux bâtisseurs, pas dans la colonne.
  def suggest_kind(kind)
    voulu = kind.to_s.strip
    return "Ce type n'existe pas." unless BuilderRequest::KINDS.include?(voulu)
    return "C'est déjà le type choisi — rien à signaler." if voulu == builder_request.kind

    libelle = I18n.t("builder.kinds.#{voulu}.label", default: voulu)
    builder_request.note_interne!("Nova : ceci ressemble plutôt à #{libelle}")
    "Noté pour l'équipe. Le type choisi par la personne, lui, ne bouge pas."
  end

  # ---- mémoire d'équipe --------------------------------------------------------

  def propose_knowledge(input)
    titre = input[:title].to_s.strip.truncate(120)
    corps = input[:body].to_s.strip
    return "Il faut un titre et un contenu pour proposer un savoir." if titre.blank? || corps.blank?

    savoirs = NovaSkill.where(hub: hub).savoirs
    if savoirs.where("LOWER(title) = ?", titre.downcase).exists?
      return "Un savoir « #{titre} » existe déjà (ou attend déjà sa validation) : rien de nouveau proposé."
    end
    if savoirs.proposes.count >= NovaSkill::MAX_PROPOSITIONS
      return "#{NovaSkill::MAX_PROPOSITIONS} savoirs attendent déjà une validation dans Réglages → Nova : " \
             "je n'en propose pas d'autre avant qu'un admin les ait relus."
    end

    html = corps.split(/\n{2,}/).map { |bloc| "<div>#{ERB::Util.html_escape(bloc).gsub("\n", "<br>")}</div>" }.join
    skill = NovaSkill.create!(hub: hub, kind: NovaSkill::SAVOIR, title: titre, body: html,
                              usage: input[:usage].to_s.strip.presence&.truncate(255),
                              pending: true, enabled: false, proposed_by: human&.human? ? human : nil)
    "Savoir « #{skill.title} » proposé (n° #{skill.id}). Il entrera dans ta mémoire quand un admin du hub " \
      "l'aura validé dans Réglages → Nova."
  end

  # ---- schema helpers ----------------------------------------------------------

  def tool(name, desc, props, required = [])
    { name: name, description: desc,
      input_schema: { type: "object", properties: props, required: required } }
  end
  def str(d) = { type: "string", description: d }
  def int(d) = { type: "integer", description: d }
  def bool(d) = { type: "boolean", description: d }
  def parse_date(v) = (Date.parse(v.to_s) rescue nil)
end
