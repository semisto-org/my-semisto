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

  def projet(nom, membres:, access: "invite_only")
    Current.set(user: @autre, hub: @hub) do
      p = Project.create!(hub: @hub, name: nom, kind: "circle", creator: @autre, access: access)
      ([ @autre ] + membres).uniq.each { |m| p.project_memberships.find_or_create_by!(user: m) }
      p.install_tool!(kind: "message_board", creator: @autre)
      Event.where(bucket: p).delete_all
      p
    end
  end

  def publier(projet, titre, acteur:, il_y_a:)
    Current.set(user: acteur, hub: @hub) do
      tableau = Recording.find_by!(bucket: projet, recordable_type: "MessageBoard")
      r = Recording.compose!(bucket: projet, creator: acteur, parent: tableau, recordable: Message.new(body: "Texte."), title: titre)
      Event.where(target: r).delete_all
      Event.create!(bucket: projet, target: r, actor: acteur, action: "created", details: {}).tap { _1.update_columns(created_at: il_y_a.ago) }
      r
    end
  end

  def lire(personne, **params)
    get "/api/v1/people/#{personne.id}/activity", params: params, headers: { "X-Hub-Id" => @hub.id.to_s }
    assert_response :success
    JSON.parse(response.body)["person_activity"]
  end

  def phrases(fil) = fil["jours"].flat_map { |j| j["entrees"].map { |e| "#{e["phrase"]} #{e["contexte"]}" } }

  test "ce que la personne a fait, dans les projets que je vois ; rien de ce que fait quelqu'un d'autre" do
    commun = projet("Verger des Sources", membres: [ @moi ])
    ferme = projet("Cercle fermé", membres: [])
    publier(commun, "Plan de taille", acteur: @autre, il_y_a: 2.hours)
    publier(ferme, "Secret du cercle", acteur: @autre, il_y_a: 1.hour)
    publier(commun, "Mon message", acteur: @moi, il_y_a: 3.hours)

    fil = lire(@autre)
    assert_equal({ "id" => @autre.id, "name" => @autre.full_name, "display_name" => @autre.display_name, "me" => false }, fil["person"])
    texte = phrases(fil).join(" | ")
    assert_includes texte, "Verger des Sources"
    assert_not_includes texte, "Cercle fermé"
    assert_equal 1, fil["jours"].sum { |j| j["entrees"].size }
    assert_not_includes response.body, "Secret du cercle"
  end

  test "le filtre q et ma propre fiche" do
    commun = projet("Verger des Sources", membres: [ @moi ])
    publier(commun, "Plan de taille", acteur: @autre, il_y_a: 2.hours)
    publier(commun, "Haie fruitière", acteur: @autre, il_y_a: 3.hours)
    assert_equal 1, lire(@autre, q: "Haie")["jours"].sum { |j| j["entrees"].size }
    assert_equal true, lire(@moi)["person"]["me"]
  end

  test "la période de la v1 : 30 jours par défaut, `days` au choix (borné à 1..365)" do
    commun = projet("Verger des Sources", membres: [ @moi ])
    publier(commun, "Plan de taille", acteur: @autre, il_y_a: 3.days)
    publier(commun, "Haie fruitière", acteur: @autre, il_y_a: 20.days)
    publier(commun, "Mare tampon", acteur: @autre, il_y_a: 60.days)
    compte = ->(fil) { fil["jours"].sum { |j| j["entrees"].size } }

    fil = lire(@autre)
    assert_equal 30, fil["days"]
    assert_equal 2, compte.(fil)
    assert_equal 1, compte.(lire(@autre, days: 7))
    assert_equal 3, compte.(lire(@autre, days: 90))
    assert_equal 365, lire(@autre, days: 9999)["days"]
  end

  test "une personne d'un autre hub : 404" do
    etranger = User.create!(email_address: "ailleurs-activite@exemple.org", password: "secret123!", first_name: "Ailleurs")
    Membership.create!(user: etranger, hub: hubs(:catalunya))
    get "/api/v1/people/#{etranger.id}/activity", headers: { "X-Hub-Id" => @hub.id.to_s }
    assert_response :not_found
  end

  test "comme la v1 (hub_people), seules les personnes humaines du hub : un agent répond 404" do
    nova = User.create!(email_address: "nova-activite@exemple.org", full_name: "Nova", kind: "ai", password: SecureRandom.hex(16))
    Membership.create!(user: nova, hub: @hub)
    get "/api/v1/people/#{nova.id}/activity", headers: { "X-Hub-Id" => @hub.id.to_s }
    assert_response :not_found
  end
end
