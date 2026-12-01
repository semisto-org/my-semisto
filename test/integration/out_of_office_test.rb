require "test_helper"

# #823 — « Out of Office » : une absence DATÉE et VISIBLE des autres.
#
# Il y avait le silence (Shhh) et les heures calmes ; les deux disent « ne me
# dérange pas maintenant » et ne se lisent que de l'intérieur. Rien ne disait
# « je suis en congé jusqu'au 12 » aux coéquipiers — l'information qui vaut le
# plus dans un collectif où chacun est là deux jours par semaine.
class OutOfOfficeTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)

    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    [ @user, @autre ].each { |u| @project.project_memberships.find_or_create_by!(user: u) }
    @set = @project.install_tool!(kind: "todoset", name: "To-dos", creator: @user).root_recording
    @liste = Recording.compose!(bucket: @project, creator: @user, parent: @set, recordable: Todolist.new, title: "Sprint")
  end

  # ── AC 1 : déclarer son absence ─────────────────────────────────────────
  test "déclarer une absence depuis les préférences" do
    patch away_account_path, params: { user: { away_from: Date.current, away_until: Date.current + 5,
                                               away_message: "En congé, de retour le 1er." } }
    assert_redirected_to preferences_account_path

    @user.reload
    assert_equal Date.current, @user.away_from
    assert @user.away?
    assert_equal Date.current + 6, @user.away_return_on, "on annonce le RETOUR, pas la fin"
  end

  test "« Je suis de retour » efface l'absence" do
    @user.update!(away_from: Date.current, away_until: Date.current + 5, away_message: "…")

    patch away_account_path(clear: 1)
    @user.reload
    assert_nil @user.away_from
    assert_nil @user.away_until
    assert_nil @user.away_message
    assert_not @user.away?
  end

  test "une absence qui finit avant de commencer est refusée" do
    patch away_account_path, params: { user: { away_from: Date.current, away_until: Date.current - 1 } }
    assert_response :unprocessable_entity
    assert_nil @user.reload.away_from
  end

  test "une seule borne ne fait pas une absence" do
    patch away_account_path, params: { user: { away_from: Date.current, away_until: "" } }
    assert_response :unprocessable_entity
  end

  test "l'écran des préférences porte le formulaire et rappelle l'absence en cours" do
    get preferences_account_path
    assert_select "[data-testid=account-away-from]"
    assert_select "[data-testid=account-away-current]", 0

    @user.update!(away_from: Date.current, away_until: Date.current + 3)
    get preferences_account_path
    assert_select "[data-testid=account-away-current]"
    assert_select "[data-testid=account-away-clear]"
  end

  # ── AC 2 : le badge, pendant la période et pas avant ─────────────────────
  test "le badge apparaît sur l'avatar pendant la période, et pas en dehors" do
    @autre.update!(full_name: "Louis Berger", away_from: Date.current + 3, away_until: Date.current + 6)

    get project_path(@project)
    assert_response :success
    assert_select "[data-testid=avatar-away-badge]", 0, "une absence à venir n'est pas une absence"

    @autre.update!(away_from: Date.current - 1, away_until: Date.current + 1)
    get project_path(@project)
    assert_select "[data-testid=avatar-away-badge]", { minimum: 1 }
    assert_match "de retour le", response.body

    @autre.update!(away_from: Date.current - 5, away_until: Date.current - 1)
    get project_path(@project)
    assert_select "[data-testid=avatar-away-badge]", 0, "une absence terminée non plus"
  end

  test "les bornes sont incluses des deux côtés" do
    @autre.update!(away_from: Date.current, away_until: Date.current)
    assert @autre.away?, "« du 26 au 26 » est une absence d'un jour, pas rien"
  end

  # ── AC 3 : l'avertissement doux à l'assignation ──────────────────────────
  test "assigner à une personne absente avertit sans bloquer" do
    @autre.update!(full_name: "Louis Berger", away_from: Date.current, away_until: Date.current + 4)

    post todolist_todos_path(@liste), params: { todo: { title: "Tailler les fruitiers", assignee_ids: [ @autre.id ] } }

    tache = Recording.where(recordable_type: "Todo").order(:created_at, :id).last
    assert_equal [ @autre.id ], tache.recordable.assignee_ids, "la tâche est assignée QUAND MÊME"
    assert_match "Louis", flash[:alert].to_s # #1063 — un avertissement d'interface nomme par le prénom
    assert_match "de retour le", flash[:alert].to_s
    assert_equal I18n.t("flash.todos.added"), flash[:notice], "le succès se dit aussi"
  end

  test "assigner à une personne présente n'avertit de rien" do
    post todolist_todos_path(@liste), params: { todo: { title: "Tailler les fruitiers", assignee_ids: [ @autre.id ] } }
    assert_nil flash[:alert]
  end

  test "réassigner une tâche existante à une personne absente avertit aussi" do
    @autre.update!(full_name: "Louis Berger", away_from: Date.current, away_until: Date.current + 4)
    tache = Recording.compose!(bucket: @project, creator: @user, parent: @liste,
                               recordable: Todo.new, title: "Commander les greffons")

    patch todo_path(tache), params: { todo: { assignee_ids: [ @autre.id ] } }
    assert_match "Louis", flash[:alert].to_s # #1063 — un avertissement d'interface nomme par le prénom
  end

  # Le défaut trouvé à la relecture : l'édition en ligne d'une tâche répond par
  # un turbo_stream qui remplace UNE ligne — il n'y a pas d'écran pour afficher
  # un flash. Un `flash[:alert]` persistant posé là ne s'afficherait pas
  # maintenant : il ressortirait à la navigation SUIVANTE, sur un écran sans
  # rapport (« Louis Berger est absent » au milieu de la compta). L'avertissement
  # ne se pose donc que si la réponse REDIRIGE.
  test "l'édition en ligne n'abandonne pas un avertissement pour l'écran suivant" do
    @autre.update!(full_name: "Louis Berger", away_from: Date.current, away_until: Date.current + 4)
    tache = Recording.compose!(bucket: @project, creator: @user, parent: @liste,
                               recordable: Todo.new, title: "Commander les greffons")

    patch todo_path(tache), params: { contexte: "todoset", todo: { assignee_ids: [ @autre.id ] } },
          headers: { "Turbo-Frame" => "todo_line_#{tache.id}" }
    assert_response :success
    assert_equal [ @autre.id ], tache.recordable.reload.assignee_ids, "la tâche est bien assignée"
    assert_nil flash[:alert], "aucun flash ne doit rester en réserve"

    # Et l'écran suivant est propre.
    get todoset_path(@liste.ancestor_todoset)
    assert_no_match(/Louis/, flash[:alert].to_s)
  end

  # ── AC 4 : les notifications de l'absent·e sont INCHANGÉES ───────────────
  test "l'absence ne coupe aucune notification — écart assumé avec Basecamp" do
    @autre.update!(away_from: Date.current, away_until: Date.current + 4)
    board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    message = Recording.compose!(bucket: @project, creator: @user, parent: board,
                                 recordable: Message.new, title: "Sujet")

    assert_difference -> { Notification.where(recipient: @autre).count }, 1 do
      message.comment!(creator: @user, body: "<div>@two coucou</div>", mentioned: [ @autre ])
    end
  end
end
