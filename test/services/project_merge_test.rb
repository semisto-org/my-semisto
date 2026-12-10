require "test_helper"

# 2026-10-28 — fusionner un projet en double dans un autre, puis l'archiver.
# Chaque test relit l'effet EN BASE : un déplacement de données de production ne
# se prouve pas par l'absence d'erreur.
class ProjectMergeTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @admin = users(:one)
    @membre = users(:two)
    Membership.find_or_create_by!(user: @admin, hub: @hub).update!(role: "admin")
    Membership.find_or_create_by!(user: @membre, hub: @hub).update_column(:role, "member")

    @source = Project.create!(hub: @hub, name: "Administratif", kind: "circle", creator: @admin, access: "invite_only")
    @cible = Project.create!(hub: @hub, name: "Guilde administrative", kind: "circle", creator: @admin, access: "all_access")
    @source.project_memberships.find_or_create_by!(user: @admin)
    @source.project_memberships.find_or_create_by!(user: @membre)
    %w[todoset vault campfire card_table].each { |k| @source.install_tool!(kind: k, creator: @admin) }
    %w[todoset vault campfire].each { |k| @cible.install_tool!(kind: k, creator: @admin) }
  end

  test "tout le contenu passe dans la cible, outil par outil, et la source est archivée" do
    liste = compose(@source, racine(@source, "todoset"), Todolist.new, "Gestion de l'ASBL")
    tache = compose(@source, liste, Todo.new, "Dépôt des comptes")
    commentaire = compose(@source, tache, Comment.new(body: "Fait en juin"), nil)
    archivee = compose(@source, racine(@source, "todoset"), Todolist.new, "Vieille liste")
    archivee.update_columns(status: "archived")
    libre = compose(@source, racine(@source, "todoset").loose_todolist!(creator: @admin), Todo.new, "Tâche libre")
    doc = compose(@source, racine(@source, "vault"), Document.new(body: "Statuts"), "Statuts 2025")
    triage = racine(@source, "card_table").children.detect { |c| c.recordable.triage? }
    carte = compose(@source, triage, Card.new, "Adresse mail")
    feuille = Timesheet.compose_for!(project: @source, creator: @admin,
                                     sheet: Timesheet.new(user: @admin, worked_on: Date.current, hours: 2))
    ligne = CampfireLine.create!(campfire: racine(@source, "campfire").recordable, creator: @admin, body: "Salut")
    evenement = Event.create!(bucket: @source, target: doc, actor: @admin, action: "created")

    result = ProjectMerge.new(source: @source, target: @cible, actor: @admin).call

    [ liste, tache, commentaire, archivee, libre, doc, carte, feuille ].each do |rec|
      assert_equal @cible.id, rec.reload.bucket_id, "#{rec.recordable_type} « #{rec.title} » est resté dans la source"
    end
    assert_equal racine(@cible, "todoset").id, liste.parent_id
    assert_equal racine(@cible, "todoset").id, archivee.parent_id
    assert_equal racine(@cible, "todoset").loose_todolist.id, libre.parent_id
    assert_equal racine(@cible, "vault").id, doc.parent_id
    assert_equal tache.id, commentaire.parent_id

    # La cible n'avait pas de tableau : il voyage entier, racine comprise.
    table = @cible.tools.find_by(kind: "card_table")
    assert table, "le tableau de cartes n'a pas rejoint la cible"
    assert_equal @cible.id, table.root_recording.bucket_id
    assert_equal table.root_recording.id, carte.reload.parent.parent_id

    assert_equal racine(@cible, "campfire").recordable_id, ligne.reload.campfire_id
    assert_equal @cible.id, evenement.reload.bucket_id
    assert @cible.project_memberships.exists?(user: @membre)
    assert @cible.reload.time_tracking_enabled
    assert Event.exists?(bucket: @cible, target: @source, action: "project_merged")

    assert_equal "archived", @source.reload.status
    assert result.archived
    assert_empty result.leftovers
    assert_equal 2, result.moved["Todo"]
  end

  test "cible sur invitation : les membres de la source gardent leurs assignations (liste et tâche libre)" do
    @cible.update!(access: "invite_only")
    refute @cible.project_memberships.exists?(user: @membre)
    liste = compose(@source, racine(@source, "todoset"), Todolist.new, "Gestion de l'ASBL")
    tache = compose(@source, liste, Todo.new, "Dépôt des comptes")
    libre = compose(@source, racine(@source, "todoset").loose_todolist!(creator: @admin), Todo.new, "Tâche libre")
    [ tache, libre ].each { |t| t.recordable.update!(assignee_ids: [ @membre.id ]) }

    ProjectMerge.new(source: @source, target: @cible, actor: @admin).call

    assert @cible.project_memberships.exists?(user: @membre)
    [ tache, libre ].each do |t|
      assert_equal @cible.id, t.reload.bucket_id
      assert_includes t.recordable.reload.assignee_ids, @membre.id,
                      "« #{t.title} » a perdu son assigné pendant la fusion"
    end
  end

  test "dry_run rend l'inventaire et ne touche à rien" do
    liste = compose(@source, racine(@source, "todoset"), Todolist.new, "Assurances")
    compose(@source, liste, Todo.new, "Renouveler la RC")

    result = ProjectMerge.new(source: @source, target: @cible, actor: @admin).call(dry_run: true)

    assert result.dry_run
    assert_equal 1, result.moved["Todolist"]
    assert_equal @source.id, liste.reload.bucket_id
    assert_equal "active", @source.reload.status
    assert_not @cible.tools.exists?(kind: "card_table")
  end

  test "un second tableau de cartes : les colonnes système versent leurs cartes, les autres s'ajoutent" do
    @cible.install_tool!(kind: "card_table", creator: @admin)
    colonnes = racine(@source, "card_table").children.to_a
    triage = colonnes.detect { |c| c.recordable.triage? }
    en_cours = colonnes.detect { |c| c.recordable.kind == "normal" }
    carte = compose(@source, triage, Card.new, "À trier")
    compose(@source, en_cours, Card.new, "En cours")

    ProjectMerge.new(source: @source, target: @cible, actor: @admin).call

    triage_cible = racine(@cible, "card_table").children.detect { |c| c.recordable.triage? }
    assert_equal triage_cible.id, carte.reload.parent_id
    assert_equal racine(@cible, "card_table").id, en_cours.reload.parent_id
    assert_equal @cible.id, en_cours.bucket_id
  end

  test "le QG ne se fusionne pas ailleurs, et un projet ne se fusionne pas en lui-même" do
    qg = @hub.ensure_hq!(@admin)
    assert_raises(Project::HqProtege) { ProjectMerge.new(source: qg, target: @cible, actor: @admin).call }
    error = assert_raises(ProjectMerge::Error) { ProjectMerge.new(source: @cible, target: @cible, actor: @admin).call }
    assert_equal "same_project", error.message
  end

  test "l'API : geste d'admin, dry_run puis fusion" do
    compose(@source, racine(@source, "vault"), Document.new(body: "PV"), "PV de l'AG")

    post "/api/v1/projects/#{@source.id}/merge", params: { target_project_id: @cible.id }, headers: jeton(@membre)
    assert_response :forbidden

    post "/api/v1/projects/#{@source.id}/merge", params: { target_project_id: @cible.id, dry_run: true },
                                                 headers: jeton(@admin)
    assert_response :success
    assert_equal 1, json.dig("moved", "Document")
    assert_equal "active", @source.reload.status

    post "/api/v1/projects/#{@source.id}/merge", params: { target_project_id: @cible.id }, headers: jeton(@admin)
    assert_response :success
    assert_equal "archived", @source.reload.status
    assert_equal 1, @cible.recordings.where(recordable_type: "Document").count

    post "/api/v1/projects/#{@cible.id}/merge", params: { target_project_id: @source.id }, headers: jeton(@admin)
    assert_response :unprocessable_content
    assert_equal "target_not_active", json.dig("error", "code")
  end

  private

  def racine(projet, kind) = projet.tools.find_by(kind: kind).root_recording

  def compose(projet, parent, recordable, title)
    Recording.compose!(bucket: projet, creator: @admin, parent: parent, recordable: recordable, title: title)
  end

  def json = JSON.parse(response.body)

  def jeton(user)
    { "Authorization" => "Bearer #{ApiToken.create!(user: user, hub: @hub, name: "t-#{user.id}-#{SecureRandom.hex(3)}",
                                                     scopes: %w[projecto]).raw_token}" }
  end
end
