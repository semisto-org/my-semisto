require "test_helper"

class NovaToolsTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @other = hubs(:catalunya)
    @owner = users(:one)
    @nova = User.nova
    @project = Project.create!(hub: @hub, name: "Jardin-forêt test", kind: "design", creator: @owner)
    @project.project_memberships.find_or_create_by!(user: @nova) # Nova auto-ajoutée (ISC-83)
    @project.project_memberships.find_or_create_by!(user: @owner)
    @tools = NovaTools.new(hub: @hub, project: @project, actor: @nova)
  end

  # ISC-48 — Nova ACTS: creates a todo, attributed to Nova, tracked in activity, undoable.
  test "create_todo creates a todo attributed to Nova with an activity event" do
    assert_difference -> { Recording.where(recordable_type: "Todo").count }, 1 do
      result = @tools.execute("create_todo", { "project_id" => @project.id, "title" => "Planter les framboisiers" })
      assert_match(/Tâche créée/, result)
    end
    rec = Recording.where(recordable_type: "Todo").order(:created_at).last
    assert_equal "Planter les framboisiers", rec.title
    assert_equal @nova, rec.creator
    assert_equal @project, rec.bucket
    assert_equal "active", rec.status, "stays a normal recording → undoable via trash"
    assert Event.exists?(target: rec, actor: @nova, action: "created"), "action is traced in activity"
  end

  test "create_todo can assign an existing project member by email" do
    @tools.execute("create_todo", { "project_id" => @project.id, "title" => "Arroser", "assignee_email" => @owner.email_address })
    rec = Recording.where(recordable_type: "Todo").order(:created_at).last
    assert_includes rec.recordable.assignees, @owner
  end

  # Nova cannot act on a project she does not belong to.
  test "create_todo refuses a project Nova has no access to" do
    foreign = Project.create!(hub: @hub, name: "Cercle privé", kind: "circle", creator: @owner)
    foreign.project_memberships.where(user: @nova).destroy_all # admin a retiré Nova (ISC-83)
    result = @tools.execute("create_todo", { "project_id" => foreign.id, "title" => "Nope" })
    assert_match(/n'a pas accès/, result)
    assert_equal 0, Recording.where(recordable_type: "Todo", bucket_id: foreign.id).count
  end

  # ISC-32 / ISC-40 — reads are strictly hub-scoped.
  test "search_recordings never leaks another hub's content" do
    other_project = Project.create!(hub: @other, name: "Autre hub", kind: "circle", creator: @owner)
    Recording.compose!(bucket: other_project, creator: @owner, recordable: MessageBoard.new, title: "Secret Catalunya")
    Recording.compose!(bucket: @project, creator: @owner, recordable: MessageBoard.new, title: "Secret Wallonie")

    result = @tools.execute("search_recordings", { "query" => "Secret" })
    assert_match(/Wallonie/, result)
    refute_match(/Catalunya/, result, "isolation: other hub's recording must not appear")
  end

  # ISC-33 — governed cross-hub bridge: nothing leaks unless a project opts in.
  test "network_experience only surfaces opted-in projects from OTHER hubs" do
    cat_project = Project.create!(hub: @other, name: "École Catalunya", kind: "academy", creator: @owner)
    Recording.compose!(bucket: cat_project, creator: @owner, recordable: MessageBoard.new, title: "Retour école comestible")

    # Not shared yet → nothing.
    assert_match(/Aucun retour/, @tools.execute("network_experience", { "topic" => "école" }))

    # Opt in → Nova may surface it.
    NovaSharingRule.create!(project: cat_project, shared_by: @owner)
    shared = @tools.execute("network_experience", { "topic" => "école" })
    assert_match(/Retour école comestible/, shared)
    assert_match(/Catalunya/, shared)
  end

  test "network_experience ignores opted-in projects of the SAME hub (it is a cross-hub bridge)" do
    NovaSharingRule.create!(project: @project, shared_by: @owner)
    Recording.compose!(bucket: @project, creator: @owner, recordable: MessageBoard.new, title: "Mon propre hub école")
    assert_match(/Aucun retour/, @tools.execute("network_experience", { "topic" => "école" }))
  end

  test "list_projects lists only Nova's accessible projects in the hub" do
    result = @tools.execute("list_projects", {})
    assert_match(/Jardin-forêt test/, result)
  end

  # ISC-617 — Nova LIVRE : une page rédigée dans Docs et fichiers, signée Nova,
  # traçée, annulable, avec le markdown léger converti en HTML propre.
  test "create_document creates a page attributed to Nova under the Vault" do
    result = nil
    assert_difference -> { Recording.where(recordable_type: "Document").count }, 1 do
      result = @tools.execute("create_document", {
        "project_id" => @project.id, "title" => "CGV — draft",
        "body" => "## Objet\n\nLe présent document fixe **les conditions**.\n\n- champ un\n- champ deux" })
    end
    assert_match(/Document créé/, result)

    rec = Recording.where(recordable_type: "Document").order(:created_at).last
    assert_equal "CGV — draft", rec.title
    assert_equal @nova, rec.creator
    assert_equal "Vault", rec.parent.recordable_type
    assert_equal "active", rec.status, "stays a normal recording → undoable via trash"
    assert Event.exists?(target: rec, actor: @nova, action: "created"), "action is traced in activity"

    html = rec.recordable.body.to_s
    assert_includes html, "<h2>Objet</h2>"
    assert_includes html, "<strong>les conditions</strong>"
    assert_includes html, "<li>champ un</li>"
  end

  test "create_document installs Docs et fichiers when the project lacks it" do
    @project.tools.where(kind: "vault").destroy_all
    @tools.execute("create_document", { "project_id" => @project.id, "title" => "Page", "body" => "corps" })
    assert @project.tools.exists?(kind: "vault"), "the Vault tool is installed lazily"
  end

  test "create_document refuses a project Nova has no access to" do
    foreign = Project.create!(hub: @hub, name: "Cercle privé", kind: "circle", creator: @owner)
    foreign.project_memberships.where(user: @nova).destroy_all
    result = @tools.execute("create_document", { "project_id" => foreign.id, "title" => "Nope", "body" => "x" })
    assert_match(/n'a pas accès/, result)
    assert_not Recording.where(recordable_type: "Document", bucket_id: foreign.id).exists?
  end
end
