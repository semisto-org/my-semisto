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

  # Une tâche n'a sa page React (`ProjectTodoPage`) que si elle vit dans le
  # todoset d'un projet : la sous-tâche d'une carte, l'action d'une rétro ou une
  # tâche hors projet y répondraient 404. La règle est celle de « Mes tâches »
  # (`MesTaches`, `in_todoset`). Une liste ordinaire de même : la liste système
  # des tâches libres n'a pas de page.
  CHEMINS = {
    "Message"            => ->(r) { "/projets/#{r.bucket_id}/messages/#{r.id}" },
    "MessageBoard"       => ->(r) { "/projets/#{r.bucket_id}/messages" },
    "Document"           => ->(r) { "/projets/#{r.bucket_id}/documents/document/#{r.id}" },
    "Upload"             => ->(r) { "/projets/#{r.bucket_id}/documents/fichier/#{r.id}" },
    "CloudLink"          => ->(r) { "/projets/#{r.bucket_id}/documents/lien/#{r.id}" },
    "Vault"              => ->(r) { "/projets/#{r.bucket_id}/documents/#{r.id}" },
    "Todo"               => ->(r) { "/projets/#{r.bucket_id}/todos/#{r.id}" if in_todoset?(r) },
    "Todolist"           => ->(r) { "/projets/#{r.bucket_id}/todolists/#{r.id}" if in_todoset?(r) && !r.recordable.loose? },
    "Todoset"            => ->(r) { "/projets/#{r.bucket_id}/taches" },
    "ScheduleEntry"      => ->(r) { "/events/#{r.id}" },
    "Retrospective"      => ->(r) { "/projets/#{r.bucket_id}/retrospectives/#{r.id}" },
    "RetrospectiveBoard" => ->(r) { "/projets/#{r.bucket_id}/retrospectives" },
    # Un post-it vit sur une étape de sa rétro : le lien ouvre cette étape.
    "RetroNote"          => ->(r) { "/projets/#{r.bucket_id}/retrospectives/#{r.parent_id}?step=#{r.recordable.step}" if r.parent&.recordable_type == "Retrospective" },
    "Inbox"              => ->(r) { "/projets/#{r.bucket_id}/inboxes/#{r.id}" },
    "InboxForward"       => ->(r) { "/projets/#{r.bucket_id}/forwards/#{r.id}" },
    "PlaybookChapter"    => ->(r) { "/playbook/chapitres/#{r.id}" },
    "PlaybookPage"       => ->(r) { "/playbook/pages/#{r.id}" },
    # Check-ins (outil caché, décision 2026-12-04) : pas d'écran React, la v1
    # redirige vers le projet. Le lien y mène directement.
    "Questionnaire"      => ->(r) { "/projets/#{r.bucket_id}" },
    "Question"           => ->(r) { "/projets/#{r.bucket_id}" }
  }.freeze

  # Les types à page v1 dédiée (`EverythingHelper::DEEP_LINKED_TYPES`) qui n'ont
  # PAS encore d'écran React, avec la raison. Ils gardent leur lien v1. Sans
  # cette table, « pas encore » et « oublié » seraient indiscernables : le test
  # `LiensProfondsTest` exige que chaque type soit dans l'une des deux tables.
  SANS_ECRAN = {
    "BuilderRequest"    => "demande du Terranova Builder : lentille Builder, hors périmètre",
    "Campfire"          => "salon : Campfire et Pings sont en cours de retrait",
    "Card"              => "tableau de cartes : écran React à venir (audit des écrans restants, n° 3)",
    "CardColumn"        => "tableau de cartes : écran React à venir (audit n° 3)",
    "CardTable"         => "tableau de cartes : écran React à venir (audit n° 3)",
    "Concept"           => "Design (scène Concept) : hors périmètre de la v2",
    "HillChartSnapshot" => "Hill Chart : écran React à venir (audit n° 4)",
    "Palette"           => "Design (palette) : hors périmètre de la v2",
    "ParticipantList"   => "Academy (liste de participants) : ses écrans React sont clés par la session, pas par le recording",
    "Quote"             => "Design (devis) : hors périmètre de la v2",
    "Schedule"          => "l'agenda d'un projet n'a pas d'écran à lui : le calendrier du hub (v1) le remplace"
  }.freeze

  # Le chemin React (relatif à `/app`) de cet élément, ou nil.
  def self.app_path(recording)
    return nil unless recording.respond_to?(:recordable_type)

    construire = CHEMINS[recording.recordable_type]
    return nil unless construire && recording.bucket.is_a?(Project)

    construire.call(recording)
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

  def self.in_todoset?(recording) = recording.bucket.is_a?(Project) && recording.ancestor_todoset.present?
end
