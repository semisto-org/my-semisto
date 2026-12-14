require "test_helper"
require Rails.root.join("db/migrate/20261203120100_add_role_to_project_memberships")

# C0 (v2 access model, decisions of 2026-11-30): the projects level of a hub
# membership (« Ses projets » / « Tous les projets ») and the role of a project
# membership (« Admin du projet » / « Membre »).
#
# What is held here:
#   • the migration takes nothing from anyone: rows written the way they were
#     before C0 (without the new columns) read and write exactly the projects
#     the pre-C0 rules gave them;
#   • « Ses projets » narrows reading to the projects one can write, and only
#     that; « Tous les projets » is today's reading;
#   • « Membre » keeps the content and loses the settings;
#   • only hub admins change either level, and only inside their hub.
class AccessModelTest < ActionDispatch::IntegrationTest
  BASE = "/api/v1/my/hub/reglages".freeze
  SAME_ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @admin = users(:one)
    @member = users(:two)
    @hub = hubs(:wallonie)
    @other_hub = hubs(:catalunya)
    @membership = memberships(:two_wallonie)
  end

  def json = JSON.parse(response.body)

  def project!(name, hub: @hub, access: "invite_only", kind: "circle")
    Project.create!(hub: hub, name: name, kind: kind, creator: @admin, access: access)
  end

  def person!(first_name, hub: @hub, role: "member")
    user = User.create!(email_address: "#{first_name.downcase}@exemple.org", first_name: first_name, last_name: "Exemple", password: "secret-secret-1")
    hub.memberships.create!(user: user, role: role)
    user
  end

  def sign_in_admin!
    sign_in_as @admin
    post switch_hub_path(@hub)
  end

  # The rules as they were before C0, written out: reading opened every live
  # non-template project of the hub except academy ones (#1170), plus what one
  # can write; writing was hub admin, all_access, or a project membership.
  def pre_c0_writable(user, hub)
    live = hub.projects.where.not(status: "trashed")
    return live.pluck(:id).sort if Membership.exists?(user: user, hub: hub, role: "admin")

    live.where("access = 'all_access' OR id IN (?)", ProjectMembership.where(user: user).select(:project_id)).pluck(:id).sort
  end

  def pre_c0_readable(user, hub)
    live = hub.projects.where.not(status: "trashed").where(is_template: false)
    (live.where.not(kind: "academy").pluck(:id) + (live.pluck(:id) & pre_c0_writable(user, hub))).uniq.sort
  end

  test "the backfill preserves access: every user reads, writes and manages the same projects as before" do
    open_project = project!("Mare Exemple", access: "all_access")
    closed = project!("Haie Exemple")
    academy = project!("Session Exemple", kind: "academy")
    archived = project!("Verger Exemple")
    archived.update!(status: "archived")
    trashed = project!("Jardin Exemple")
    elsewhere = project!("Projet Ailleurs", hub: @other_hub)
    lea = person!("Lea")
    bruno = person!("Bruno")
    @other_hub.memberships.create!(user: bruno, role: "member")

    # Project memberships written as before C0: the role column does not exist
    # yet. The migration is played down, the rows written, then played up: the
    # backfill under test is the real one.
    role_migration = AddRoleToProjectMemberships.new
    ActiveRecord::Migration.suppress_messages { role_migration.migrate(:down) }
    ProjectMembership.reset_column_information
    now = Time.current
    ProjectMembership.insert_all([
      { project_id: closed.id, user_id: lea.id, created_at: now, updated_at: now },
      { project_id: academy.id, user_id: bruno.id, created_at: now, updated_at: now },
      { project_id: elsewhere.id, user_id: bruno.id, created_at: now, updated_at: now },
      { project_id: trashed.id, user_id: lea.id, created_at: now, updated_at: now }
    ])
    ActiveRecord::Migration.suppress_messages { role_migration.migrate(:up) }
    ProjectMembership.reset_column_information
    trashed.trash!
    # Hub memberships written as before C0: no projects_access in the insert.
    carla = User.create!(email_address: "carla@exemple.org", first_name: "Carla", last_name: "Exemple", password: "secret-secret-1")
    Membership.insert_all([ { user_id: carla.id, hub_id: @hub.id, role: "member", created_at: now, updated_at: now } ])

    assert_equal [ "all" ], Membership.distinct.pluck(:projects_access), "every existing membership keeps « Tous les projets »"
    assert_equal [ "admin" ], ProjectMembership.distinct.pluck(:role), "every existing project membership keeps the settings"

    users = [ @admin, @member, lea, bruno, carla ]
    [ @hub, @other_hub ].each do |hub|
      users.each do |user|
        next unless Membership.exists?(user: user, hub: hub)

        assert_equal pre_c0_readable(user, hub), Project.readable_in_hub(user, hub).pluck(:id).sort, "#{user.first_name} reads the same in #{hub.name}"
        assert_equal pre_c0_writable(user, hub), Project.accessible_to(user, hub).pluck(:id).sort, "#{user.first_name} writes the same in #{hub.name}"
        # Every hub admin and every existing project member keeps the settings.
        # The one narrowing, chosen in review (#122): a writer of an all_access
        # project who never belonged to it does not get them.
        hub.projects.where.not(status: "trashed").find_each do |project|
          before = Membership.exists?(user: user, hub: hub, role: "admin") || project.project_memberships.exists?(user: user)
          assert_equal before, project.manageable_by?(user), "#{user.first_name} manages #{project.name}"
        end
      end
    end
    assert_includes Project.readable_in_hub(carla, @hub), open_project
    assert_includes Project.readable_in_hub(carla, @hub), archived
  end

  test "« Ses projets » reads only what one can write; « Tous les projets » is today's reading; hub isolation holds" do
    open_project = project!("Mare Exemple", access: "all_access")
    mine = project!("Haie Exemple")
    theirs = project!("Verger Exemple")
    academy = project!("Session Exemple", kind: "academy")
    elsewhere = project!("Projet Ailleurs", hub: @other_hub, access: "all_access")
    mine.project_memberships.create!(user: @member)

    all_level = Project.readable_in_hub(@member, @hub)
    assert_includes all_level, theirs
    assert_not_includes all_level, academy

    @membership.update!(projects_access: "own")
    own_level = Project.readable_in_hub(@member, @hub)
    assert_includes own_level, mine
    assert_includes own_level, open_project
    assert_not_includes own_level, theirs
    assert_not_includes own_level, academy
    assert_not_includes own_level, elsewhere
    assert_not_includes Project.openable_by(@member, @hub), theirs
    assert_equal [ mine.id, open_project.id ].sort, Project.accessible_to(@member, @hub).pluck(:id).sort, "writing does not move"

    sign_in_as @member
    post switch_hub_path(@hub)
    get "/api/v1/projects/#{theirs.id}"
    assert_response :not_found
    get "/api/v1/projects/#{mine.id}"
    assert_response :success
    get "/api/v1/projects/#{elsewhere.id}"
    assert_response :not_found

    # « Ses projets » in one hub does not narrow another hub.
    @other_hub.memberships.create!(user: @member, role: "member")
    assert_includes Project.readable_in_hub(@member, @other_hub), elsewhere

    # A hub admin set to « Ses projets » still reads everything (they can write it all).
    memberships(:one_wallonie).update!(projects_access: "own")
    assert_includes Project.readable_in_hub(@admin, @hub), theirs
  end

  test "« Membre » of a project writes its content but not its settings; « Admin du projet » and hub admins do" do
    project = project!("Haie Exemple")
    lea = person!("Lea")
    project.project_memberships.create!(user: lea, role: "admin")
    pm = project.project_memberships.create!(user: @member, role: "member")
    open_project = project!("Mare Exemple", access: "all_access")

    assert project.writable_by?(@member)
    assert_not project.manageable_by?(@member)
    assert project.manageable_by?(lea)
    assert project.manageable_by?(@admin)
    assert open_project.writable_by?(@member)
    assert_not open_project.manageable_by?(@member), "writing an all_access project without belonging to it gives no settings"

    sign_in_as @member
    post switch_hub_path(@hub)
    patch "/api/v1/projects/#{project.id}", params: { name: "Renommé" }, headers: SAME_ORIGIN
    assert_response :forbidden
    assert_equal "project_admins_only", json.dig("error", "code")
    patch project_path(project), params: { project: { name: "Renommé" } }
    assert_redirected_to project_path(project)
    assert_equal "Haie Exemple", project.reload.name

    pm.update!(role: "admin")
    patch "/api/v1/projects/#{project.id}", params: { name: "Renommé" }, headers: SAME_ORIGIN
    assert_response :success
    assert_equal "Renommé", project.reload.name
  end

  test "hub admins set the projects level; members get 403; another hub's membership is a 404" do
    sign_in_admin!
    patch "#{BASE}/personnes/#{@membership.id}/projects_access", params: { projects_access: "own" }, headers: SAME_ORIGIN
    assert_response :success
    assert_equal "own", json.dig("personne", "projects_access")
    assert_equal "own", @membership.reload.projects_access

    patch "#{BASE}/personnes/#{@membership.id}/projects_access", params: { projects_access: "everything" }, headers: SAME_ORIGIN
    assert_response :unprocessable_content
    assert_equal "unknown_projects_access", json.dig("error", "code")

    patch "#{BASE}/personnes/#{memberships(:one_catalunya).id}/projects_access", params: { projects_access: "own" }, headers: SAME_ORIGIN
    assert_response :not_found
    assert_equal "all", memberships(:one_catalunya).reload.projects_access

    get "#{BASE}/personnes"
    row = json["hub_reglages_personnes"]["personnes"].find { |p| p["membership_id"] == @membership.id }
    assert_equal "own", row["projects_access"]

    sign_in_as @member
    post switch_hub_path(@hub)
    patch "#{BASE}/personnes/#{@membership.id}/projects_access", params: { projects_access: "all" }, headers: SAME_ORIGIN
    assert_response :forbidden
    assert_equal "own", @membership.reload.projects_access
  end

  test "hub admins set a project role on any project of the hub; the last human admin stays; isolation holds" do
    project = project!("Haie Exemple")
    lea = person!("Lea")
    project.project_memberships.create!(user: lea, role: "admin")
    project.project_memberships.create!(user: @member)
    elsewhere = project!("Projet Ailleurs", hub: @other_hub)
    elsewhere.project_memberships.create!(user: @admin)
    outsider = person!("Nina")

    sign_in_admin!
    assert_not project.project_memberships.exists?(user: @admin), "a hub admin manages a project they are not a member of"
    patch "#{BASE}/projets/#{project.id}/members/#{@member.id}/role", params: { role: "member" }, headers: SAME_ORIGIN
    assert_response :success
    assert_equal "member", project.project_memberships.find_by(user: @member).role
    row = json["projet"]["membres"].find { |m| m["id"] == @member.id }
    assert_equal "member", row["role"]

    # Lea is now the only human admin: Nova (member of every project) does not count.
    patch "#{BASE}/projets/#{project.id}/members/#{lea.id}/role", params: { role: "member" }, headers: SAME_ORIGIN
    assert_response :unprocessable_content
    assert_equal "last_project_admin", json.dig("error", "code")
    assert_equal [ I18n.t("project_memberships.last_admin") ], json.dig("error", "messages"), "the model's sentence, without the attribute name"
    assert_equal "admin", project.project_memberships.find_by(user: lea).role

    patch "#{BASE}/projets/#{project.id}/members/#{@member.id}/role", params: { role: "owner" }, headers: SAME_ORIGIN
    assert_response :unprocessable_content
    assert_equal "unknown_role", json.dig("error", "code")

    patch "#{BASE}/projets/#{project.id}/members/#{outsider.id}/role", params: { role: "member" }, headers: SAME_ORIGIN
    assert_response :not_found

    patch "#{BASE}/projets/#{elsewhere.id}/members/#{@admin.id}/role", params: { role: "member" }, headers: SAME_ORIGIN
    assert_response :not_found
    assert_equal "admin", elsewhere.project_memberships.find_by(user: @admin).role

    get "#{BASE}/projets"
    listed = (json["hub_reglages_projets"]["ouverts"] + json["hub_reglages_projets"]["invitation"]).find { |p| p["id"] == project.id }
    assert_equal({ lea.id => "admin", @member.id => "member" }, listed["membres"].to_h { |m| [ m["id"], m["role"] ] }.slice(lea.id, @member.id))

    sign_in_as @member
    post switch_hub_path(@hub)
    patch "#{BASE}/projets/#{project.id}/members/#{@member.id}/role", params: { role: "admin" }, headers: SAME_ORIGIN
    assert_response :forbidden
  end

  test "the database refuses any other value" do
    assert_raises(ActiveRecord::StatementInvalid) { @membership.update_column(:projects_access, "some") }
  end

  # ── #122 review (B1, B2) ────────────────────────────────────────────────

  test "a new membership is « Membre » unless a hub admin or a project admin adds it; the creator's row is admin at birth" do
    project = project!("Haie Exemple")
    lea = person!("Lea")
    nina = person!("Nina")
    tom = person!("Tom")

    creator_row = Current.set(user: nil) { project.project_memberships.create!(user: @admin) }
    assert creator_row.admin?, "the creator's own row is admin at the project's birth, whoever writes it"
    assert_equal "member", Current.set(user: nil) { project.project_memberships.create!(user: lea) }.role, "no actor: member"
    assert_equal "member", Current.set(user: lea) { project.project_memberships.create!(user: nina) }.role, "a « Membre » hands out « Membre »"
    assert_equal "admin", Current.set(user: @admin) { project.project_memberships.create!(user: tom) }.role, "a hub admin hands out admin"
    project.project_memberships.find_by(user: lea).update!(role: "admin")
    other = person!("Olga")
    assert_equal "admin", Current.set(user: lea) { project.project_memberships.create!(user: other) }.role, "a project admin hands out admin"
    assert_equal "member", Current.set(user: @admin) { project.project_memberships.create!(user: person!("Paul"), role: "member") }.role, "an explicit role is kept"
  end

  # #122 re-review: being the creator gives admin only at the project's birth.
  test "a creator demoted to « Membre » stays one: rejoining, adding someone, settings" do
    project = Current.set(user: @member) do
      p = Project.create!(hub: @hub, name: "Verger Exemple", kind: "circle", creator: @member, access: "all_access")
      p.project_memberships.create!(user: @member)
      p
    end
    assert project.project_memberships.find_by(user: @member).admin?, "the creator is admin at birth"
    lea = person!("Lea")
    Current.set(user: @admin) { project.project_memberships.create!(user: lea) }
    project.project_memberships.find_by(user: @member).update!(role: "member")

    sign_in_as @member
    post switch_hub_path(@hub)
    nina = person!("Nina")
    post "/api/v1/projects/#{project.id}/people", params: { user_id: nina.id }, headers: SAME_ORIGIN
    assert_equal "member", project.project_memberships.find_by(user: nina).role, "a demoted creator hands out « Membre »"

    delete project_project_membership_path(project, @member)
    assert_not project.project_memberships.exists?(user: @member)
    post "/api/v1/projects/#{project.id}/people", params: { user_id: @member.id }, headers: SAME_ORIGIN
    assert_equal "member", project.project_memberships.find_by(user: @member).role, "rejoining keeps « Membre »"
    patch "/api/v1/projects/#{project.id}", params: { name: "Renommé" }, headers: SAME_ORIGIN
    assert_response :forbidden
    assert_equal "project_admins_only", json.dig("error", "code")
    assert_equal "Verger Exemple", project.reload.name

    # The settings menu of a « Membre » has no empty block of toggles.
    get project_path(project, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=project-settings-menu] [data-testid=overflow-panel] div.py-1" do |blocks|
      blocks.each { |b| assert b.children.any? { |c| c.element? }, "an empty menu block is rendered" }
    end
  end

  # #122 re-review: a group brings « Membre », whoever links it (the link does
  # not store who made it).
  test "a linked group brings « Membre » rows, linked by a hub admin or by a job" do
    project = project!("Bosquet Exemple")
    Current.set(user: @admin) { project.project_memberships.create!(user: @admin) }
    lea = person!("Lea")
    nina = person!("Nina")
    group = @hub.groups.create!(name: "Équipe Exemple")
    group.group_memberships.create!(user: lea)

    Current.set(user: @admin) { ProjectGroup.lier!(project: project, group: group) }
    assert_equal "member", project.project_memberships.find_by(user: lea).role, "linked by a hub admin"
    Current.set(user: nil) { group.group_memberships.create!(user: nina) }
    assert_equal "member", project.project_memberships.find_by(user: nina).role, "synced by a job"
  end

  test "the archived banner offers « Désarchiver » to the project's admins only" do
    project = project!("Friche Exemple", access: "all_access")
    lea = person!("Lea")
    project.project_memberships.create!(user: lea, role: "admin")
    project.project_memberships.create!(user: @member, role: "member")
    project.update!(status: "archived")

    sign_in_as @member
    post switch_hub_path(@hub)
    get project_path(project, ancienne: 1)
    assert_select "[data-testid=project-archived-banner]"
    assert_select "[data-testid=project-archived-banner-unarchive]", count: 0

    sign_in_as lea
    post switch_hub_path(@hub)
    get project_path(project, ancienne: 1)
    assert_select "[data-testid=project-archived-banner-unarchive]"
  end

  test "leaving then joining again does not make a « Membre » admin again" do
    project = project!("Mare Exemple", access: "all_access")
    lea = person!("Lea")
    project.project_memberships.create!(user: lea, role: "admin")
    project.project_memberships.create!(user: @member, role: "member")

    sign_in_as @member
    post switch_hub_path(@hub)
    delete project_project_membership_path(project, @member)
    assert_not project.project_memberships.exists?(user: @member)
    assert_not project.manageable_by?(@member), "leaving an all_access project does not lift the restriction"
    patch "/api/v1/projects/#{project.id}", params: { name: "Renommé" }, headers: SAME_ORIGIN
    assert_response :forbidden

    post project_project_memberships_path(project), params: { user_id: @member.id }
    assert_equal "member", project.project_memberships.find_by(user: @member).role
    post "/api/v1/projects/#{project.id}/people", params: { user_id: @member.id }, headers: SAME_ORIGIN
    assert_equal "member", project.project_memberships.find_by(user: @member).role
    patch "/api/v1/projects/#{project.id}", params: { name: "Renommé" }, headers: SAME_ORIGIN
    assert_response :forbidden
    assert_equal "Mare Exemple", project.reload.name
  end

  test "nobody posts themself into an invite_only project they cannot write (« Ses projets » or not)" do
    closed = project!("Haie Exemple")
    @membership.update!(projects_access: "own")
    sign_in_as @member
    post switch_hub_path(@hub)

    post project_project_memberships_path(closed), params: { user_id: @member.id }
    assert_response :not_found
    post "/api/v1/projects/#{closed.id}/people", params: { user_id: @member.id }, headers: SAME_ORIGIN
    assert_response :not_found
    @membership.update!(projects_access: "all")
    post project_project_memberships_path(closed), params: { user_id: @member.id }
    assert_response :not_found
    assert_not closed.project_memberships.exists?(user: @member)
  end

  test "the last human « Admin du projet » cannot be removed, by the screen or the API" do
    project = project!("Haie Exemple")
    lea = person!("Lea")
    project.project_memberships.create!(user: lea, role: "admin")
    project.project_memberships.create!(user: @member, role: "member")

    sign_in_as lea
    post switch_hub_path(@hub)
    delete project_project_membership_path(project, lea)
    assert_redirected_to project_path(project)
    assert_equal I18n.t("flash.project_memberships.last_admin"), flash[:alert]
    assert project.project_memberships.exists?(user: lea)

    sign_in_admin!
    delete "/api/v1/projects/#{project.id}/people/#{lea.id}", headers: SAME_ORIGIN
    assert_response :unprocessable_content
    assert_equal "last_project_admin", json.dig("error", "code")
    delete "/api/v1/projects/#{project.id}/people/#{@member.id}", headers: SAME_ORIGIN
    assert_response :no_content
  end

  test "a « Membre » gets none of the settings doors: template copy, image, tools, chat; the menu hides them" do
    project = project!("Haie Exemple")
    lea = person!("Lea")
    project.project_memberships.create!(user: lea, role: "admin")
    project.project_memberships.create!(user: @member, role: "member")
    tool = Current.set(user: lea) { project.install_tool!(kind: "todoset", creator: lea) }

    sign_in_as @member
    post switch_hub_path(@hub)
    get project_path(project, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=project-rename]", count: 0
    assert_select "[data-testid=project-save-as-template]", count: 0
    assert_select "[data-testid=project-archive]", count: 0

    assert_no_difference -> { Project.where(is_template: true).count } do
      post save_as_template_project_path(project)
    end
    assert_redirected_to project_path(project)
    patch project_tool_path(project, tool), params: { tool: { enabled: "0" } }
    assert_response :forbidden
    assert tool.reload.enabled
    post project_tools_path(project), params: { kind: "vault" }
    assert_response :forbidden
    patch "/api/v1/projects/#{project.id}/tools/#{tool.id}", params: { enabled: false }, headers: SAME_ORIGIN
    assert_response :forbidden
    assert_equal "project_admins_only", json.dig("error", "code")
    { "template" => :post, "icon" => :delete }.each do |door, verb|
      send(verb, "/api/v1/projects/#{project.id}/#{door}", headers: SAME_ORIGIN)
      assert_response :forbidden, door
      assert_equal "project_admins_only", json.dig("error", "code")
    end

    sign_in_as lea
    post switch_hub_path(@hub)
    get project_path(project, ancienne: 1)
    assert_select "[data-testid=project-rename]"
  end

  test "a project merge carries the role, the higher one when both projects had the person" do
    source = project!("Source Exemple")
    target = project!("Cible Exemple")
    lea = person!("Lea")
    nina = person!("Nina")
    source.project_memberships.create!(user: lea, role: "admin")
    target.project_memberships.create!(user: lea, role: "member")
    source.project_memberships.create!(user: nina, role: "member")
    ProjectMerge.new(source: source, target: target, actor: @admin).send(:merge_members!)
    assert_equal "admin", target.project_memberships.find_by(user: lea).role
    assert_equal "member", target.project_memberships.find_by(user: nina).role
  end
end
