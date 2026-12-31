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
    @moi = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    memberships(:one_wallonie).update_column(:role, "member")
    sign_in_as @moi
  end

  def projet(name, membres:, access: "invite_only")
    Current.set(user: @autre, hub: @hub) do
      p = Project.create!(hub: @hub, name: name, kind: "circle", creator: @autre, access: access)
      ([ @autre ] + membres).uniq.each { |m| p.project_memberships.find_or_create_by!(user: m) }
      p.install_tool!(kind: "message_board", creator: @autre)
      Event.where(bucket: p).delete_all
      p
    end
  end

  def publier(project, title, acteur:, il_y_a:)
    Current.set(user: acteur, hub: @hub) do
      table = Recording.find_by!(bucket: project, recordable_type: "MessageBoard")
      r = Recording.compose!(bucket: project, creator: acteur, parent: table, recordable: Message.new(body: "Texte."), title: title)
      Event.where(target: r).delete_all
      Event.create!(bucket: project, target: r, actor: acteur, action: "created", details: {}).tap { _1.update_columns(created_at: il_y_a.ago) }
      r
    end
  end

  def lire(person, **params)
    get "/api/v1/people/#{person.id}/activity", params: params, headers: { "X-Hub-Id" => @hub.id.to_s }
    assert_response :success
    JSON.parse(response.body)["person_activity"]
  end

  def phrases(thread) = thread["jours"].flat_map { |j| j["entrees"].map { |e| "#{e["phrase"]} #{e["contexte"]}" } }

  test "ce que la personne a fait, dans les projets que je vois ; rien de ce que fait quelqu'un d'autre" do
    shared = projet("Verger des Sources", membres: [ @moi ])
    closed = projet("Cercle fermé", membres: [])
    publier(shared, "Plan de taille", acteur: @autre, il_y_a: 2.hours)
    publier(closed, "Secret du cercle", acteur: @autre, il_y_a: 1.hour)
    publier(shared, "Mon message", acteur: @moi, il_y_a: 3.hours)

    thread = lire(@autre)
    assert_equal({ "id" => @autre.id, "name" => @autre.full_name, "display_name" => @autre.display_name, "me" => false }, thread["person"])
    text = phrases(thread).join(" | ")
    assert_includes text, "Verger des Sources"
    assert_not_includes text, "Cercle fermé"
    assert_equal 1, thread["jours"].sum { |j| j["entrees"].size }
    assert_not_includes response.body, "Secret du cercle"
  end

  test "le filtre q et ma propre fiche" do
    shared = projet("Verger des Sources", membres: [ @moi ])
    publier(shared, "Plan de taille", acteur: @autre, il_y_a: 2.hours)
    publier(shared, "Haie fruitière", acteur: @autre, il_y_a: 3.hours)
    assert_equal 1, lire(@autre, q: "Haie")["jours"].sum { |j| j["entrees"].size }
    assert_equal true, lire(@moi)["person"]["me"]
  end

  test "la période de la v1 : 30 jours par défaut, `days` au choix (borné à 1..365)" do
    shared = projet("Verger des Sources", membres: [ @moi ])
    publier(shared, "Plan de taille", acteur: @autre, il_y_a: 3.days)
    publier(shared, "Haie fruitière", acteur: @autre, il_y_a: 20.days)
    publier(shared, "Mare tampon", acteur: @autre, il_y_a: 60.days)
    account = ->(the_thread) { the_thread["jours"].sum { |j| j["entrees"].size } }

    thread = lire(@autre)
    assert_equal 30, thread["days"]
    assert_equal 2, account.(thread)
    assert_equal 1, account.(lire(@autre, days: 7))
    assert_equal 3, account.(lire(@autre, days: 90))
    assert_equal 365, lire(@autre, days: 9999)["days"]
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
