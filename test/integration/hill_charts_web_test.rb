require "test_helper"

# Server-side coverage of the Hill Charts feature (ISC-135→145). The drag/visual
# interactions are verified separately by Michael via Playwright (night/day
# protocol). Here we prove every server behaviour each ISC depends on.
class HillChartsWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Jardin Dupont", kind: "design", creator: @user)
    @project.project_memberships.create!(user: @user)
    @set = @project.install_tool!(kind: "todoset", name: "To-dos", creator: @user).root_recording
    @list = Recording.compose!(bucket: @project, creator: @user, parent: @set, recordable: Todolist.new, title: "Conception")
  end

  # L'historique est une section de la page React de la colline (`RedirectionReact`,
  # `Colline.test.tsx` : « Historique de la progression », « Copier le lien ») ; sa page v1 reste
  # servie pour une session Academy, dont les écrans React sont clés par la session.
  def todoset_academy
    session = session_academy!(hub: @hub, user: @user)
    set = session.install_tool!(kind: "todoset", name: "To-dos", creator: @user).root_recording
    liste = Recording.compose!(bucket: session, creator: @user, parent: set, recordable: Todolist.new, title: "Conception")
    [ session, set, liste ]
  end

  # #8 — chaque entrée d'historique porte un ••• (Discuter + Copier le lien).
  test "l'historique du hill chart expose un ••• par entrée" do
    session, set, liste = todoset_academy
    snapshot = Recording.compose!(bucket: session, creator: @user, parent: set,
                                  recordable: HillChartSnapshot.new(positions: { liste.id.to_s => 40 }),
                                  title: "Point d'étape")
    get hill_chart_history_path(set)
    assert_response :success
    assert_select "[data-testid=hill-history-entry]" do
      assert_select "[data-testid=overflow-trigger]"
      assert_select "[data-testid=overflow-panel] [data-testid=hill-copy-link]"
      assert_select "[data-testid=overflow-panel] a[href=?]", hill_chart_snapshot_path(snapshot)
    end
  end

  # ISC-136 — chart hidden until at least one list is tracked.
  test "the hill chart is hidden when no list is tracked" do
    get todoset_path(@set, ancienne: 1)
    assert_response :success
    assert_no_match "data-testid=\"hill-chart\"", response.body
    assert_match "Suivre sur le Hill Chart", response.body
  end

  # ISC-135/136/138 — tracking a list plots it; a stable colour + start position is set.
  test "tracking a list plots it on the hill chart with a colour" do
    assert_no_difference -> { HillChartSnapshot.count } do
      post track_on_hill_todolist_path(@list)
    end
    @list.recordable.reload
    assert @list.recordable.tracked_on_hill?
    assert_equal Todolist::HILL_START, @list.recordable.hill_position
    assert @list.recordable.hill_color.present?

    get todoset_path(@set, ancienne: 1)
    assert_match "data-testid=\"hill-chart\"", response.body
    assert_match "Conception", response.body
  end

  # ISC-138 — distinct lists get distinct colours.
  test "two tracked lists receive distinct colours" do
    other = Recording.compose!(bucket: @project, creator: @user, parent: @set, recordable: Todolist.new, title: "Mise en œuvre")
    post track_on_hill_todolist_path(@list)
    post track_on_hill_todolist_path(other)
    refute_equal @list.recordable.reload.hill_color, other.recordable.reload.hill_color
  end

  # ISC-137 — les libellés de versant, rendus tels quels.
  #
  # #877 — CE TEST A CHANGÉ DE VALEURS, à dessein. « Montée » et « Descente »
  # décrivaient le DESSIN de la colline ; Michael a tranché le 2026-08-24 pour
  # des libellés qui décrivent le TRAVAIL, ce qui est le propos de l'outil.
  # Le test garde la règle nouvelle plutôt que de disparaître : sans lui, rien
  # n'empêcherait une passe future de revenir au vocabulaire du dessin.
  test "the hill renders the FR slope labels" do
    post track_on_hill_todolist_path(@list)
    get todoset_path(@set, ancienne: 1)
    assert_match I18n.t("ui.hill_figuring"), response.body
    assert_match I18n.t("ui.hill_making"), response.body
    refute_match(/Montée|Descente/, response.body,
      "les anciens libellés décrivaient le dessin, pas le travail")
  end

  # ISC-136 — untracking removes the list; chart hides again at zero.
  test "untracking the last list hides the chart" do
    post track_on_hill_todolist_path(@list)
    delete untrack_on_hill_todolist_path(@list)
    refute @list.recordable.reload.tracked_on_hill?
    get todoset_path(@set, ancienne: 1)
    assert_no_match "data-testid=\"hill-chart\"", response.body
  end

  # ISC-139/140 — the update composer carries the pill, note placeholder,
  # the three notify options and the Save/Cancel actions.
  test "the update composer renders the drag pill, note, notify options and actions" do
    post track_on_hill_todolist_path(@list)
    get hill_chart_composer_path(@set, ancienne: 1)
    assert_response :success
    assert_match "Glisse chaque point pour ajuster sa position", response.body
    assert_match "qui a bougé", response.body
    assert_match "Notifier", response.body
    assert_match "Les personnes que je choisis", response.body
    assert_match "Personne", response.body
    assert_match "Enregistrer cette mise à jour", response.body
    assert_match "Annuler", response.body
  end

  # ISC-141 — an update persists positions and creates one timestamped snapshot.
  test "saving an update moves the dot and records a snapshot" do
    post track_on_hill_todolist_path(@list)
    assert_difference -> { HillChartSnapshot.count }, 1 do
      post hill_chart_updates_path(@set), params: { positions: { @list.id.to_s => "72" }, note: "Bien avancé", notify: "asked" }
    end
    assert_equal 72, @list.recordable.reload.hill_position
    snapshot = @set.children.where(recordable_type: "HillChartSnapshot").last
    assert_equal 72, snapshot.recordable.positions[@list.id.to_s]
    assert_equal "Bien avancé", snapshot.recordable.note.to_plain_text

    get todoset_path(@set, ancienne: 1)
    assert_match "Mis à jour", response.body
    assert_match "historique", response.body
  end

  # ISC-141 — the inline pager appears once there is more than one snapshot.
  test "the pager appears with more than one snapshot" do
    post track_on_hill_todolist_path(@list)
    post hill_chart_updates_path(@set), params: { positions: { @list.id.to_s => "30" }, notify: "none" }
    post hill_chart_updates_path(@set), params: { positions: { @list.id.to_s => "60" }, notify: "none" }
    get todoset_path(@set, ancienne: 1)
    assert_match "1/2", response.body
    # Par le DOM et par `~=`, pas par une chaîne brute : `data-controller` porte
    # une LISTE de mots, et un second contrôleur posé sur ce nœud ferait mentir
    # un `assert_match` sur du texte (#1190/#1198).
    assert_select "[data-controller~=hill-pager]"
  end

  # ISC-142 — the history page groups dated entries with a Discuss link.
  test "the history page lists snapshots with a Discuss link" do
    _session, set, liste = todoset_academy
    post track_on_hill_todolist_path(liste)
    post hill_chart_updates_path(set), params: { positions: { liste.id.to_s => "40" }, note: "Étape", notify: "none" }
    get hill_chart_history_path(set)
    assert_response :success
    assert_match "Historique du Hill Chart", response.body
    assert_match "Mettre à jour le Hill Chart", response.body
    assert_match "Discuter", response.body
    assert_match "data-testid=\"hill-history-entry\"", response.body
  end

  # ISC-142/145 — "Discuss" comments live on the snapshot via the shared spine.
  test "discussing a snapshot adds a comment on its recording" do
    post track_on_hill_todolist_path(@list)
    post hill_chart_updates_path(@set), params: { positions: { @list.id.to_s => "50" }, notify: "none" }
    snapshot = @set.children.where(recordable_type: "HillChartSnapshot").last

    assert_difference -> { snapshot.comments.count }, 1 do
      post hill_chart_snapshot_comments_path(snapshot), params: { comment: { body: "<div>On en parle</div>" } }
    end
    # La page de discussion est celle de React : la v1 y redirige, le commentaire est sur le fil.
    follow_redirect!
    assert_redirected_to "/app/projets/#{@project.id}/taches/hill-chart/instantanes/#{snapshot.id}"
    assert_includes snapshot.comments.map { _1.recordable.body.to_plain_text }, "On en parle"
  end

  # ISC-140/145 — "Only the people who asked" notifies the snapshot/todoset subscribers.
  test "an update notifies the people subscribed to the todoset" do
    teammate = users(:two)
    @project.project_memberships.create!(user: teammate)
    @set.subscribe!(teammate)
    post track_on_hill_todolist_path(@list)
    assert_difference -> { Notification.where(recipient: teammate, kind: "hill_chart").count }, 1 do
      post hill_chart_updates_path(@set), params: { positions: { @list.id.to_s => "55" }, notify: "asked" }
    end
  end

  # ISC-140 — "Everyone I select" notifies only the chosen members.
  test "a selected-notify update only notifies chosen members" do
    teammate = users(:two)
    @project.project_memberships.create!(user: teammate)
    post track_on_hill_todolist_path(@list)
    assert_difference -> { Notification.where(recipient: teammate, kind: "hill_chart").count }, 1 do
      post hill_chart_updates_path(@set), params: { positions: { @list.id.to_s => "20" }, notify: "selected", notify_user_ids: [ teammate.id ] }
    end
  end

  # ISC-140 — "No one" notifies nobody.
  test "a no-one-notify update notifies nobody" do
    teammate = users(:two)
    @project.project_memberships.create!(user: teammate)
    @set.subscribe!(teammate)
    post track_on_hill_todolist_path(@list)
    assert_no_difference -> { Notification.where(kind: "hill_chart").count } do
      post hill_chart_updates_path(@set), params: { positions: { @list.id.to_s => "20" }, notify: "none" }
    end
  end

  # ISC-144 — hub isolation: a snapshot in another hub is invisible here.
  test "hub isolation prevents reading a snapshot from another hub" do
    other_hub = hubs(:catalunya)
    other_project = Project.create!(hub: other_hub, name: "Autre", kind: "circle", creator: @user)
    other_set = other_project.install_tool!(kind: "todoset", creator: @user).root_recording
    snapshot = Recording.compose!(bucket: other_project, creator: @user, parent: other_set, recordable: HillChartSnapshot.new(positions: {}))
    get hill_chart_snapshot_path(snapshot)
    assert_response :not_found
  end
end
