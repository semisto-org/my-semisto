require "test_helper"

# « La totale », comparée à leur écran « Everything » le 2026-08-02.
#
# Le leur propose quatre entrées : All messages, All docs & files, **All tasks**
# (« See all to-dos and cards across your projects »), All comments. Le nôtre
# groupait messages, documents, fichiers, commentaires, réponses de check-in et
# emails transférés — mais **aucune tâche**. Depuis « La totale », on ne voyait
# donc aucune to-do ni carte du hub : seulement les siennes, ailleurs, dans
# « Mes tâches ».
#
# Second défaut, celui qu'on ne voit qu'en produisant du volume : la page tirait
# les N lignes les plus récentes TOUS TYPES CONFONDUS avant de les répartir. Un
# outil bavard affamait donc les autres, en silence.
class EverythingCoverageTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
  end

  test "les tâches et les cartes du hub apparaissent dans La totale" do
    todoset = @project.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    liste = Recording.compose!(bucket: @project, creator: @user, parent: todoset,
                               recordable: Todolist.new, title: "Préparer le verger")
    Recording.compose!(bucket: @project, creator: @user, parent: liste,
                       recordable: Todo.new, title: "Commander les greffons")

    table = @project.install_tool!(kind: "card_table", name: "Tableau", creator: @user).root_recording
    # Un tableau frais arrive avec ses colonnes : on prend la première plutôt que
    # d'en inventer une (c'est le test qui doit s'aligner sur l'app).
    colonne = table.children.where(recordable_type: "CardColumn").first
    Recording.compose!(bucket: @project, creator: @user, parent: colonne,
                       recordable: Card.new, title: "Réparer la serre")

    # #772 — le contenu vit derrière le lanceur : l'écran des tâches.
    get everything_tasks_path(ancienne: 1)
    assert_response :success

    assert_match "Commander les greffons", response.body,
      "une to-do du hub doit être visible depuis « La totale »"
    assert_match "Réparer la serre", response.body,
      "leur « All tasks » couvre les to-dos ET les cartes"

    # Et chaque tâche dit DANS QUOI elle est : deux « Commander les greffons »
    # dans deux listes s'afficheraient sinon avec le même titre, le même projet,
    # le même auteur et la même date. La recherche avait déjà réglé ça.
    assert_select "[data-testid=everything-holder]" do |noeuds|
      libelles = noeuds.map { |n| n.text.strip }
      assert_includes libelles, "Préparer le verger", "la liste d'une tâche manque"
      assert_includes libelles, colonne.title, "la colonne d'une carte manque"
    end
  end

  test "un lien cloud compte comme un fichier" do
    vault = @project.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    Recording.compose!(bucket: @project, creator: @user, parent: vault,
                       recordable: CloudLink.new(url: "https://drive.example/x", service: "other"),
                       title: "Tableur de suivi des arrosages")

    get everything_files_path(ancienne: 1)
    assert_match "Tableur de suivi des arrosages", response.body,
      "leur « docs & files » couvre « links to other services »"
  end

  # LE défaut de fond (E3) : un type bavard ne doit pas en affamer un autre. Il
  # naissait d'une limite GLOBALE partagée entre les sections d'une même page.
  # #772 sépare les écrans, ce qui rend l'affamement structurellement impossible
  # — mais le banc reste, et il est même plus fort ainsi : il prouve que les
  # 400 commentaires ne coûtent rien au document, désormais sur un autre écran.
  test "un outil bavard n'affame pas les autres" do
    vault = @project.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    doc = Recording.compose!(bucket: @project, creator: @user, parent: vault,
                             recordable: Document.new, title: "Charte du verger")
    doc.update!(created_at: 2.years.ago)

    board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    message = Recording.compose!(bucket: @project, creator: @user, parent: board,
                                 recordable: Message.new, title: "Point météo")
    # Plus de commentaires que l'ancienne limite globale (50 × 7 sections).
    400.times { |i| message.comment!(creator: @user, body: "<div>Note #{i}</div>") }

    get everything_files_path(ancienne: 1)
    assert_response :success

    assert_match "Charte du verger", response.body,
      "400 commentaires récents ne doivent pas faire disparaître le seul document du hub"

    # Et le contraire est vrai aussi : les commentaires sont bien là, sur le
    # leur, jusqu'à SA propre limite. Une séparation qui perdrait l'un des deux
    # ne vaudrait rien. (On compte les lignes plutôt que de chercher un corps :
    # un commentaire n'a pas de titre, l'écran affiche donc son libellé de type.)
    get everything_comments_path(ancienne: 1)
    assert_select "[data-testid=everything-row]", EverythingController::PER_GROUP_LIMIT
  end

  # Complétude : chaque type de la spine est soit agrégé, soit exempté AVEC sa
  # raison. Une page qui s'appelle « La totale » ne peut pas omettre en silence.
  test "chaque type de la spine est agrégé, ou exempté avec sa raison" do
    non_classes = Recording.recordable_types.reject do |type|
      EverythingController::AGGREGATED_TYPES.include?(type) ||
        EverythingController::NOT_AGGREGATED.key?(type)
    end

    assert_empty non_classes,
      "types absents de « La totale » sans raison écrite : #{non_classes.join(', ')}"
  end

  # Le filet inverse : une exception posée sur un type qui EST agrégé est une
  # contradiction, et elle survivrait sans ce test.
  test "aucune exception ne contredit une section" do
    contradictions = EverythingController::NOT_AGGREGATED.keys &
                     EverythingController::AGGREGATED_TYPES

    assert_empty contradictions,
      "ces types sont à la fois agrégés et déclarés exclus : #{contradictions.join(', ')}"
  end

  test "chaque exception nomme un type réel et dit pourquoi" do
    EverythingController::NOT_AGGREGATED.each do |type, raison|
      assert_includes Recording.recordable_types, type,
        "#{type} : exception pour un type qui n'existe plus"
      assert raison.length > 20, "#{type} : « #{raison} » n'explique rien"
    end
  end

  # L'isolation reste vraie section par section, maintenant qu'il y a une requête
  # par section : c'est exactement le genre de règle qu'une réécriture perd.
  test "aucune fuite entre hubs, section par section" do
    autre = Project.create!(hub: hubs(:catalunya), name: "Cercle Cat", kind: "circle", creator: @user)
    board = autre.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    Recording.compose!(bucket: autre, creator: @user, parent: board,
                       recordable: Message.new, title: "Missatge catala")

    get everything_path(ancienne: 1)
    assert_response :success
    assert_no_match "Missatge catala", response.body
  end
end
