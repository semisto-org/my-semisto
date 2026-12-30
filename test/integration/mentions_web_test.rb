require "test_helper"

# #109 (Basecamp art. 1086) — @mention autocomplete. The Stimulus picker itself is
# client-side (Playwright, not run here), but its data contract and the publish
# path are covered: the suggestions endpoint is strictly hub-scoped, and a handle
# inserted by the picker is parsed by MentionParser into real Mentions on publish.
class MentionsWebTest < ActionDispatch::IntegrationTest
  setup do
    @wallonie  = hubs(:wallonie)
    @catalunya = hubs(:catalunya)
    @member    = users(:two) # wallonie member only

    @wal_group = Group.create!(hub: @wallonie, name: "Cercle Design")
    @wal_group.users << users(:one)

    @cat_user = User.create!(email_address: "pau@example.cat", password: "password", full_name: "Pau")
    Membership.create!(user: @cat_user, hub: @catalunya, role: "member")
    @cat_group = Group.create!(hub: @catalunya, name: "Equip Catala")
  end

  test "the suggestions endpoint requires authentication" do
    get mentions_path
    assert_redirected_to new_session_path
  end

  test "returns people and groups of the current hub, filtered by q" do
    sign_in_as @member
    get mentions_path(format: :json), params: { q: "cercle" }
    assert_response :success
    handles = response.parsed_body.map { |i| i["handle"] }
    assert_includes handles, "cercle-design"
  end

  test "each suggestion carries handle, name and avatar_url" do
    sign_in_as @member
    get mentions_path(format: :json), params: { q: "" }
    item = response.parsed_body.first
    assert_not_nil item
    %w[handle name avatar_url].each { |k| assert item.key?(k), "missing key #{k}" }
  end

  test "strict isolation: another hub's people and groups never appear" do
    sign_in_as @member # wallonie
    get mentions_path(format: :json)
    assert_response :success
    handles = response.parsed_body.map { |i| i["handle"] }
    assert_not_includes handles, @cat_group.handle
    assert_not_includes handles, @cat_user.handle
  end

  test "a handle inserted in a comment is parsed into Mentions on publish" do
    project = Project.create!(hub: @wallonie, name: "M", kind: "circle", creator: users(:one))
    board = project.install_tool!(kind: "message_board", name: "Annonces", creator: users(:one))
    message = Recording.compose!(bucket: project, creator: users(:one),
                                 parent: board.root_recording, recordable: Message.new, title: "Sujet")
    # ISC-443 — `access` vaut `invite_only` par défaut : on mentionne dans un
    # projet dont on fait partie. Ce test passait auparavant parce que le web ne
    # vérifiait pas l'accès projet, pas parce que le scénario était valide.
    project.project_memberships.create!(user: @member)
    # Pièce du projet (bug 2026-08-19) : l'expansion de @cercle-design est
    # bornée aux membres — users(:one) doit être DANS le projet pour être cité.
    project.project_memberships.create!(user: users(:one))

    sign_in_as @member
    # @cercle-design expands to its members (users(:one)); one Mention is recorded.
    assert_difference -> { Mention.count }, 1 do
      post message_comments_path(message), params: { comment: { body: "Coucou @cercle-design" } }
    end
    assert_redirected_to message_path(message)
    assert Mention.exists?(mentioned_user: users(:one))
  end

  # --- ISC-610 — le contrat HTML `lexxy-prompt-item` (source différée Lexxy) ---

  test "HTML: la pièce du hub rend personnes et groupes en lexxy-prompt-item, insertion @handle" do
    sign_in_as @member
    get mentions_path
    assert_response :success
    assert_select "lexxy-prompt-item[search*=?]", "cercle-design"
    # L'insertion est le @handle EXACT que MentionParser résout au publish.
    assert_includes response.body, "@#{@member.handle}"
    assert_includes response.body, "@cercle-design"
  end

  test "HTML: isolation stricte — rien de l'autre hub" do
    sign_in_as @member
    get mentions_path
    assert_response :success
    assert_not_includes response.body, @cat_user.handle
    assert_not_includes response.body, @cat_group.name
  end

  test "HTML: la pièce fermée d'un salon rend les membres du projet, insertion @Nom" do
    owner = users(:one)
    owner.update!(full_name: "Ondine Ott") if owner.composed_name.blank?
    project = Project.create!(hub: @wallonie, name: "Salon P", kind: "circle", creator: owner)
    project.project_memberships.create!(user: owner)
    project.project_memberships.create!(user: @member)
    campfire = project.install_tool!(kind: "campfire", name: "Chat", creator: owner).root_recording

    sign_in_as @member
    get mentions_path(campfire_id: campfire.id)
    assert_response :success
    # L'insertion chat est le @Nom que MentionScan résout — pas le handle seul.
    assert_includes response.body, "@#{owner.display_name}" # #1063 — la @mention insère le PRÉNOM
    # #798 — les GROUPES sont désormais offerts au chat, insérés par leur HANDLE
    # (ce que `MentionParser#group_users` résout). Deux vocabulaires dans le même
    # menu, parce que ce sont deux résolveurs.
    assert_includes response.body, "@cercle-design"
  end

  # #798 — un groupe dont AUCUN membre n'est dans la pièce n'est pas offert : le
  # citer ne préviendrait personne, et le proposer promettrait une audience vide.
  test "HTML: un groupe sans membre dans le salon n'est pas proposé" do
    owner = users(:one)
    project = Project.create!(hub: @wallonie, name: "Salon sans groupe", kind: "circle", creator: owner)
    project.project_memberships.create!(user: @member)
    campfire = project.install_tool!(kind: "campfire", name: "Chat", creator: owner).root_recording

    orphaned = Group.create!(hub: @wallonie, name: "Cercle Absent")

    sign_in_as @member
    get mentions_path(campfire_id: campfire.id)
    assert_response :success
    assert_not_includes response.body, "@#{orphaned.handle}"
  end

  # Et le compte annoncé est celui des JOIGNABLES, pas l'effectif du groupe :
  # « (12) » dans un salon où trois entendront serait un mensonge de neuf personnes.
  test "HTML: le compte d'un groupe proposé au chat est celui des joignables" do
    owner = users(:one)
    outside = User.create!(email_address: "hors-salon@terranova.test", full_name: "Hugo Dehors",
                          kind: "human", password: "password")
    Membership.create!(user: outside, hub: @wallonie, role: "member")

    group = Group.create!(hub: @wallonie, name: "Cercle Mixte")
    [ @member, outside ].each { |u| group.group_memberships.create!(user: u) }

    project = Project.create!(hub: @wallonie, name: "Salon compte", kind: "circle", creator: owner)
    project.project_memberships.create!(user: @member) # `dehors` n'y est PAS
    campfire = project.install_tool!(kind: "campfire", name: "Chat", creator: owner).root_recording

    sign_in_as @member
    get mentions_path(campfire_id: campfire.id)
    assert_response :success
    item = response.body[/<lexxy-prompt-item search="Cercle Mixte.*?<\/lexxy-prompt-item>/m]
    assert item, "le groupe doit être proposé — un de ses membres est dans le salon"
    assert_includes item, "(1)", "seul `@member` est joignable dans ce salon"
  end

  test "HTML: le salon d'un projet invite_only est refusé à un non-membre" do
    owner = users(:one)
    project = Project.create!(hub: @wallonie, name: "Privé", kind: "circle", creator: owner)
    project.project_memberships.create!(user: owner)
    campfire = project.install_tool!(kind: "campfire", name: "Chat", creator: owner).root_recording

    sign_in_as @member # membre du hub, PAS du projet
    get mentions_path(campfire_id: campfire.id)
    assert_response :not_found
  end

  test "HTML: la pièce fermée d'un ping rend ses participants, et refuse un non-participant" do
    other = users(:one)
    other.update!(full_name: "Ondine Ott") if other.composed_name.blank?
    conversation = PingConversation.create!(hub: @wallonie)
    [ other, @member ].each { |u| conversation.ping_participants.create!(user: u) }

    sign_in_as @member
    get mentions_path(ping_id: conversation.id)
    assert_response :success
    assert_includes response.body, "@#{other.display_name}" # #1063 — la @mention insère le PRÉNOM
    # #798 — les groupes sont offerts au ping aussi, bornés à ses PARTICIPANTS.
    assert_includes response.body, "@cercle-design"

    outside = User.create!(email_address: "dehors-ping@terranova.test", full_name: "Dora Dehors",
                          kind: "human", password: "password")
    Membership.create!(user: outside, hub: @wallonie, role: "member")
    sign_in_as outside
    get mentions_path(ping_id: conversation.id)
    assert_response :not_found
  end

  test "HTML: l'éditeur de la spine embarque le prompt de mention" do
    project = Project.create!(hub: @wallonie, name: "P", kind: "circle", creator: users(:one))
    project.project_memberships.create!(user: @member)
    todoset = project.install_tool!(kind: "todoset", name: "À faire", creator: users(:one)).root_recording
    list = Recording.compose!(bucket: project, creator: users(:one), parent: todoset,
                              recordable: Todolist.new, title: "Liste")
    todo = Recording.compose!(bucket: project, creator: users(:one), parent: list,
                              recordable: Todo.new, title: "T")

    sign_in_as @member
    get todo_path(todo, ancienne: 1)
    assert_response :success
    # La pièce du projet (bug 2026-08-19) : la source est bornée au bucket, et
    # re-filtrée par le serveur à chaque frappe (révélation à la frappe).
    assert_select "lexxy-prompt[trigger=?][src=?][remote-filtering]", "@", mentions_path(project_id: project.id)
  end

  # --- Bug 2026-08-19 — la pièce du PROJET (`?project_id=`) ---

  test "HTML: pièce projet au repos = les MEMBRES seuls (révélation à la frappe)" do
    owner = users(:one)
    project = Project.create!(hub: @wallonie, name: "Fermé", kind: "circle", creator: owner)
    [ owner, @member ].each { |u| project.project_memberships.create!(user: u) }
    outside = User.create!(email_address: "dehors-hub@terranova.test", full_name: "Dora Dehors",
                          kind: "human", password: "password")
    Membership.create!(user: outside, hub: @wallonie, role: "member")

    sign_in_as @member
    get mentions_path(project_id: project.id, filter: "")
    assert_response :success
    assert_includes response.body, "@#{owner.handle}"
    # Au repos : ni les gens hors projet, ni les groupes.
    assert_not_includes response.body, outside.handle
    assert_not_includes response.body, "cercle-design"
  end

  test "HTML: invite_only — la frappe ne révèle RIEN au-delà des membres" do
    owner = users(:one)
    project = Project.create!(hub: @wallonie, name: "Fermé2", kind: "circle", creator: owner)
    [ owner, @member ].each { |u| project.project_memberships.create!(user: u) }
    outside = User.create!(email_address: "dora-hub@terranova.test", full_name: "Dora Dehors",
                          kind: "human", password: "password")
    Membership.create!(user: outside, hub: @wallonie, role: "member")

    sign_in_as @member
    get mentions_path(project_id: project.id, filter: "dora")
    assert_response :success
    assert_not_includes response.body, outside.handle
    # Mais un groupe JOIGNABLE se révèle, borné : compte = membres du projet.
    get mentions_path(project_id: project.id, filter: "cercle")
    assert_select "lexxy-prompt-item[search*=?]", "cercle-design"
    assert_includes response.body, "(1)"
  end

  test "HTML: all_access — la frappe révèle un membre du hub hors projet, étiqueté" do
    owner = users(:one)
    project = Project.create!(hub: @wallonie, name: "Ouvert", kind: "circle", creator: owner,
                              access: "all_access")
    project.project_memberships.create!(user: owner)
    sign_in_as @member # pas membre du projet — all_access suffit pour VOIR

    # Au repos : les membres du projet seuls — pas @member, pas les groupes.
    get mentions_path(project_id: project.id, filter: "")
    assert_response :success
    assert_not_includes response.body, "@#{@member.handle}"
    assert_not_includes response.body, "cercle-design"

    # La frappe révèle : la personne hors projet (étiquetée) et le groupe.
    get mentions_path(project_id: project.id, filter: @member.handle)
    assert_includes response.body, "@#{@member.handle}"
    assert_includes response.body, "hors projet"
    get mentions_path(project_id: project.id, filter: "cercle")
    assert_includes response.body, "@cercle-design"
  end

  test "HTML: la pièce d'un projet invite_only est refusée à un non-membre" do
    owner = users(:one)
    project = Project.create!(hub: @wallonie, name: "Secret", kind: "circle", creator: owner)
    project.project_memberships.create!(user: owner)
    sign_in_as @member
    get mentions_path(project_id: project.id)
    assert_response :not_found
  end

  test "publish: citer quelqu'un HORS du projet invite_only ne crée rien" do
    owner = users(:one)
    project = Project.create!(hub: @wallonie, name: "Borne", kind: "circle", creator: owner)
    [ owner, @member ].each { |u| project.project_memberships.create!(user: u) }
    board = project.install_tool!(kind: "message_board", name: "Annonces", creator: owner)
    message = Recording.compose!(bucket: project, creator: owner,
                                 parent: board.root_recording, recordable: Message.new, title: "Sujet")
    outside = User.create!(email_address: "dehors-pub@terranova.test", full_name: "Dora Dehors",
                          kind: "human", password: "password")
    Membership.create!(user: outside, hub: @wallonie, role: "member")

    sign_in_as @member
    assert_no_difference -> { Mention.count } do
      post message_comments_path(message), params: { comment: { body: "Vu avec @#{outside.handle}" } }
    end
    # Et l'expansion d'un groupe est bornée pareil : users(:one) (membre du
    # groupe ET du projet) est cité, un groupié hors projet ne le serait pas.
    assert_difference -> { Mention.count }, 1 do
      post message_comments_path(message), params: { comment: { body: "Hep @cercle-design" } }
    end
    assert Mention.exists?(mentioned_user: users(:one))
  end
end
