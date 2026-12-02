require "test_helper"

# v2, la Messagerie en React : TEXTE RICHE ET MENTIONS. Ce que ce banc gèle :
# - écrire en `rich_body` (HTML de l'éditeur, comme le composer v1) : le riche
#   est stocké, le texte miroité, les @Prénom et @canal notifient comme en v1 ;
# - `corps_html` est le rendu v1 (`chat_rich_body` / `chat_body`) : jamais de
#   script, de gestionnaire d'événement ni de lien javascript, liens dans un
#   nouvel onglet, mentions surlignées ;
# - modifier un message riche garde sa mise en forme, `corps_edition` rend le
#   HTML stocké, assaini, sans les attributs du rendu ;
# - les mentionnables sont la pièce du typeahead v1 : membres du projet du
#   salon (et @canal), participants du ping ; personne d'autre, rien d'un
#   autre hub.
class ApiMyMessagingRicheTest < ActionDispatch::IntegrationTest
  ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @moi = users(:one)
    @autre = users(:two)
    [ @moi, @autre ].each { |u| Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" } }
    memberships(:one_wallonie).update!(role: "member")
    @autre.update!(first_name: "Julie", last_name: "Exemple")
    @dehors = User.create!(email_address: "dehors-riche@exemple.org", password: "motdepasse-123", first_name: "Hors", last_name: "Projet")
    Membership.create!(user: @dehors, hub: @hub, role: "member")
    @projet = Current.set(user: @autre, hub: @hub) do
      p = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @autre, access: "invite_only")
      p.project_memberships.create!(user: @autre)
      p.project_memberships.create!(user: @moi)
      p
    end
    @salon = Current.set(user: @autre, hub: @hub) { @projet.install_tool!(kind: "campfire", name: "Chat", creator: @autre).root_recording }
    sign_in_as @moi
    post switch_hub_path(@hub)
  end

  def json = JSON.parse(response.body)
  def ecrire(params) = post("/api/v1/my/messaging/channels/#{@salon.id}/messages", params:, headers: ORIGINE, as: :json)

  test "écrire en riche : stocké riche, miroité en texte, rendu comme la v1" do
    ecrire(rich_body: "<p>On plante <strong>samedi</strong>, voir <a href=\"https://exemple.org/plan\">le plan</a></p>")
    assert_response :created
    ligne = CampfireLine.find(json.dig("message", "id"))
    assert ligne.rich_body?
    assert_equal "On plante samedi, voir le plan", ligne.body
    html = json.dig("message", "corps_html")
    assert_includes html, "<strong>samedi</strong>"
    lien = Nokogiri::HTML5.fragment(html).at_css("a[href='https://exemple.org/plan']")
    assert_equal "_blank", lien["target"]
    assert_includes lien["rel"], "noopener"
  end

  test "un HTML hostile ne passe jamais : ni script, ni gestionnaire, ni lien javascript" do
    ecrire(rich_body: "<p>Salut<script>alert(1)</script><img src=x onerror=\"alert(2)\"><a href=\"javascript:alert(3)\">clic</a></p>")
    assert_response :created
    html = json.dig("message", "corps_html")
    assert_no_match(/<script|onerror|javascript:/i, html)
    assert_includes html, "Salut"

    ecrire(body: "<b>pas du gras</b> <img src=x onerror=alert(4)>")
    html = json.dig("message", "corps_html")
    assert_includes html, "&lt;b&gt;pas du gras&lt;/b&gt;"
    assert_no_match(/<img|<b>/, html)

    get "/api/v1/my/messaging/channels/#{@salon.id}"
    rendu = Nokogiri::HTML5.fragment(json["messages"].map { _1["corps_html"].to_s }.join)
    assert_empty rendu.css("script, img[onerror]")
    assert_empty rendu.xpath(".//@*[starts-with(name(), 'on')]")
    assert_empty rendu.css("a[href^='javascript']")
  end

  test "@Prénom dans un message riche notifie, et se surligne" do
    assert_difference -> { Notification.where(recipient: @autre, kind: "mention").count }, 1 do
      ecrire(rich_body: "<p>@Julie&nbsp;tu as les <em>tuteurs</em> ?</p>")
    end
    assert_response :created
    assert_equal [ @autre.id ], CampfireLine.find(json.dig("message", "id")).mentions.pluck(:mentioned_user_id)
    mention = Nokogiri::HTML5.fragment(json.dig("message", "corps_html")).at_css("a[data-mention]")
    assert_equal "@Julie", mention.text
  end

  test "@canal prévient les membres du salon et se surligne ; une personne hors projet n'est pas citée" do
    assert_difference -> { Notification.where(recipient: @autre, kind: "mention").count }, 1 do
      assert_no_difference -> { Notification.where(recipient: @dehors).count } do
        ecrire(rich_body: "<p>@canal on se voit samedi, @Hors aussi</p>")
      end
    end
    html = json.dig("message", "corps_html")
    assert_match(/class="[^"]*bg-brand-50[^"]*"[^>]*>@canal/, html)
  end

  test "modifier un message riche garde sa mise en forme ; corps_edition rend le HTML stocké" do
    ecrire(rich_body: "<p>Rendez-vous <strong>9 h</strong> <a href=\"https://exemple.org\">ici</a></p>")
    id = json.dig("message", "id")
    assert json.dig("message", "editable")
    edition = json.dig("message", "corps_edition")
    assert_includes edition, "<strong>9 h</strong>"
    assert_not_includes edition, "target"

    patch "/api/v1/recordings/#{@salon.id}/lines/#{id}", params: { rich_body: "<p>Rendez-vous <strong>10 h</strong></p>" }, headers: ORIGINE, as: :json
    assert_response :success
    ligne = CampfireLine.find(id)
    assert_includes ligne.rich_body.to_s, "<strong>10 h</strong>"
    assert_equal "Rendez-vous 10 h", ligne.body
  end

  test "un message vide ne part pas, même riche" do
    ecrire(rich_body: "<p><br></p>")
    assert_response :unprocessable_content
    assert_equal "body_required", json.dig("error", "code")
  end

  test "les mentionnables d'un salon : @canal, puis les membres du projet ; personne d'autre" do
    get "/api/v1/my/messaging/channels/#{@salon.id}/mentionables"
    assert_response :success
    items = json["mentionnables"]
    assert_equal "canal", items.first["genre"]
    assert_equal "canal", items.first["inserer"]
    assert_equal 2, items.first["nombre"]
    assert_includes items.map { _1["inserer"] }, "Julie"
    assert_not_includes items.map { _1["nom"] }, @dehors.display_name
  end

  test "les mentionnables d'un ping : ses participants ; celui d'autrui et un autre hub sont des 404" do
    conv = PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ])
    get "/api/v1/my/messaging/pings/#{conv.id}/mentionables"
    assert_response :success
    assert_includes json["mentionnables"].map { _1["inserer"] }, "Julie"
    assert_not_includes json["mentionnables"].map { _1["inserer"] }, "Hors"
    assert_not(json["mentionnables"].any? { _1["genre"] == "canal" })

    autre_conv = PingConversation.one_on_one(hub: @hub, users: [ @autre, @dehors ])
    get "/api/v1/my/messaging/pings/#{autre_conv.id}/mentionables"
    assert_response :not_found

    ailleurs = hubs(:catalunya)
    Membership.find_or_create_by!(user: @moi, hub: ailleurs) { |m| m.role = "member" }
    get "/api/v1/my/messaging/channels/#{@salon.id}/mentionables", headers: { "X-Hub-Id" => ailleurs.id.to_s }
    assert_response :not_found
  end

  test "un salon dont je ne suis pas membre ne livre pas sa liste de membres" do
    etranger = Current.set(user: @autre, hub: @hub) do
      p = Project.create!(hub: @hub, name: "Compta", kind: "circle", creator: @autre, access: "invite_only")
      p.project_memberships.create!(user: @autre)
      p.install_tool!(kind: "campfire", name: "Chat", creator: @autre).root_recording
    end
    get "/api/v1/my/messaging/channels/#{etranger.id}/mentionables"
    assert_response :not_found
  end

  test "la porte v1 des mentions rend la même pièce qu'avant" do
    get mentions_path(campfire_id: @salon.id)
    assert_response :success
    assert_includes response.body, "@canal"
    assert_includes response.body, "@Julie"
    assert_not_includes response.body, "Hors Projet"
  end
end
