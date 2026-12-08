require "test_helper"

# `LienV2` : où chaque type s'ouvre dans l'app React. Ce banc balaie la table
# (`LienV2::CHEMINS`) type par type :
# - chaque type à page v1 dédiée est soit lié à son écran React, soit déclaré
#   sans écran avec sa raison (`LienV2::SANS_ECRAN`) : « pas encore » ne se
#   confond plus avec « oublié » ;
# - chaque chemin produit tombe sur une route qui existe vraiment dans
#   `frontend/src/app/App.tsx` (un lien vers une page absente serait un 404
#   muet côté React Router) ;
# - un type sans écran, ou une tâche hors todoset, rend nil et garde sa v1.
class LienV2Test < ActiveSupport::TestCase
  PROJET = Project.new(id: 7, name: "Verger")

  def recording(type, id:, parent: nil, recordable: nil)
    # `recordable: nil` remettrait `recordable_type` à nil : on ne le passe qu'avec un objet.
    attributs = { id: id, bucket: PROJET, recordable_type: type, parent: parent }
    attributs[:recordable] = recordable if recordable
    Recording.new(attributs)
  end

  # Un exemplaire en mémoire de chaque type de la table.
  def exemplaires
    todoset = recording("Todoset", id: 20)
    liste = recording("Todolist", id: 21, parent: todoset, recordable: Todolist.new(loose: false))
    retro = recording("Retrospective", id: 30)
    {
      "Message" => recording("Message", id: 10),
      "MessageBoard" => recording("MessageBoard", id: 11),
      "Document" => recording("Document", id: 12),
      "Upload" => recording("Upload", id: 13),
      "CloudLink" => recording("CloudLink", id: 14),
      "Vault" => recording("Vault", id: 15),
      "Todo" => recording("Todo", id: 22, parent: liste),
      "Todolist" => liste,
      "Todoset" => todoset,
      "ScheduleEntry" => recording("ScheduleEntry", id: 16),
      "Retrospective" => retro,
      "RetrospectiveBoard" => recording("RetrospectiveBoard", id: 31),
      "RetroNote" => recording("RetroNote", id: 32, parent: retro, recordable: RetroNote.new(kind: "keep")),
      "Inbox" => recording("Inbox", id: 17),
      "InboxForward" => recording("InboxForward", id: 18),
      "PlaybookChapter" => recording("PlaybookChapter", id: 40),
      "PlaybookPage" => recording("PlaybookPage", id: 41),
      "Questionnaire" => recording("Questionnaire", id: 50),
      "Question" => recording("Question", id: 51),
      "CardTable" => recording("CardTable", id: 60),
      "CardColumn" => recording("CardColumn", id: 61, parent: recording("CardTable", id: 60)),
      "Card" => recording("Card", id: 62, parent: recording("CardColumn", id: 61))
    }
  end

  # Les routes de l'app React, lues dans `App.tsx` : `:param` et `:param?`
  # deviennent des motifs, comme les lit React Router.
  def routes_react
    source = File.read(Rails.root.join("frontend/src/app/App.tsx"))
    source.scan(/path:\s*"([^"]+)"/).flatten.map do |chemin|
      motif = chemin.split("/").map do |segment|
        if segment.start_with?(":") && segment.end_with?("?") then "(?:/[^/]+)?"
        elsif segment.start_with?(":") then "/[^/]+"
        else "/#{Regexp.escape(segment)}"
        end
      end.join
      Regexp.new("\\A#{motif}\\z")
    end
  end

  test "la table couvre exactement les types de la table des liens profonds : écran React ou raison écrite" do
    classes = LienV2::CHEMINS.keys + LienV2::SANS_ECRAN.keys
    manquants = EverythingHelper::DEEP_LINKED_TYPES.keys - classes
    assert_empty manquants, "types à page v1 sans écran React ni raison : #{manquants.join(', ')}. " \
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
      chemin = LienV2.app_path(recording)
      assert chemin, "#{type} : pas de chemin React"
      sans_requete = chemin.split("?").first
      assert routes.any? { _1.match?(sans_requete) }, "#{type} : #{chemin} ne correspond à aucune route de App.tsx"
      assert_equal "/app#{chemin}", LienV2.app_url_path(recording)
    end
  end

  test "les chemins attendus, type par type" do
    attendus = {
      "Message" => "/projets/7/messages/10", "MessageBoard" => "/projets/7/messages",
      "Document" => "/projets/7/documents/document/12", "Upload" => "/projets/7/documents/fichier/13",
      "CloudLink" => "/projets/7/documents/lien/14", "Vault" => "/projets/7/documents/15",
      "Todo" => "/projets/7/todos/22", "Todolist" => "/projets/7/todolists/21", "Todoset" => "/projets/7/taches",
      "ScheduleEntry" => "/events/16", "Retrospective" => "/projets/7/retrospectives/30",
      "RetrospectiveBoard" => "/projets/7/retrospectives",
      "RetroNote" => "/projets/7/retrospectives/30?step=kiss",
      "Inbox" => "/projets/7/inboxes/17", "InboxForward" => "/projets/7/forwards/18",
      "PlaybookChapter" => "/playbook/chapitres/40", "PlaybookPage" => "/playbook/pages/41",
      "Questionnaire" => "/projets/7", "Question" => "/projets/7",
      "CardTable" => "/projets/7/tableaux/60", "CardColumn" => "/projets/7/colonnes/61",
      "Card" => "/projets/7/cartes/62"
    }
    exemplaires.each { |type, recording| assert_equal attendus.fetch(type), LienV2.app_path(recording), type }
  end

  test "un type sans écran React garde sa v1 : nil" do
    LienV2::SANS_ECRAN.each_key do |type|
      assert_nil LienV2.app_path(recording(type, id: 99)), type
    end
  end

  test "une tâche hors todoset, une liste système : pas de page React" do
    assert_nil LienV2.app_path(recording("Todo", id: 22, parent: recording("Card", id: 5)))
    libre = recording("Todolist", id: 21, parent: recording("Todoset", id: 20), recordable: Todolist.new(loose: true))
    assert_nil LienV2.app_path(libre)
  end

  test "un élément dont le bucket n'est pas un projet n'a pas de lien React" do
    r = Recording.new(id: 10, recordable_type: "Message")
    assert_nil LienV2.app_path(r)
  end
end
