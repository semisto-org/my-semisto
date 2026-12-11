require "test_helper"

# « Vastly improved search plus live filtering on most main screens » —
# basecamp.com/5. Le champ « Filtrer… » agit AU FIL DE LA FRAPPE : le formulaire,
# temporisé 300 ms par `live-search`, re-rend un turbo-frame qui porte les
# résultats de l'écran ; le champ vit HORS du frame, donc il garde le focus et le
# caret pendant que la liste se réduit. L'URL suit en `replace` — l'état reste
# partageable et rechargeable sans une entrée d'historique par lettre.
#
# Ce banc vérifie, écran par écran, que le trio est complet : le formulaire
# vivant qui nomme le frame, le frame `target="_top"` (sans quoi il avalerait la
# navigation de tout ce qu'il contient), et les résultats DANS le frame — un
# filtre vivant qui re-rendrait une région où les résultats ne vivent pas serait
# un théâtre. Le comportement de filtrage lui-même (accents, composition avec le
# tri…) reste couvert par les bancs de chaque écran.
class LiveFilteringTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Verger du haut", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
  end

  # Le trio du filtre vivant. `param:` nomme le champ (le tableau parle `filter`,
  # tous les autres `q`) ; `testid:` le champ quand il en porte un.
  def assert_filtre_vivant(frame:, champ:)
    assert_select "form[data-controller~=live-search][data-turbo-action=replace][data-turbo-frame=?]", frame, 1,
      "le formulaire doit viser le frame des résultats, débouncé par live-search"
    assert_select "#{champ}[data-action=?]", "input->live-search#search", 1,
      "le champ doit soumettre à la frappe, pas à Entrée seulement"
    assert_select "turbo-frame##{frame}[target=_top]", 1,
      "le frame doit exister et laisser passer la navigation de son contenu"
  end

  def frame_html(frame) = css_select("turbo-frame##{frame}").first.to_html

  test "To-dos : la frappe re-rend le frame des listes, qui porte les résultats" do
    todoset = @project.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    liste = Recording.compose!(bucket: @project, creator: @user, parent: todoset,
                               recordable: Todolist.new, title: "Chantier")
    Recording.compose!(bucket: @project, creator: @user, parent: liste, recordable: Todo.new, title: "Étaler le paillage")
    Recording.compose!(bucket: @project, creator: @user, parent: liste, recordable: Todo.new, title: "Commander les greffons")

    get todoset_path(todoset, q: "paillage", ancienne: 1)
    assert_response :success
    assert_filtre_vivant frame: "todoset-resultats", champ: "[data-testid=todoset-filter]"
    assert_match "Étaler le paillage", frame_html("todoset-resultats")
    assert_no_match(/Commander les greffons/, frame_html("todoset-resultats"))
  end

  test "Docs et fichiers : le frame porte la liste filtrée du coffre" do
    vault = @project.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    [ "Plan de plantation", "Devis clôture" ].each do |titre|
      rec = Recording.compose!(bucket: @project, creator: @user, parent: vault,
                               recordable: Document.new, title: titre)
      rec.recordable.update!(body: "<div>texte</div>")
    end

    get vault_path(vault, q: "plantation", ancienne: 1)
    assert_response :success
    assert_filtre_vivant frame: "coffre-resultats", champ: "[data-testid=vault-filter-q]"
    assert_match "Plan de plantation", frame_html("coffre-resultats")
    assert_no_match(/Devis clôture/, frame_html("coffre-resultats"))
  end

  test "Activité : le frame porte le fil groupé par jour" do
    board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    post message_board_messages_path(board), params: { message: { title: "Réunion lundi", body: "<div>RDV</div>" } }
    post message_board_messages_path(board), params: { message: { title: "Point météo", body: "<div>sec</div>" } }

    get activity_feed_path(q: "réunion")
    assert_response :success
    assert_filtre_vivant frame: "activite-resultats", champ: "[data-testid=activity-text-filter]"
    assert_match "Réunion lundi", frame_html("activite-resultats")
    assert_no_match(/Point météo/, frame_html("activite-resultats"))
  end

  test "Mes tâches : le frame embrasse « À suivre » ET les groupes, sur les deux onglets" do
    todoset = @project.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    liste = Recording.compose!(bucket: @project, creator: @user, parent: todoset,
                               recordable: Todolist.new, title: "Chantier")
    recording = Recording.compose!(bucket: @project, creator: @user, parent: liste,
                                   recordable: Todo.new, title: "Poser la clôture")
    Current.set(user: @user) { recording.recordable.assignees << @user }

    get my_tasks_path(ancienne: 1, q: "cloture")
    assert_response :success
    assert_filtre_vivant frame: "mes-taches-resultats", champ: "[data-testid=my-tasks-filter]"
    # « À suivre » vit DANS le frame : la laisser dehors la figerait à la frappe.
    assert_select "turbo-frame#mes-taches-resultats [data-testid=up-next]", 1
    assert_match "Poser la clôture", frame_html("mes-taches-resultats")

    # L'onglet « Ce que j'ai confié » rend le MÊME frame : le partial des onglets
    # n'en nomme qu'un, chaque page rend le sien.
    get my_assigned_tasks_path(ancienne: 1)
    assert_response :success
    assert_filtre_vivant frame: "mes-taches-resultats", champ: "[data-testid=my-tasks-filter]"
  end

  test "Message Board : le frame embrasse les épinglés et la liste" do
    board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    post message_board_messages_path(board), params: { message: { title: "Compte-rendu", body: "<div>notes</div>" } }
    post message_board_messages_path(board), params: { message: { title: "Point météo", body: "<div>sec</div>" } }
    epingle = Recording.where(recordable_type: "Message").order(:created_at).first
    epingle.recordable.update!(pinned_at: Time.current)

    get message_board_path(board, ancienne: 1, q: "compte")
    assert_response :success
    assert_filtre_vivant frame: "messages-resultats", champ: "[data-testid=mb-filter]"
    # L'épinglé filtré vit DANS le frame — « filtrer, c'est filtrer tout l'écran ».
    assert_select "turbo-frame#messages-resultats [data-testid=mb-pinned-section]", 1
    assert_no_match(/Point météo/, frame_html("messages-resultats"))
  end

  test "Card Table : le frame porte tout le tableau, et le param reste `filter`" do
    table = @project.install_tool!(kind: "card_table", name: "Tableau", creator: @user).root_recording
    triage = table.children.where(recordable_type: "CardColumn").order(:position).first
    post card_column_cards_path(triage), params: { card: { title: "Réparer la serre" } }
    post card_column_cards_path(triage), params: { card: { title: "Semer les courges" } }

    get card_table_path(table, filter: "serre", ancienne: 1)
    assert_response :success
    assert_filtre_vivant frame: "tableau-resultats", champ: "input[name=filter]"
    # Le tableau SURLIGNE le terme (<mark> autour de « serre ») : on vérifie le
    # début du titre, que le surlignage ne coupe pas.
    assert_match "Réparer la", frame_html("tableau-resultats")
    assert_no_match(/Semer les courges/, frame_html("tableau-resultats"))
    # La modale d'ajout vit HORS du frame : la frappe ne la referme pas.
    assert_select "turbo-frame#tableau-resultats turbo-frame#card_modal", 0
    assert_select "turbo-frame#card_modal", 1
  end

  # Turbo demande le frame avec l'en-tête `Turbo-Frame` : la page doit répondre
  # 200 avec le frame dedans (Turbo en extrait le contenu). Un écran suffit à le
  # prouver — le rendu est le même gabarit plein pour tous.
  test "une requête de frame reçoit le frame, prêt à être extrait" do
    todoset = @project.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    liste = Recording.compose!(bucket: @project, creator: @user, parent: todoset,
                               recordable: Todolist.new, title: "Chantier")
    Recording.compose!(bucket: @project, creator: @user, parent: liste, recordable: Todo.new, title: "Étaler le paillage")

    get todoset_path(todoset, q: "paillage"), headers: { "Turbo-Frame" => "todoset-resultats" }
    assert_response :success
    assert_select "turbo-frame#todoset-resultats", 1
    assert_match "Étaler le paillage", frame_html("todoset-resultats")
  end
end
