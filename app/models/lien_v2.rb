# Où ouvrir un élément depuis l'app web v2 : sa page React quand elle existe,
# sinon `nil`, et l'appelant garde son chemin v1. Écrit une fois, lu par
# « Tout », « Mes boosts », la porte /ouvrir (donc la Recherche, les
# notifications, « Pour toi ») et les e-mails (`EverythingHelper#everything_item_url`).
#
# Ajouter un type : une ligne dans `CHEMINS`, et la table « type -> v1 -> v2 »
# se met à jour toute seule (`LienV2.table`, balayée par
# `test/models/lien_v2_test.rb`). Un type sans écran React n'y figure pas : il
# garde sa page v1.
#
# Un chemin est relatif à la base de l'app (`/app`) : `app_path` le rend tel
# quel (c'est ce que lit React Router), `app_url_path` le préfixe pour une
# redirection ou un lien d'e-mail.
module LienV2
  BASE = "/app".freeze

  # Une tâche n'a sa page React que si elle vit dans LE todoset que les pages
  # React savent lire : celui de `TachesDuProjet#todoset` (le premier outil
  # Tâches activé et offert par le hub). La sous-tâche d'une carte, l'action
  # d'une rétro, une tâche d'un second todoset ou d'un outil éteint y
  # répondraient 404 : elles gardent leur lien v1. Une liste ordinaire de même :
  # la liste système des tâches libres n'a pas de page.
  #
  # Messages, documents, cartes et boîtes suivent la même règle côté outil : un
  # outil éteint (ou masqué par le hub) n'a pas d'onglet React, le lien retombe
  # sur la v1 (`outil_affiche?`).
  #
  # Les rétrospectives : `Retrospectives` ne cherche que dans `?board=` ou le
  # premier tableau, d'où le tableau dans le chemin.
  CHEMINS = {
    "Message"            => ->(r) { "/projets/#{r.bucket_id}/messages/#{r.id}" if outil_affiche?(r) },
    # Le tableau voulu : l'onglet Messages lit `?tableau=` (le premier sinon).
    # Un message, lui, trouve son tableau tout seul.
    "MessageBoard"       => ->(r) { "/projets/#{r.bucket_id}/messages?tableau=#{r.id}" if outil_affiche?(r) },
    "Document"           => ->(r) { "/projets/#{r.bucket_id}/documents/document/#{r.id}" if outil_affiche?(r) && dans_coffre_actif?(r) },
    "Upload"             => ->(r) { "/projets/#{r.bucket_id}/documents/fichier/#{r.id}" if outil_affiche?(r) && dans_coffre_actif?(r) },
    "CloudLink"          => ->(r) { "/projets/#{r.bucket_id}/documents/lien/#{r.id}" if outil_affiche?(r) },
    "Vault"              => ->(r) { "/projets/#{r.bucket_id}/documents/#{r.id}" if outil_affiche?(r) },
    "Todo"               => ->(r) { "/projets/#{r.bucket_id}/todos/#{r.id}" if todoset_lisible?(r.ancestor_todoset) },
    "Todolist"           => ->(r) { "/projets/#{r.bucket_id}/todolists/#{r.id}" if todoset_lisible?(r.ancestor_todoset) && !r.recordable.loose? },
    "Todoset"            => ->(r) { "/projets/#{r.bucket_id}/taches" if todoset_lisible?(r) },
    "CardTable"          => ->(r) { "/projets/#{r.bucket_id}/tableaux/#{r.id}" if outil_affiche?(r) },
    "CardColumn"         => ->(r) { "/projets/#{r.bucket_id}/colonnes/#{r.id}" if outil_affiche?(r) },
    "Card"               => ->(r) { "/projets/#{r.bucket_id}/cartes/#{r.id}" if outil_affiche?(r) },
    "ScheduleEntry"      => ->(r) { "/events/#{r.id}" },
    "Retrospective"      => ->(r) { "/projets/#{r.bucket_id}/retrospectives/#{r.id}?board=#{r.parent_id}" },
    "RetrospectiveBoard" => ->(r) { "/projets/#{r.bucket_id}/retrospectives?board=#{r.id}" },
    # Un post-it vit sur une étape de sa rétro : le lien ouvre cette étape.
    "RetroNote"          => ->(r) { "/projets/#{r.bucket_id}/retrospectives/#{r.parent_id}?#{{ board: r.parent.parent_id, step: r.recordable.step }.to_query}" if r.parent&.recordable_type == "Retrospective" },
    # La page de discussion d'un instantané du Hill Chart : il vit sous LE todoset
    # que lisent les pages React (sa racine est son parent).
    "HillChartSnapshot"  => ->(r) { "/projets/#{r.bucket_id}/taches/hill-chart/instantanes/#{r.id}" if todoset_lisible?(r.parent) },
    "Campfire"           => ->(r) { "/messagerie/canal/#{r.id}" },
    "Inbox"              => ->(r) { "/projets/#{r.bucket_id}/inboxes/#{r.id}" if outil_affiche?(r) },
    "InboxForward"       => ->(r) { "/projets/#{r.bucket_id}/forwards/#{r.id}" if outil_affiche?(r) },
    "PlaybookChapter"    => ->(r) { "/playbook/chapitres/#{r.id}" },
    "PlaybookPage"       => ->(r) { "/playbook/pages/#{r.id}" },
    # Check-ins (outil caché, décision 2026-12-04) : pas d'écran React, la v1
    # redirige vers le projet. Le lien y mène directement.
    "Questionnaire"      => ->(r) { "/projets/#{r.bucket_id}" },
    "Question"           => ->(r) { "/projets/#{r.bucket_id}" },
    "Answer"             => ->(r) { "/projets/#{r.bucket_id}" },
    # Un groupe de tâches se lit dans sa liste (la page React de la liste les montre).
    "TodoGroup"          => ->(r) { app_path(r.parent) if r.parent&.recordable_type == "Todolist" },
    # Un commentaire se lit dans le fil de ce qu'il commente : la page de l'élément, à l'ancre
    # `#comment-<id>` que le fil React sait atteindre (focus et défilement). Un élément sans
    # écran React donne nil : le commentaire garde alors sa page v1.
    "Comment"            => ->(r) { ancrer_commentaire(app_path(r.parent), r) },
    # La fiche d'un contact est clée par l'id du contact, pas par celui de son recording
    # (rangé dans le projet HQ par commodité de stockage).
    "Contact"            => ->(r) { "/contacts/#{r.recordable_id}" if r.recordable_id },
    # Academy : les écrans React d'une session sont clés par le recording de sa liste de
    # participants (`academy_session_v2_path`). Une liste, ses catégories, ses inscrit·es et ses
    # packs s'ouvrent sur la page de la session ; un outil Formation éteint (ou masqué par le hub)
    # répond 404 côté React, d'où la garde `outil_affiche?`.
    "ParticipantList"     => ->(r) { page_de_session(r) || page_de_participants(r) },
    "Participant"         => ->(r) { page_de_session(r) || page_de_participants(r) },
    "ParticipantCategory" => ->(r) { page_de_session(r) || page_de_participants(r) },
    "TrainingPack"        => ->(r) { page_de_session(r) || page_de_participants(r) }
  }.freeze

  # « Tâches » du collectif (seau `Library`, hors projet) : leurs pages React sous
  # `/tasks`. Seul le todoset de la section y répond ; un groupe et un
  # commentaire suivent leur parent par `CHEMINS`.
  CHEMINS_TACHES_DU_COLLECTIF = {
    "Todo"     => ->(r) { "/tasks/todos/#{r.id}" if r.ancestor_todoset&.id == r.bucket.todoset_recording_id },
    "Todolist" => ->(r) { "/tasks/todolists/#{r.id}" if r.ancestor_todoset&.id == r.bucket.todoset_recording_id && !r.recordable.loose? },
    "Todoset"  => ->(r) { "/tasks" if r.id == r.bucket.todoset_recording_id }
  }.freeze

  # « Discussions » du collectif, même seau : leurs pages React sous `/messages`.
  CHEMINS_MESSAGES_DU_COLLECTIF = {
    "Message"      => ->(r) { "/messages/#{r.id}" },
    "MessageBoard" => ->(_) { "/messages" }
  }.freeze

  # Les dossiers de la Bibliothèque, même seau : leurs pages React sous `/bibliotheque`.
  CHEMINS_DE_LA_BIBLIOTHEQUE = {
    "Vault"     => ->(r) { r.id == r.bucket.root_recording_id ? "/bibliotheque" : "/bibliotheque/dossiers/#{r.id}" },
    "Document"  => ->(r) { "/bibliotheque/documents/#{r.id}" },
    "Upload"    => ->(r) { "/bibliotheque/fichiers/#{r.id}" },
    "CloudLink" => ->(r) { "/bibliotheque/liens/#{r.id}" }
  }.freeze

  # Les types à page v1 dédiée (`EverythingHelper::DEEP_LINKED_TYPES`) qui n'ont
  # PAS encore d'écran React, avec la raison. Ils gardent leur lien v1. Sans
  # cette table, « pas encore » et « oublié » seraient indiscernables : le test
  # `LiensProfondsTest` exige que chaque type soit dans l'une des deux tables.
  SANS_ECRAN = {
    "Concept"           => "Design (scène Concept) : hors périmètre de la v2",
    "Palette"           => "Design (palette) : hors périmètre de la v2",
    "Quote"             => "Design (devis) : hors périmètre de la v2",
    "Schedule"          => "l'agenda d'un projet n'a pas d'écran à lui : le calendrier du hub (v1) le remplace"
  }.freeze

  # La page React de la session Academy dont la liste de participants est la racine de cet élément.
  def self.page_de_session(recording)
    racine = recording.root_recording
    return nil unless racine.recordable_type == "ParticipantList" && recording.bucket.academy? && outil_affiche?(recording)

    "/academy/sessions/#{racine.id}"
  end

  # La page React d'un outil Participants posé sur un projet qui n'est PAS une session Academy (outil que la v2 ne
  # sait plus poser, `Tool::UNINSTALLABLE_KINDS`, mais dont les inscriptions, tarifs et packs d'avant se lisent
  # encore) : `/projets/:projet/participants/:liste`. Ni gabarit (`app_path` l'écarte) ni projet du Builder (pas de
  # page de projet), ni outil éteint ou masqué : l'écran React y répondrait 404 et la page v1 reste servie.
  def self.page_de_participants(recording)
    racine = recording.root_recording
    projet = recording.bucket
    return nil unless racine.recordable_type == "ParticipantList" && projet.is_a?(Project) && !projet.academy? && !projet.is_template? && outil_affiche?(recording)

    "/projets/#{projet.id}/participants/#{racine.id}"
  end

  # La fiche d'un contact range ses commentaires dans un onglet (`?onglet=commentaires`) : sans lui,
  # l'ancre viserait un onglet qui ne les montre pas.
  def self.ancrer_commentaire(chemin, commentaire)
    return nil if chemin.nil? || chemin.include?("#")

    chemin = "#{chemin}?onglet=commentaires" if commentaire.parent&.recordable_type == "Contact" && !chemin.include?("?")
    "#{chemin}#comment-#{commentaire.id}"
  end

  # Le chemin React (relatif à `/app`) de cet élément, ou nil.
  def self.app_path(recording)
    return nil unless recording.respond_to?(:recordable_type)
    # 2026-12 : le chat d'un projet n'a plus d'écran à lui, sa conversation est
    # un canal de la Messagerie (`/app/messagerie/canal/:id`, id du recording).
    return "/messagerie/canal/#{recording.id}" if recording.recordable_type == "Campfire"

    return chemin_du_collectif(recording) if recording.bucket.is_a?(Library)

    construire = CHEMINS[recording.recordable_type]
    return nil unless construire && recording.bucket.is_a?(Project)
    # Un projet modèle (gabarit) n'a aucun écran React : ses pages répondraient 404. L'élément garde sa page v1.
    return nil if recording.bucket.is_template?

    construire.call(recording)
  end

  # Un élément du seau `Library`, hors projet : un dossier de la Bibliothèque et son contenu, une
  # tâche ou un message du collectif. Un groupe de tâches et un commentaire suivent leur parent.
  # Ces éléments n'ont pas de page v1 (elle lit un projet) : un type oublié ici y ferait une erreur.
  def self.chemin_du_collectif(recording)
    type = recording.recordable_type
    construire = if %w[TodoGroup Comment].include?(type) then CHEMINS[type]
    elsif Bibliotheque.dans_les_dossiers?(recording) then CHEMINS_DE_LA_BIBLIOTHEQUE[type]
    else CHEMINS_TACHES_DU_COLLECTIF[type] || CHEMINS_MESSAGES_DU_COLLECTIF[type]
    end
    construire&.call(recording)
  end

  # Le même, depuis la racine du site : ce que lit une redirection ou un e-mail.
  def self.app_url_path(recording)
    chemin = app_path(recording)
    chemin && "#{BASE}#{chemin}"
  end

  # Pour la PR et le balayage de test : type -> chemin v1 (helper de route) ->
  # modèle de chemin React, un exemple par type.
  def self.table(recordings_par_type = {})
    CHEMINS.keys.index_with do |type|
      {
        v1: EverythingHelper::DEEP_LINKED_TYPES[type],
        v2: recordings_par_type[type] && app_url_path(recordings_par_type[type])
      }
    end
  end

  # Ce que les liens savent d'un projet, calculé une fois par requête (mémo dans
  # `Current`, remis à zéro à chaque requête) : « Tout » et les fils d'activité
  # passent des dizaines de lignes d'un même projet par ici.
  Contexte = Struct.new(:todoset_id, :racines_affichees) do
    def affiche?(racine_id) = racines_affichees.include?(racine_id)
  end

  def self.contexte(projet)
    Current.liens_v2 ||= {}
    Current.liens_v2[projet.id] ||= begin
      cache = Tool.hidden_kinds_for(projet.hub)
      racines = projet.tools.where(enabled: true).where.not(kind: cache).pluck(:root_recording_id).compact
      Contexte.new(TachesDuProjet.new(nil, projet).todoset&.id, racines.to_set)
    end
  end

  # Le todoset est-il celui que les pages React de tâches lisent ?
  def self.todoset_lisible?(todoset)
    todoset.present? && todoset.id == contexte(todoset.bucket).todoset_id
  end

  # Un élément du coffre remonte-t-il, de dossier (Vault) en dossier hors corbeille, jusqu'à la racine de
  # son outil ? La page d'un événement (parent ScheduleEntry) ou un dossier à la corbeille : non, l'écran
  # React ne le lit pas. Même règle que `RedirigeVersReact#recording_du_coffre_lisible_en_react?`.
  def self.dans_coffre_actif?(recording)
    courant = recording
    CoffresDuProjet::PROFONDEUR_MAX.times do
      parent = courant.parent
      return true if parent.nil?
      return false if parent.recordable_type != "Vault" || parent.status == "trashed"

      courant = parent
    end
    false
  end

  # L'outil de cet élément est-il affiché (activé, offert par le hub) ?
  def self.outil_affiche?(recording)
    contexte(recording.bucket).affiche?(recording.root_recording.id)
  end
end
