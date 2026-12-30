require "test_helper"

# `LienV2` : où chaque type s'ouvre dans l'app React. Ce banc balaie la table
# (`LienV2::CHEMINS`) type par type :
# - chaque type à page v1 dédiée est soit lié à son écran React, soit déclaré
#   sans écran avec sa raison (`LienV2::SANS_ECRAN`) : « pas encore » ne se
#   confond plus avec « oublié » ;
# - chaque chemin produit tombe sur une route qui existe vraiment dans
#   `frontend/src/app/App.tsx` (un lien vers une page absente serait un 404
#   muet côté React Router) ;
# - un type sans écran, ou une tâche hors du todoset lisible, rend nil et garde sa v1.
# Ce banc est en mémoire : le contexte du projet (todoset lisible, outils
# affichés, `Current.liens_v2`) est posé à la main. Le vrai calcul, sur base, est balayé par
# `LiensProfondsTest` (second todoset, outils éteints, mémo).
class LienV2Test < ActiveSupport::TestCase
  PROJET = Project.new(id: 7, name: "Verger")
  # Une activité Academy : même identifiant, donc même contexte d'outils.
  ACTIVITE = Project.new(id: 7, name: "Greffe", kind: "academy")
  TOUS_AFFICHES = Object.new.tap { |o| def o.include?(_) = true }

  # Le mémo de requête (`Current.liens_v2`) posé à la main, comme le calcul le
  # remplirait : le todoset lisible est le n° 20, tous les outils sont affichés.
  def poser_contexte(todoset_id: 20, racines: TOUS_AFFICHES)
    Current.liens_v2 = { PROJET.id => LienV2::Contexte.new(todoset_id, racines) }
  end

  setup { poser_contexte }

  def recording(type, id:, parent: nil, recordable: nil, bucket: PROJET)
    # `recordable: nil` remettrait `recordable_type` à nil : on ne le passe qu'avec un objet.
    attributes = { id: id, bucket: bucket, recordable_type: type, parent: parent }
    attributes[:recordable] = recordable if recordable
    Recording.new(attributes)
  end

  # Un exemplaire en mémoire de chaque type de la table.
  def exemplaires
    todoset = recording("Todoset", id: 20)
    list = recording("Todolist", id: 21, parent: todoset, recordable: Todolist.new(loose: false))
    retro_table = recording("RetrospectiveBoard", id: 31)
    retro = recording("Retrospective", id: 30, parent: retro_table)
    academy_list = recording("ParticipantList", id: 90, bucket: ACTIVITE)
    message = recording("Message", id: 10)
    {
      "Message" => message,
      "MessageBoard" => recording("MessageBoard", id: 11),
      "Document" => recording("Document", id: 12),
      "Upload" => recording("Upload", id: 13),
      "CloudLink" => recording("CloudLink", id: 14),
      "Vault" => recording("Vault", id: 15),
      "Todo" => recording("Todo", id: 22, parent: list),
      "Todolist" => list,
      "Todoset" => todoset,
      "ScheduleEntry" => recording("ScheduleEntry", id: 16),
      "Retrospective" => retro,
      "RetrospectiveBoard" => retro_table,
      "RetroNote" => recording("RetroNote", id: 32, parent: retro, recordable: RetroNote.new(kind: "keep")),
      "Inbox" => recording("Inbox", id: 17),
      "InboxForward" => recording("InboxForward", id: 18),
      "PlaybookChapter" => recording("PlaybookChapter", id: 40),
      "PlaybookPage" => recording("PlaybookPage", id: 41),
      "Questionnaire" => recording("Questionnaire", id: 50),
      "Question" => recording("Question", id: 51),
      "CardTable" => recording("CardTable", id: 60),
      "CardColumn" => recording("CardColumn", id: 61, parent: recording("CardTable", id: 60)),
      "Card" => recording("Card", id: 62, parent: recording("CardColumn", id: 61)),
      "Campfire" => recording("Campfire", id: 70),
      "HillChartSnapshot" => recording("HillChartSnapshot", id: 80, parent: todoset),
      "Answer" => recording("Answer", id: 52, parent: recording("Question", id: 51)),
      "TodoGroup" => recording("TodoGroup", id: 23, parent: list),
      "Comment" => recording("Comment", id: 24, parent: message),
      "Contact" => recording("Contact", id: 25, recordable: Contact.new(id: 99)),
      "ParticipantList" => academy_list,
      "Participant" => recording("Participant", id: 91, parent: academy_list, bucket: ACTIVITE),
      "ParticipantCategory" => recording("ParticipantCategory", id: 92, parent: academy_list, bucket: ACTIVITE),
      "TrainingPack" => recording("TrainingPack", id: 93, parent: academy_list, bucket: ACTIVITE)
    }
  end

  # Les routes de l'app React, lues dans `App.tsx` : `:param` et `:param?`
  # deviennent des motifs, comme les lit React Router.
  def routes_react
    source = File.read(Rails.root.join("frontend/src/app/App.tsx"))
    source.scan(/path:\s*"([^"]+)"/).flatten.map do |path|
      reason = path.split("/").map do |segment|
        if segment.start_with?(":") && segment.end_with?("?") then "(?:/[^/]+)?"
        elsif segment.start_with?(":") then "/[^/]+"
        else "/#{Regexp.escape(segment)}"
        end
      end.join
      Regexp.new("\\A#{reason}\\z")
    end
  end

  test "la table couvre exactement les types de la table des liens profonds : écran React ou raison écrite" do
    classes = LienV2::CHEMINS.keys + LienV2::SANS_ECRAN.keys
    missing = EverythingHelper::DEEP_LINKED_TYPES.keys - classes
    assert_empty missing, "types à page v1 sans écran React ni raison : #{missing.join(', ')}. " \
                            "Ajoute-les à LienV2::CHEMINS (écran React) ou LienV2::SANS_ECRAN (raison)."
    assert_empty LienV2::CHEMINS.keys & LienV2::SANS_ECRAN.keys, "un type ne peut pas être des deux côtés"
    assert_empty classes - Recording.recordable_types, "types inconnus de Recording"
    assert(LienV2::SANS_ECRAN.values.all? { _1.to_s.length > 10 }, "chaque exception porte une raison écrite")
  end

  test "chaque type de la table a son exemplaire dans ce banc" do
    assert_equal LienV2::CHEMINS.keys.sort, exemplaires.keys.sort
  end

  test "chaque type mène à une route qui existe dans l'app React" do
    routes = routes_react
    exemplaires.each do |type, recording|
      path = LienV2.app_path(recording)
      assert path, "#{type} : pas de chemin React"
      without_query = path.split(/[?#]/).first
      assert routes.any? { _1.match?(without_query) }, "#{type} : #{path} ne correspond à aucune route de App.tsx"
      assert_equal "/app#{path}", LienV2.app_url_path(recording)
    end
  end

  test "les chemins attendus, type par type" do
    expected = {
      "Message" => "/projects/7/messages/10", "MessageBoard" => "/projects/7/messages?board=11",
      "Document" => "/projects/7/documents/document/12", "Upload" => "/projects/7/documents/file/13",
      "CloudLink" => "/projects/7/documents/link/14", "Vault" => "/projects/7/documents/15",
      "Todo" => "/projects/7/todos/22", "Todolist" => "/projects/7/todolists/21", "Todoset" => "/projects/7/tasks",
      "ScheduleEntry" => "/events/16", "Retrospective" => "/projects/7/retrospectives/30?board=31",
      "RetrospectiveBoard" => "/projects/7/retrospectives?board=31",
      "RetroNote" => "/projects/7/retrospectives/30?board=31&step=kiss",
      "Inbox" => "/projects/7/inboxes/17", "InboxForward" => "/projects/7/forwards/18",
      "PlaybookChapter" => "/playbook/chapters/40", "PlaybookPage" => "/playbook/pages/41",
      "Questionnaire" => "/projects/7", "Question" => "/projects/7",
      "CardTable" => "/projects/7/card-tables/60", "CardColumn" => "/projects/7/columns/61",
      "Card" => "/projects/7/cards/62", "Campfire" => "/messaging/channel/70",
      "HillChartSnapshot" => "/projects/7/tasks/hill-chart/snapshots/80",
      "Answer" => "/projects/7", "TodoGroup" => "/projects/7/todolists/21",
      "Comment" => "/projects/7/messages/10#comment-24", "Contact" => "/contacts/99",
      "ParticipantList" => "/academy/sessions/90", "Participant" => "/academy/sessions/90",
      "ParticipantCategory" => "/academy/sessions/90", "TrainingPack" => "/academy/sessions/90"
    }
    exemplaires.each { |type, recording| assert_equal expected.fetch(type), LienV2.app_path(recording), type }
  end

  test "un type sans écran React garde sa v1 : nil" do
    LienV2::SANS_ECRAN.each_key do |type|
      assert_nil LienV2.app_path(recording(type, id: 99)), type
    end
  end

  test "un commentaire s'ouvre dans le fil de ce qu'il commente ; sans écran React pour la cible : v1" do
    without_screen = recording("Palette", id: 97)
    assert_nil LienV2.app_path(recording("Comment", id: 98, parent: without_screen))
    already_anchor = recording("Comment", id: 99, parent: recording("Comment", id: 24, parent: recording("Message", id: 10)))
    assert_nil LienV2.app_path(already_anchor), "une ancre n'en porte pas une seconde"
  end

  test "un commentaire de fiche de contact ouvre l'onglet Commentaires, à son ancre" do
    record = recording("Contact", id: 25, recordable: Contact.new(id: 99))
    assert_equal "/contacts/99?tab=comments#comment-26", LienV2.app_path(recording("Comment", id: 26, parent: record))
  end

  test "Academy : la page de session suit l'outil Formation ; un outil éteint garde la v1" do
    list = recording("ParticipantList", id: 90, bucket: ACTIVITE)
    assert_equal "/academy/sessions/90", LienV2.app_path(list)
    poser_contexte(racines: Set.new)
    assert_nil LienV2.app_path(list), "outil éteint"
  end

  test "un outil Participants d'un projet ordinaire a son écran React : la liste (et ses inscriptions y mènent)" do
    list = recording("ParticipantList", id: 90)
    assert_equal "/projects/7/participants/90", LienV2.app_path(list)
    registration = recording("Participant", id: 91, parent: list)
    # Un élément de l'outil s'ouvre sur sa liste ; la fiche a son adresse propre.
    assert_equal "/projects/7/participants/90", LienV2.app_path(registration)
  end

  test "un outil Participants éteint ou d'un gabarit garde sa page v1" do
    list = recording("ParticipantList", id: 90)
    poser_contexte(racines: Set.new)
    assert_nil LienV2.app_path(list), "outil éteint"
    poser_contexte
    assert_nil LienV2.app_path(recording("ParticipantList", id: 90, bucket: Project.new(id: 7, name: "Gabarit", is_template: true)))
  end

  test "un groupe de tâches hors d'une liste : v1" do
    assert_nil LienV2.app_path(recording("TodoGroup", id: 23, parent: recording("Card", id: 5)))
  end

  test "une tâche hors todoset, une liste système : pas de page React" do
    assert_nil LienV2.app_path(recording("Todo", id: 22, parent: recording("Card", id: 5)))
    free = recording("Todolist", id: 21, parent: recording("Todoset", id: 20), recordable: Todolist.new(loose: true))
    assert_nil LienV2.app_path(free)
  end

  test "une tâche d'un autre todoset que le lisible, ou sans todoset lisible : v1" do
    poser_contexte(todoset_id: 99)
    exemplaires.slice("Todo", "Todolist", "Todoset", "HillChartSnapshot").each { |type, r| assert_nil LienV2.app_path(r), type }
    poser_contexte(todoset_id: nil)
    exemplaires.slice("Todo", "Todolist", "Todoset", "HillChartSnapshot").each { |type, r| assert_nil LienV2.app_path(r), type }
  end

  test "un outil éteint : messages, documents, cartes, boîtes gardent leur v1" do
    poser_contexte(racines: Set.new)
    %w[Message MessageBoard Document Upload CloudLink Vault CardTable CardColumn Card Inbox InboxForward].each do |type|
      assert_nil LienV2.app_path(exemplaires.fetch(type)), type
    end
    assert LienV2.app_path(exemplaires.fetch("ScheduleEntry")), "l'agenda n'est pas concerné"
  end

  test "un document sous un événement ou dans un dossier à la corbeille garde sa v1 (l'écran React répondrait 404)" do
    event = recording("ScheduleEntry", id: 16)
    page = recording("Document", id: 90, parent: event)
    assert_nil LienV2.app_path(page), "la page d'un événement n'est sous aucun coffre"

    folder = recording("Vault", id: 91)
    folder.status = "trashed"
    in_folder = recording("Document", id: 92, parent: folder)
    assert_nil LienV2.app_path(in_folder), "dans un dossier à la corbeille"

    folder.status = "active"
    assert_equal "/projects/7/documents/document/92", LienV2.app_path(in_folder)
  end

  test "un fichier glissé dans un document, ou dans un dossier à la corbeille, garde sa v1 (l'écran React répondrait 404)" do
    document = recording("Document", id: 93)
    record = recording("Upload", id: 94, parent: document)
    assert_nil LienV2.app_path(record), "une pièce d'un document n'est sous aucun coffre"

    folder = recording("Vault", id: 95)
    folder.status = "trashed"
    in_folder = recording("Upload", id: 96, parent: folder)
    assert_nil LienV2.app_path(in_folder), "dans un dossier à la corbeille"

    folder.status = "active"
    assert_equal "/projects/7/documents/file/96", LienV2.app_path(in_folder)
  end

  test "un élément dont le bucket n'est pas un projet n'a pas de lien React" do
    r = Recording.new(id: 10, recordable_type: "Message")
    assert_nil LienV2.app_path(r)
  end
end
