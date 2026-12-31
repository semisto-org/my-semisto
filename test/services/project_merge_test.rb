require "test_helper"

# 2026-10-28 — fusionner un projet en double dans un autre, puis l'archiver.
# Chaque test relit l'effet EN BASE : un déplacement de données de production ne
# se prouve pas par l'absence d'erreur.
class ProjectMergeTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @admin = users(:one)
    @member = users(:two)
    Membership.find_or_create_by!(user: @admin, hub: @hub).update!(role: "admin")
    Membership.find_or_create_by!(user: @member, hub: @hub).update_column(:role, "member")

    @source = Project.create!(hub: @hub, name: "Administratif", kind: "circle", creator: @admin, access: "invite_only")
    @target = Project.create!(hub: @hub, name: "Guilde administrative", kind: "circle", creator: @admin, access: "all_access")
    @source.project_memberships.find_or_create_by!(user: @admin)
    @source.project_memberships.find_or_create_by!(user: @member)
    %w[todoset vault campfire card_table].each { |k| @source.install_tool!(kind: k, creator: @admin) }
    %w[todoset vault campfire].each { |k| @target.install_tool!(kind: k, creator: @admin) }
  end

  test "tout le contenu passe dans la cible, outil par outil, et la source est archivée" do
    list = compose(@source, racine(@source, "todoset"), Todolist.new, "Gestion de l'ASBL")
    task = compose(@source, list, Todo.new, "Dépôt des comptes")
    comment = compose(@source, task, Comment.new(body: "Fait en juin"), nil)
    archived = compose(@source, racine(@source, "todoset"), Todolist.new, "Vieille liste")
    archived.update_columns(status: "archived")
    free = compose(@source, racine(@source, "todoset").loose_todolist!(creator: @admin), Todo.new, "Tâche libre")
    doc = compose(@source, racine(@source, "vault"), Document.new(body: "Statuts"), "Statuts 2025")
    triage = racine(@source, "card_table").children.detect { |c| c.recordable.triage? }
    card = compose(@source, triage, Card.new, "Adresse mail")
    sheet = Timesheet.compose_for!(project: @source, creator: @admin,
                                     sheet: Timesheet.new(user: @admin, worked_on: Date.current, hours: 2))
    row = CampfireLine.create!(campfire: racine(@source, "campfire").recordable, creator: @admin, body: "Salut")
    event = Event.create!(bucket: @source, target: doc, actor: @admin, action: "created")

    result = ProjectMerge.new(source: @source, target: @target, actor: @admin).call

    [ list, task, comment, archived, free, doc, card, sheet ].each do |rec|
      assert_equal @target.id, rec.reload.bucket_id, "#{rec.recordable_type} « #{rec.title} » est resté dans la source"
    end
    assert_equal racine(@target, "todoset").id, list.parent_id
    assert_equal racine(@target, "todoset").id, archived.parent_id
    assert_equal racine(@target, "todoset").loose_todolist.id, free.parent_id
    assert_equal racine(@target, "vault").id, doc.parent_id
    assert_equal task.id, comment.parent_id

    # La cible n'avait pas de tableau : il voyage entier, racine comprise.
    table = @target.tools.find_by(kind: "card_table")
    assert table, "le tableau de cartes n'a pas rejoint la cible"
    assert_equal @target.id, table.root_recording.bucket_id
    assert_equal table.root_recording.id, card.reload.parent.parent_id

    assert_equal racine(@target, "campfire").recordable_id, row.reload.campfire_id
    assert_equal @target.id, event.reload.bucket_id
    assert @target.project_memberships.exists?(user: @member)
    assert @target.reload.time_tracking_enabled
    assert Event.exists?(bucket: @target, target: @source, action: "project_merged")

    assert_equal "archived", @source.reload.status
    assert result.archived
    assert_empty result.leftovers
    assert_equal 2, result.moved["Todo"]
  end

  test "cible sur invitation : les membres de la source gardent leurs assignations (liste et tâche libre)" do
    @target.update!(access: "invite_only")
    refute @target.project_memberships.exists?(user: @member)
    list = compose(@source, racine(@source, "todoset"), Todolist.new, "Gestion de l'ASBL")
    task = compose(@source, list, Todo.new, "Dépôt des comptes")
    free = compose(@source, racine(@source, "todoset").loose_todolist!(creator: @admin), Todo.new, "Tâche libre")
    [ task, free ].each { |t| t.recordable.update!(assignee_ids: [ @member.id ]) }

    ProjectMerge.new(source: @source, target: @target, actor: @admin).call

    assert @target.project_memberships.exists?(user: @member)
    [ task, free ].each do |t|
      assert_equal @target.id, t.reload.bucket_id
      assert_includes t.recordable.reload.assignee_ids, @member.id,
                      "« #{t.title} » a perdu son assigné pendant la fusion"
    end
  end

  test "dry_run rend l'inventaire et ne touche à rien" do
    list = compose(@source, racine(@source, "todoset"), Todolist.new, "Assurances")
    compose(@source, list, Todo.new, "Renouveler la RC")

    result = ProjectMerge.new(source: @source, target: @target, actor: @admin).call(dry_run: true)

    assert result.dry_run
    assert_equal 1, result.moved["Todolist"]
    assert_equal @source.id, list.reload.bucket_id
    assert_equal "active", @source.reload.status
    assert_not @target.tools.exists?(kind: "card_table")
  end

  test "un second tableau de cartes : les colonnes système versent leurs cartes, les autres s'ajoutent" do
    @target.install_tool!(kind: "card_table", creator: @admin)
    columns = racine(@source, "card_table").children.to_a
    triage = columns.detect { |c| c.recordable.triage? }
    in_progress = columns.detect { |c| c.recordable.kind == "normal" }
    card = compose(@source, triage, Card.new, "À trier")
    compose(@source, in_progress, Card.new, "En cours")

    ProjectMerge.new(source: @source, target: @target, actor: @admin).call

    triage_target = racine(@target, "card_table").children.detect { |c| c.recordable.triage? }
    assert_equal triage_target.id, card.reload.parent_id
    assert_equal racine(@target, "card_table").id, in_progress.reload.parent_id
    assert_equal @target.id, in_progress.bucket_id
  end

  test "le QG ne se fusionne pas ailleurs, et un projet ne se fusionne pas en lui-même" do
    qg = @hub.ensure_hq!(@admin)
    assert_raises(Project::ProtectedHq) { ProjectMerge.new(source: qg, target: @target, actor: @admin).call }
    error = assert_raises(ProjectMerge::Error) { ProjectMerge.new(source: @target, target: @target, actor: @admin).call }
    assert_equal "same_project", error.message
  end

  test "l'API : geste d'admin, dry_run puis fusion" do
    compose(@source, racine(@source, "vault"), Document.new(body: "PV"), "PV de l'AG")

    post "/api/v1/projects/#{@source.id}/merge", params: { target_project_id: @target.id }, headers: jeton(@member)
    assert_response :forbidden

    post "/api/v1/projects/#{@source.id}/merge", params: { target_project_id: @target.id, dry_run: true },
                                                 headers: jeton(@admin)
    assert_response :success
    assert_equal 1, json.dig("moved", "Document")
    assert_equal "active", @source.reload.status

    post "/api/v1/projects/#{@source.id}/merge", params: { target_project_id: @target.id }, headers: jeton(@admin)
    assert_response :success
    assert_equal "archived", @source.reload.status
    assert_equal 1, @target.recordings.where(recordable_type: "Document").count

    post "/api/v1/projects/#{@target.id}/merge", params: { target_project_id: @source.id }, headers: jeton(@admin)
    assert_response :unprocessable_content
    assert_equal "target_not_active", json.dig("error", "code")
  end

  private

  def racine(project, kind) = project.tools.find_by(kind: kind).root_recording

  def compose(project, parent, recordable, title)
    Recording.compose!(bucket: project, creator: @admin, parent: parent, recordable: recordable, title: title)
  end

  def json = JSON.parse(response.body)

  def jeton(user)
    { "Authorization" => "Bearer #{ApiToken.create!(user: user, hub: @hub, name: "t-#{user.id}-#{SecureRandom.hex(3)}",
                                                     scopes: %w[projecto]).raw_token}" }
  end
end
