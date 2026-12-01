require "test_helper"

# ISC-237/238 — provisioning transactionnel d'un hub (« hub clé-en-main ») et
# calcul des agrégats réseau (HubStats). Le hub ne se crée QUE par ce chemin.
class HubProvisioningTest < ActiveSupport::TestCase
  test "provision! builds a turnkey hub in one transaction" do
    hub, admin, invited = nil
    assert_difference -> { Hub.count } => 1,
                      -> { Project.where(kind: "hq").count } => 1,
                      -> { Pole.count } => Pole::CANONICAL_KEYS.size do
      hub, admin, invited = Hub.provision!(
        name: "Semisto Bretagne", locale: "fr", country: "FR", currency: "EUR",
        admin_email: "bzh-admin@example.com", admin_name: "Yann"
      )
    end

    assert_equal "semisto-bretagne", hub.slug
    assert_equal "EUR", hub.currency
    assert_equal "FR", hub.country
    assert invited, "a brand-new admin is flagged as invited"

    # Projet HQ rattaché, créé par l'admin.
    assert_equal "hq", hub.hq_project.kind
    assert_equal admin, hub.hq_project.creator

    # Admin initial = membre admin humain du hub.
    assert admin.memberships.find_by(hub: hub).admin?
    assert_equal "human", admin.kind

    # Nova (IA) rejoint le hub comme coéquipière.
    assert hub.memberships.joins(:user).where(users: { kind: "ai" }).exists?
  end

  test "provision! links an existing user without re-inviting" do
    existing = users(:two)
    hub, admin, invited = Hub.provision!(
      name: "Reuse Hub", admin_email: existing.email_address
    )
    assert_equal existing, admin
    assert_not invited, "an existing user is linked, not invited"
    assert hub.memberships.find_by(user: existing).admin?
  end

  test "provision! rolls back entirely on a duplicate slug (idempotence guard)" do
    Hub.provision!(name: "First", slug: "shared-slug", admin_email: "a@example.com")

    assert_no_difference [ "Hub.count", "Project.count", "Membership.count" ] do
      assert_raises(ActiveRecord::RecordInvalid) do
        Hub.provision!(name: "Second", slug: "shared-slug", admin_email: "b@example.com")
      end
    end
    # L'admin du 2e hub n'a pas non plus été créé (transaction annulée).
    assert_nil User.find_by(email_address: "b@example.com")
  end

  # --- HubStats : agrégats seulement -----------------------------------------

  test "stats count active human members, excluding Nova (AI)" do
    hub = hubs(:wallonie)
    # Fixtures : deux humains (one admin, two member). Nova n'est pas membre ici.
    assert_equal 2, hub.stats.active_members
    Membership.find_or_create_by!(user: User.nova, hub: hub) { |m| m.role = "member" }
    assert_equal 2, hub.stats.active_members, "Nova (AI) is not counted as an active member"
  end

  test "stats count only active projects" do
    hub = hubs(:wallonie)
    active = Project.create!(hub: hub, name: "Live", kind: "circle", creator: users(:one))
    Project.create!(hub: hub, name: "Gone", kind: "circle", creator: users(:one), status: "trashed")
    assert_includes hub.projects.active, active
    assert_equal hub.projects.active.count, hub.stats.active_projects
    assert_not_equal hub.projects.count, hub.stats.active_projects
  end

  test "stats count recordings created in the last 30 days" do
    hub = hubs(:wallonie)
    project = Project.create!(hub: hub, name: "P", kind: "circle", creator: users(:one))
    Recording.compose!(bucket: project, creator: users(:one), recordable: MessageBoard.new, title: "Board")
    recent = hub.stats.recordings_last_30d
    assert_operator recent, :>=, 1

    old = Recording.compose!(bucket: project, creator: users(:one), recordable: MessageBoard.new, title: "Old")
    old.update_column(:created_at, 40.days.ago)
    assert_equal recent, hub.stats.recordings_last_30d, "recordings older than 30d are excluded"
  end

  test "stats sum Nova token usage" do
    hub = hubs(:wallonie)
    hub.nova_usage_events.create!(model: "claude", input_tokens: 100, output_tokens: 50,
                                  cache_creation_input_tokens: 10, cache_read_input_tokens: 5)
    assert_equal 165, hub.stats.nova_tokens
  end

  test "stats are isolated per hub" do
    other = hubs(:catalunya)
    Project.create!(hub: hubs(:wallonie), name: "W", kind: "circle", creator: users(:one))
    assert_equal 0, other.stats.active_projects
  end
end
