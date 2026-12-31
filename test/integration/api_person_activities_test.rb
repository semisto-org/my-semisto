require "test_helper"

# v2, « Ce que X a fait récemment » (GET /api/v1/people/:id/activity), d'après
# le rapport v1 `reports#person_activity`. Ce que ce banc gèle :
# - le fil est celui de la personne, dans le hub de X-Hub-Id, lu avec MES
#   droits : un projet sur invitation où je n'entre pas n'en montre rien ;
# - mêmes journées, phrases, filtre `q` et curseur que « Mon activité » ;
# - la période `days` de la v1 (30 par défaut) ;
# - une personne d'un autre hub, ou qui n'est pas humaine (v1 `hub_people`) : 404.
class ApiPersonActivitiesTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Time.zone.now.change(hour: 12)
    @me = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    memberships(:one_wallonie).update_column(:role, "member")
    sign_in_as @me
  end

  def project(name, members:, access: "invite_only")
    Current.set(user: @other_one, hub: @hub) do
      p = Project.create!(hub: @hub, name: name, kind: "circle", creator: @other_one, access: access)
      ([ @other_one ] + members).uniq.each { |m| p.project_memberships.find_or_create_by!(user: m) }
      p.install_tool!(kind: "message_board", creator: @other_one)
      Event.where(bucket: p).delete_all
      p
    end
  end

  def publish(project, title, actor:, il_y_a:)
    Current.set(user: actor, hub: @hub) do
      table = Recording.find_by!(bucket: project, recordable_type: "MessageBoard")
      r = Recording.compose!(bucket: project, creator: actor, parent: table, recordable: Message.new(body: "Texte."), title: title)
      Event.where(target: r).delete_all
      Event.create!(bucket: project, target: r, actor: actor, action: "created", details: {}).tap { _1.update_columns(created_at: il_y_a.ago) }
      r
    end
  end

  def read(person, **params)
    get "/api/v1/people/#{person.id}/activity", params: params, headers: { "X-Hub-Id" => @hub.id.to_s }
    assert_response :success
    JSON.parse(response.body)["person_activity"]
  end

  def sentences(thread) = thread["days"].flat_map { |j| j["entries"].map { |e| "#{e["sentence"]} #{e["context"]}" } }

  test "ce que la personne a fait, dans les projets que je vois ; rien de ce que fait quelqu'un d'autre" do
    shared = project("Verger des Sources", members: [ @me ])
    closed = project("Cercle fermé", members: [])
    publish(shared, "Plan de taille", actor: @other_one, il_y_a: 2.hours)
    publish(closed, "Secret du cercle", actor: @other_one, il_y_a: 1.hour)
    publish(shared, "Mon message", actor: @me, il_y_a: 3.hours)

    thread = read(@other_one)
    assert_equal({ "id" => @other_one.id, "name" => @other_one.full_name, "display_name" => @other_one.display_name, "me" => false }, thread["person"])
    text = sentences(thread).join(" | ")
    assert_includes text, "Verger des Sources"
    assert_not_includes text, "Cercle fermé"
    assert_equal 1, thread["days"].sum { |j| j["entries"].size }
    assert_not_includes response.body, "Secret du cercle"
  end

  test "le filtre q et ma propre fiche" do
    shared = project("Verger des Sources", members: [ @me ])
    publish(shared, "Plan de taille", actor: @other_one, il_y_a: 2.hours)
    publish(shared, "Haie fruitière", actor: @other_one, il_y_a: 3.hours)
    assert_equal 1, read(@other_one, q: "Haie")["days"].sum { |j| j["entries"].size }
    assert_equal true, read(@me)["person"]["me"]
  end

  test "la période de la v1 : 30 jours par défaut, `days` au choix (borné à 1..365)" do
    shared = project("Verger des Sources", members: [ @me ])
    publish(shared, "Plan de taille", actor: @other_one, il_y_a: 3.days)
    publish(shared, "Haie fruitière", actor: @other_one, il_y_a: 20.days)
    publish(shared, "Mare tampon", actor: @other_one, il_y_a: 60.days)
    account = ->(the_thread) { the_thread["days"].sum { |j| j["entries"].size } }

    thread = read(@other_one)
    assert_equal 30, thread["period_days"]
    assert_equal 2, account.(thread)
    assert_equal 1, account.(read(@other_one, days: 7))
    assert_equal 3, account.(read(@other_one, days: 90))
    assert_equal 365, read(@other_one, days: 9999)["period_days"]
  end

  test "une personne d'un autre hub : 404" do
    foreign = User.create!(email_address: "ailleurs-activite@exemple.org", password: "secret123!", first_name: "Ailleurs")
    Membership.create!(user: foreign, hub: hubs(:catalunya))
    get "/api/v1/people/#{foreign.id}/activity", headers: { "X-Hub-Id" => @hub.id.to_s }
    assert_response :not_found
  end

  test "comme la v1 (hub_people), seules les personnes humaines du hub : un agent répond 404" do
    nova = User.create!(email_address: "nova-activite@exemple.org", full_name: "Nova", kind: "ai", password: SecureRandom.hex(16))
    Membership.create!(user: nova, hub: @hub)
    get "/api/v1/people/#{nova.id}/activity", headers: { "X-Hub-Id" => @hub.id.to_s }
    assert_response :not_found
  end
end
