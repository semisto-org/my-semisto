require "test_helper"

# Nova et toute l'API : les quatre outils `api_*` de `NovaTools`, servis par
# `NovaApi` à travers les gardes de `/api/v1`, au nom de Nova.
class NovaApiTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @owner = users(:one)
    @nova = User.nova
    Membership.find_or_create_by!(user: @nova, hub: @hub) { |m| m.role = "member" }
    @project = Project.create!(hub: @hub, name: "Verger des Quatre Sources", kind: "design", creator: @owner)
    @project.project_memberships.find_or_create_by!(user: @nova)
    @tools = NovaTools.new(hub: @hub, project: @project, actor: @nova)
  end

  teardown { @tools&.close }

  test "les quatre outils API sont offerts à côté des gestes dédiés" do
    noms = @tools.definitions.map { |d| d[:name] }
    assert_equal NovaApi::NAMES, noms & NovaApi::NAMES
    assert_includes noms, "create_todo"
  end

  test "pas d'API pendant le triage du Builder" do
    triage = NovaTools.new(hub: @hub, actor: @nova, builder_request: Object.new)
    assert_empty triage.definitions.map { |d| d[:name] } & NovaApi::NAMES
    assert_match "Outil inconnu", triage.execute("api_read", { "path" => "/projects" })
  end

  test "api_operations lit le catalogue OpenAPI" do
    assert_match "opérations, par section", @tools.execute("api_operations", {})
    assert_match "POST /recordings/{id}/comments", @tools.execute("api_operations", { "query" => "comments" })
    assert_match "/recordings/{id}/comments", @tools.execute("api_describe", { "method" => "POST", "path" => "/recordings/42/comments" })
  end

  test "api_read voit ce que Nova voit dans son hub" do
    text = @tools.execute("api_read", { "path" => "/projects" })
    assert_match "HTTP 200", text
    assert_match "Verger des Quatre Sources", text
  end

  test "api_write écrit AU NOM DE NOVA" do
    assert_difference -> { Recording.count }, 1 do
      text = @tools.execute("api_write", { "method" => "POST", "path" => "/recordings",
                                           "body" => { "type" => "Todoset", "project_id" => @project.id, "title" => "Semis d'automne" } })
      assert_match "HTTP 201", text
    end
    assert_equal @nova, Recording.order(:id).last.creator
  end

  test "un autre hub reste fermé, même si Nova en est membre" do
    autre_hub = hubs(:catalunya)
    Membership.find_or_create_by!(user: @nova, hub: autre_hub) { |m| m.role = "member" }
    ailleurs = Project.create!(hub: autre_hub, name: "Bosc comestible", kind: "design", creator: @owner)
    ailleurs.project_memberships.find_or_create_by!(user: @nova)

    assert_no_match "Bosc comestible", @tools.execute("api_read", { "path" => "/projects" })
    assert_match "HTTP 404", @tools.execute("api_read", { "path" => "/projects/#{ailleurs.id}" })
  end

  test "les API d'interface suivent les droits que l'Adminland donne à Nova" do
    assert_match "insufficient_scope", @tools.execute("api_read", { "path" => "/academio/activities" })

    InterfaceGrant.create!(user: @nova, hub: @hub, interface: "academio")
    assert_match "HTTP 200", @tools.execute("api_read", { "path" => "/academio/activities" })

    InterfaceGrant.where(user: @nova, interface: "academio").destroy_all
    assert_match "insufficient_scope", @tools.execute("api_read", { "path" => "/academio/activities" }),
                 "retirer le droit ferme la porte à la requête suivante"
  end

  test "api_write refuse GET, et aucun chemin ne sort de /api/v1" do
    assert_match "api_read", @tools.execute("api_write", { "method" => "GET", "path" => "/projects" })
    assert_match "Chemin refusé", @tools.execute("api_read", { "path" => "/../account" })
  end

  test "le jeton est éphémère, lié au hub, et révoqué à la fermeture" do
    @tools.execute("api_read", { "path" => "/projects" })
    jeton = ApiToken.where(user: @nova, name: NovaApi::TOKEN_NAME).order(:id).last
    assert_equal @hub, jeton.hub
    assert_equal NovaApi::SCOPES, jeton.scopes
    assert_not_includes jeton.scopes, "network"
    assert jeton.expires_at <= NovaApi::TOKEN_TTL.from_now
    @tools.close
    assert jeton.reload.revoked_at, "révoqué en fin de réponse"
  end

  test "l'appel ne laisse pas Current modifié derrière lui" do
    Current.hub = @hub
    Current.user = nil
    @tools.execute("api_read", { "path" => "/projects" })
    assert_nil Current.user
    assert_equal @hub, Current.hub
  ensure
    Current.reset
  end
end
