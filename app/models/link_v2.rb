# Où ouvrir un élément depuis l'app web v2 : sa page React quand elle existe,
# sinon `nil`, et l'appelant garde son chemin v1. Écrit une fois, lu par
# « Tout », « Mes boosts », la porte /ouvrir (donc la Recherche, les
# notifications, « Pour toi ») et les e-mails (`EverythingHelper#everything_item_url`).
#
# Ajouter un type : une ligne dans `CHEMINS`, et la table « type -> v1 -> v2 »
# se met à jour toute seule (`LinkV2.table`, balayée par
# `test/models/link_v2_test.rb`). Un type sans écran React n'y figure pas : il
# garde sa page v1.
#
# Un chemin est relatif à la base de l'app (`/app`) : `app_path` le rend tel
# quel (c'est ce que lit React Router), `app_url_path` le préfixe pour une
# redirection ou un lien d'e-mail.
module LinkV2
  BASE = "/app".freeze

  # Une tâche n'a sa page React que si elle vit dans LE todoset que les pages
  # React savent lire : celui de `ProjectTasks#todoset` (le premier outil
  # Tâches activé et offert par le hub). La sous-tâche d'une carte, l'action
  # d'une rétro, une tâche d'un second todoset ou d'un outil éteint y
  # répondraient 404 : elles gardent leur lien v1. Une liste ordinaire de même :
  # la liste système des tâches libres n'a pas de page.
  #
  # Messages, documents, cartes et boîtes suivent la même règle côté outil : un
  # outil éteint (ou masqué par le hub) n'a pas d'onglet React, le lien retombe
  # sur la v1 (`tool_shown?`).
  #
  # Les rétrospectives : `Retrospectives` ne cherche que dans `?board=` ou le
  # premier tableau, d'où le tableau dans le chemin.
  PATHS = {
    "Message"            => ->(r) { "/projects/#{r.bucket_id}/messages/#{r.id}" if tool_shown?(r) },
    # Le tableau voulu : l'onglet Messages lit `?board=` (le premier sinon).
    # Un message, lui, trouve son tableau tout seul.
    "MessageBoard"       => ->(r) { "/projects/#{r.bucket_id}/messages?board=#{r.id}" if tool_shown?(r) },
    "Document"           => ->(r) { "/projects/#{r.bucket_id}/documents/document/#{r.id}" if tool_shown?(r) && in_active_vault?(r) },
    "Upload"             => ->(r) { "/projects/#{r.bucket_id}/documents/file/#{r.id}" if tool_shown?(r) && in_active_vault?(r) },
    "CloudLink"          => ->(r) { "/projects/#{r.bucket_id}/documents/link/#{r.id}" if tool_shown?(r) },
    "Vault"              => ->(r) { "/projects/#{r.bucket_id}/documents/#{r.id}" if tool_shown?(r) },
    "Todo"               => ->(r) { "/projects/#{r.bucket_id}/todos/#{r.id}" if readable_todoset?(r.ancestor_todoset) },
    "Todolist"           => ->(r) { "/projects/#{r.bucket_id}/todolists/#{r.id}" if readable_todoset?(r.ancestor_todoset) && !r.recordable.loose? },
    "Todoset"            => ->(r) { "/projects/#{r.bucket_id}/tasks" if readable_todoset?(r) },
    "CardTable"          => ->(r) { "/projects/#{r.bucket_id}/card-tables/#{r.id}" if tool_shown?(r) },
    "CardColumn"         => ->(r) { "/projects/#{r.bucket_id}/columns/#{r.id}" if tool_shown?(r) },
    "Card"               => ->(r) { "/projects/#{r.bucket_id}/cards/#{r.id}" if tool_shown?(r) },
    "ScheduleEntry"      => ->(r) { "/events/#{r.id}" },
    "Retrospective"      => ->(r) { "/projects/#{r.bucket_id}/retrospectives/#{r.id}?board=#{r.parent_id}" },
    "RetrospectiveBoard" => ->(r) { "/projects/#{r.bucket_id}/retrospectives?board=#{r.id}" },
    # Un post-it vit sur une étape de sa rétro : le lien ouvre cette étape.
    "RetroNote"          => ->(r) { "/projects/#{r.bucket_id}/retrospectives/#{r.parent_id}?#{{ board: r.parent.parent_id, step: r.recordable.step }.to_query}" if r.parent&.recordable_type == "Retrospective" },
    # La page de discussion d'un instantané du Hill Chart : il vit sous LE todoset
    # que lisent les pages React (sa racine est son parent).
    "HillChartSnapshot"  => ->(r) { "/projects/#{r.bucket_id}/tasks/hill-chart/snapshots/#{r.id}" if readable_todoset?(r.parent) },
    "Campfire"           => ->(r) { "/messaging/channel/#{r.id}" },
    "Inbox"              => ->(r) { "/projects/#{r.bucket_id}/inboxes/#{r.id}" if tool_shown?(r) },
    "InboxForward"       => ->(r) { "/projects/#{r.bucket_id}/forwards/#{r.id}" if tool_shown?(r) },
    "PlaybookChapter"    => ->(r) { "/playbook/chapters/#{r.id}" },
    "PlaybookPage"       => ->(r) { "/playbook/pages/#{r.id}" },
    # Check-ins (outil caché, décision 2026-12-04) : pas d'écran React, la v1
    # redirige vers le projet. Le lien y mène directement.
    "Questionnaire"      => ->(r) { "/projects/#{r.bucket_id}" },
    "Question"           => ->(r) { "/projects/#{r.bucket_id}" },
    "Answer"             => ->(r) { "/projects/#{r.bucket_id}" },
    # Un groupe de tâches se lit dans sa liste (la page React de la liste les montre).
    "TodoGroup"          => ->(r) { app_path(r.parent) if r.parent&.recordable_type == "Todolist" },
    # Un commentaire se lit dans le fil de ce qu'il commente : la page de l'élément, à l'ancre
    # `#comment-<id>` que le fil React sait atteindre (focus et défilement). Un élément sans
    # écran React donne nil : le commentaire garde alors sa page v1.
    "Comment"            => ->(r) { anchor_comment(app_path(r.parent), r) },
    # La fiche d'un contact est clée par l'id du contact, pas par celui de son recording
    # (rangé dans le projet HQ par commodité de stockage).
    "Contact"            => ->(r) { "/contacts/#{r.recordable_id}" if r.recordable_id },
    # Academy : les écrans React d'une session sont clés par le recording de sa liste de
    # participants (`academy_session_v2_path`). Une liste, ses catégories, ses inscrit·es et ses
    # packs s'ouvrent sur la page de la session ; un outil Formation éteint (ou masqué par le hub)
    # répond 404 côté React, d'où la garde `tool_shown?`.
    "ParticipantList"     => ->(r) { session_page(r) || participants_page(r) },
    "Participant"         => ->(r) { session_page(r) || participants_page(r) },
    "ParticipantCategory" => ->(r) { session_page(r) || participants_page(r) },
    "TrainingPack"        => ->(r) { session_page(r) || participants_page(r) }
  }.freeze

  # « Tâches » du collectif (seau `Library`, hors projet) : leurs pages React sous
  # `/tasks`. Seul le todoset de la section y répond ; un groupe et un
  # commentaire suivent leur parent par `CHEMINS`.
  COLLECTIVE_TASK_PATHS = {
    "Todo"     => ->(r) { "/tasks/todos/#{r.id}" if r.ancestor_todoset&.id == r.bucket.todoset_recording_id },
    "Todolist" => ->(r) { "/tasks/todolists/#{r.id}" if r.ancestor_todoset&.id == r.bucket.todoset_recording_id && !r.recordable.loose? },
    "Todoset"  => ->(r) { "/tasks" if r.id == r.bucket.todoset_recording_id }
  }.freeze

  # « Discussions » du collectif, même seau : leurs pages React sous `/messages`.
  COLLECTIVE_MESSAGE_PATHS = {
    "Message"      => ->(r) { "/messages/#{r.id}" },
    "MessageBoard" => ->(_) { "/messages" }
  }.freeze

  # Les dossiers de la Bibliothèque, même seau : leurs pages React sous `/library`.
  LIBRARY_PATHS = {
    "Vault"     => ->(r) { r.id == r.bucket.root_recording_id ? "/library" : "/library/folders/#{r.id}" },
    "Document"  => ->(r) { "/library/documents/#{r.id}" },
    "Upload"    => ->(r) { "/library/files/#{r.id}" },
    "CloudLink" => ->(r) { "/library/links/#{r.id}" }
  }.freeze

  # Les types à page v1 dédiée (`EverythingHelper::DEEP_LINKED_TYPES`) qui n'ont
  # PAS encore d'écran React, avec la raison. Ils gardent leur lien v1. Sans
  # cette table, « pas encore » et « oublié » seraient indiscernables : le test
  # `DeepLinksTest` exige que chaque type soit dans l'une des deux tables.
  WITHOUT_SCREEN = {
    "Concept"           => "Design (scène Concept) : hors périmètre de la v2",
    "Palette"           => "Design (palette) : hors périmètre de la v2",
    "Quote"             => "Design (devis) : hors périmètre de la v2",
    "Schedule"          => "l'agenda d'un projet n'a pas d'écran à lui : le calendrier du hub (v1) le remplace"
  }.freeze

  # La page React de la session Academy dont la liste de participants est la racine de cet élément.
  def self.session_page(recording)
    root = recording.root_recording
    return nil unless root.recordable_type == "ParticipantList" && recording.bucket.academy? && tool_shown?(recording)

    "/academy/sessions/#{root.id}"
  end

  # La page React d'un outil Participants posé sur un projet qui n'est PAS une session Academy (outil que la v2 ne
  # sait plus poser, `Tool::UNINSTALLABLE_KINDS`, mais dont les inscriptions, tarifs et packs d'avant se lisent
  # encore) : `/projects/:projet/participants/:liste`. Ni gabarit (`app_path` l'écarte) ni projet du Builder (pas de
  # page de projet), ni outil éteint ou masqué : l'écran React y répondrait 404 et la page v1 reste servie.
  def self.participants_page(recording)
    root = recording.root_recording
    project = recording.bucket
    return nil unless root.recordable_type == "ParticipantList" && project.is_a?(Project) && !project.academy? && !project.is_template? && tool_shown?(recording)

    "/projects/#{project.id}/participants/#{root.id}"
  end

  # La fiche d'un contact range ses commentaires dans un onglet (`?tab=comments`) : sans lui,
  # l'ancre viserait un onglet qui ne les montre pas.
  def self.anchor_comment(path, comment)
    return nil if path.nil? || path.include?("#")

    path = "#{path}?tab=comments" if comment.parent&.recordable_type == "Contact" && !path.include?("?")
    "#{path}#comment-#{comment.id}"
  end

  # Le chemin React (relatif à `/app`) de cet élément, ou nil.
  def self.app_path(recording)
    return nil unless recording.respond_to?(:recordable_type)
    # 2026-12 : le chat d'un projet n'a plus d'écran à lui, sa conversation est
    # un canal de la Messagerie (`/app/messaging/channel/:id`, id du recording).
    return "/messaging/channel/#{recording.id}" if recording.recordable_type == "Campfire"

    return collective_path(recording) if recording.bucket.is_a?(Library)

    build = PATHS[recording.recordable_type]
    return nil unless build && recording.bucket.is_a?(Project)
    # Un projet modèle (gabarit) n'a aucun écran React : ses pages répondraient 404. L'élément garde sa page v1.
    return nil if recording.bucket.is_template?

    build.call(recording)
  end

  # Un élément du seau `Library`, hors projet : un dossier de la Bibliothèque et son contenu, une
  # tâche ou un message du collectif. Un groupe de tâches et un commentaire suivent leur parent.
  # Ces éléments n'ont pas de page v1 (elle lit un projet) : un type oublié ici y ferait une erreur.
  def self.collective_path(recording)
    type = recording.recordable_type
    build = if %w[TodoGroup Comment].include?(type) then PATHS[type]
    elsif LibraryAccess.in_folders?(recording) then LIBRARY_PATHS[type]
    else COLLECTIVE_TASK_PATHS[type] || COLLECTIVE_MESSAGE_PATHS[type]
    end
    build&.call(recording)
  end

  # Le même, depuis la racine du site : ce que lit une redirection ou un e-mail.
  def self.app_url_path(recording)
    path = app_path(recording)
    path && "#{BASE}#{path}"
  end

  # Pour la PR et le balayage de test : type -> chemin v1 (helper de route) ->
  # modèle de chemin React, un exemple par type.
  def self.table(recordings_by_type = {})
    PATHS.keys.index_with do |type|
      {
        v1: EverythingHelper::DEEP_LINKED_TYPES[type],
        v2: recordings_by_type[type] && app_url_path(recordings_by_type[type])
      }
    end
  end

  # Ce que les liens savent d'un projet, calculé une fois par requête (mémo dans
  # `Current`, remis à zéro à chaque requête) : « Tout » et les fils d'activité
  # passent des dizaines de lignes d'un même projet par ici.
  Context = Struct.new(:todoset_id, :racines_affichees) do
    def displayed?(root_id) = racines_affichees.include?(root_id)
  end

  def self.contexte(project)
    Current.liens_v2 ||= {}
    Current.liens_v2[project.id] ||= begin
      cache = Tool.hidden_kinds_for(project.hub)
      roots = project.tools.where(enabled: true).where.not(kind: cache).pluck(:root_recording_id).compact
      Context.new(ProjectTasks.new(nil, project).todoset&.id, roots.to_set)
    end
  end

  # Le todoset est-il celui que les pages React de tâches lisent ?
  def self.readable_todoset?(todoset)
    todoset.present? && todoset.id == contexte(todoset.bucket).todoset_id
  end

  # Un élément du coffre remonte-t-il, de dossier (Vault) en dossier hors corbeille, jusqu'à la racine de
  # son outil ? La page d'un événement (parent ScheduleEntry) ou un dossier à la corbeille : non, l'écran
  # React ne le lit pas. Même règle que `RedirectsToReact#vault_recording_readable_in_react?`.
  def self.in_active_vault?(recording)
    current = recording
    ProjectVaults::MAX_DEPTH.times do
      parent = current.parent
      return true if parent.nil?
      return false if parent.recordable_type != "Vault" || parent.status == "trashed"

      current = parent
    end
    false
  end

  # L'outil de cet élément est-il affiché (activé, offert par le hub) ?
  def self.tool_shown?(recording)
    contexte(recording.bucket).displayed?(recording.root_recording.id)
  end
end
