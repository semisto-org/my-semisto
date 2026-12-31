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
class ApiMyMessagingRichTest < ActionDispatch::IntegrationTest
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @me = users(:one)
    @other_one = users(:two)
    [ @me, @other_one ].each { |u| Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" } }
    memberships(:one_wallonie).update_column(:role, "member")
    @other_one.update!(first_name: "Julie", last_name: "Exemple")
    @outside = User.create!(email_address: "dehors-riche@exemple.org", password: "motdepasse-123", first_name: "Hors", last_name: "Projet")
    Membership.create!(user: @outside, hub: @hub, role: "member")
    @projet = Current.set(user: @other_one, hub: @hub) do
      p = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @other_one, access: "invite_only")
      p.project_memberships.create!(user: @other_one)
      p.project_memberships.create!(user: @me)
      p
    end
    @channel = Current.set(user: @other_one, hub: @hub) { @projet.install_tool!(kind: "campfire", name: "Chat", creator: @other_one).root_recording }
    sign_in_as @me
    post switch_hub_path(@hub)
  end

  def json = JSON.parse(response.body)
  def ecrire(params) = post("/api/v1/my/messaging/channels/#{@channel.id}/messages", params:, headers: ORIGIN, as: :json)

  test "écrire en riche : stocké riche, miroité en texte, rendu comme la v1" do
    ecrire(rich_body: "<p>On plante <strong>samedi</strong>, voir <a href=\"https://exemple.org/plan\">le plan</a></p>")
    assert_response :created
    row = CampfireLine.find(json.dig("message", "id"))
    assert row.rich_body?
    assert_equal "On plante samedi, voir le plan", row.body
    html = json.dig("message", "corps_html")
    assert_includes html, "<strong>samedi</strong>"
    link = Nokogiri::HTML5.fragment(html).at_css("a[href='https://exemple.org/plan']")
    assert_equal "_blank", link["target"]
    assert_includes link["rel"], "noopener"
  end

  test "une adresse tapée en texte devient un lien ; ni dans le code, ni deux fois" do
    ecrire(rich_body: "<p>Le plan : https://exemple.org/plan?a=1&amp;b=2. Et <code>https://exemple.org/code</code> ou <a href=\"https://exemple.org/deja\">https://exemple.org/deja</a></p><p>&lt;b&gt;https://exemple.org/x&lt;/b&gt;</p>")
    assert_response :created
    render = Nokogiri::HTML5.fragment(json.dig("message", "corps_html"))
    link = render.at_css("a[href='https://exemple.org/plan?a=1&b=2']")
    assert link, render.to_html
    assert_equal "https://exemple.org/plan?a=1&b=2", link.text
    assert_equal "_blank", link["target"]
    assert_includes link["rel"], "noopener"
    assert_includes render.text, "b=2. Et"
    assert_empty render.css("code a")
    assert_equal 1, render.css("a[href='https://exemple.org/deja']").size
    assert_empty render.css("b")
    assert render.at_css("a[href='https://exemple.org/x']")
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

    get "/api/v1/my/messaging/channels/#{@channel.id}"
    render = Nokogiri::HTML5.fragment(json["messages"].map { _1["corps_html"].to_s }.join)
    assert_empty render.css("script, img[onerror]")
    assert_empty render.xpath(".//@*[starts-with(name(), 'on')]")
    assert_empty render.css("a[href^='javascript']")
  end

  test "@Prénom dans un message riche notifie, et se surligne" do
    assert_difference -> { Notification.where(recipient: @other_one, kind: "mention").count }, 1 do
      ecrire(rich_body: "<p>@Julie&nbsp;tu as les <em>tuteurs</em> ?</p>")
    end
    assert_response :created
    assert_equal [ @other_one.id ], CampfireLine.find(json.dig("message", "id")).mentions.pluck(:mentioned_user_id)
    mention = Nokogiri::HTML5.fragment(json.dig("message", "corps_html")).at_css("a[data-mention]")
    assert_equal "@Julie", mention.text
  end

  test "@canal prévient les membres du salon et se surligne ; une personne hors projet n'est pas citée" do
    assert_difference -> { Notification.where(recipient: @other_one, kind: "mention").count }, 1 do
      assert_no_difference -> { Notification.where(recipient: @outside).count } do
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

    patch "/api/v1/recordings/#{@channel.id}/lines/#{id}", params: { rich_body: "<p>Rendez-vous <strong>10 h</strong></p>" }, headers: ORIGIN, as: :json
    assert_response :success
    row = CampfireLine.find(id)
    assert_includes row.rich_body.to_s, "<strong>10 h</strong>"
    assert_equal "Rendez-vous 10 h", row.body
  end

  test "un message vide ne part pas, même riche" do
    ecrire(rich_body: "<p><br></p>")
    assert_response :unprocessable_content
    assert_equal "body_required", json.dig("error", "code")
  end

  test "les mentionnables d'un salon : @canal, puis les membres du projet ; personne d'autre" do
    get "/api/v1/my/messaging/channels/#{@channel.id}/mentionables"
    assert_response :success
    items = json["mentionnables"]
    assert_equal "canal", items.first["genre"]
    assert_equal "canal", items.first["inserer"]
    assert_equal 2, items.first["nombre"]
    assert_includes items.map { _1["inserer"] }, "Julie"
    assert_not_includes items.map { _1["nom"] }, @outside.display_name
  end

  test "les mentionnables d'un ping : ses participants ; celui d'autrui et un autre hub sont des 404" do
    conv = PingConversation.one_on_one(hub: @hub, users: [ @me, @other_one ])
    get "/api/v1/my/messaging/pings/#{conv.id}/mentionables"
    assert_response :success
    assert_includes json["mentionnables"].map { _1["inserer"] }, "Julie"
    assert_not_includes json["mentionnables"].map { _1["inserer"] }, "Hors"
    assert_not(json["mentionnables"].any? { _1["genre"] == "canal" })

    other_conv = PingConversation.one_on_one(hub: @hub, users: [ @other_one, @outside ])
    get "/api/v1/my/messaging/pings/#{other_conv.id}/mentionables"
    assert_response :not_found

    elsewhere = hubs(:catalunya)
    Membership.find_or_create_by!(user: @me, hub: elsewhere) { |m| m.role = "member" }
    get "/api/v1/my/messaging/channels/#{@channel.id}/mentionables", headers: { "X-Hub-Id" => elsewhere.id.to_s }
    assert_response :not_found
  end

  test "les membres d'un salon : les humains du projet, par nom, avec leur présence ; personne d'autre" do
    get "/api/v1/my/messaging/channels/#{@channel.id}/members"
    assert_response :success
    members = json["membres"]
    assert_equal [ @other_one.id, @me.id ].sort, members.map { _1["id"] }.sort
    assert_equal members.map { I18n.transliterate(_1["name"]).downcase }.sort, members.map { I18n.transliterate(_1["name"]).downcase }
    assert_not_includes members.map { _1["id"] }, @outside.id
    assert_not_includes members.map { _1["id"] }, User.nova.id
    assert(members.find { _1["id"] == @me.id }["moi"])
    assert members.all? { _1.key?("en_ligne") }
  end

  test "un salon dont je ne suis pas membre ne livre pas sa liste de membres" do
    foreign = Current.set(user: @other_one, hub: @hub) do
      p = Project.create!(hub: @hub, name: "Compta", kind: "circle", creator: @other_one, access: "invite_only")
      p.project_memberships.create!(user: @other_one)
      p.install_tool!(kind: "campfire", name: "Chat", creator: @other_one).root_recording
    end
    get "/api/v1/my/messaging/channels/#{foreign.id}/mentionables"
    assert_response :not_found
    get "/api/v1/my/messaging/channels/#{foreign.id}/members"
    assert_response :not_found
  end

  test "la porte v1 des mentions rend la même pièce qu'avant" do
    get mentions_path(campfire_id: @channel.id)
    assert_response :success
    assert_includes response.body, "@canal"
    assert_includes response.body, "@Julie"
    assert_not_includes response.body, "Hors Projet"
  end

  # Relecture sécurité de #24 : une pièce sans sgid dont l'adresse n'est ni web
  # ni du stockage faisait lever le rendu, et tout le salon tombait en 500.
  TRAP = '<action-text-attachment url="javascript:alert(1)" content-type="image/png"></action-text-attachment>'

  test "une pièce douteuse est retirée à l'écriture, par toutes les portes" do
    ecrire(rich_body: "<p>Avant</p>#{TRAP}<p>après</p>")
    assert_response :created
    id = json.dig("message", "id")
    assert_not_includes CampfireLine.find(id).rich_body.body.to_html, "javascript"
    assert_includes json.dig("message", "corps_html"), "après"

    patch "/api/v1/recordings/#{@channel.id}/lines/#{id}", params: { rich_body: "<p>Encore</p>#{TRAP}" }, headers: ORIGIN, as: :json
    assert_response :success
    assert_not_includes CampfireLine.find(id).rich_body.body.to_html, "javascript"

    conv = PingConversation.one_on_one(hub: @hub, users: [ @me, @other_one ])
    post "/api/v1/my/messaging/pings/#{conv.id}/messages", params: { rich_body: "<p>En direct</p>#{TRAP}" }, headers: ORIGIN, as: :json
    assert_response :created
    assert_not_includes PingMessage.find(json.dig("message", "id")).rich_body.body.to_html, "javascript"
  end

  test "une pièce de contenu qui en cache une autre est retirée ; un filet seul reste" do
    gigogne = '<action-text-attachment content-type="text/html" content="&lt;action-text-attachment url=&quot;javascript:alert(7)&quot; content-type=&quot;image/png&quot;&gt;&lt;/action-text-attachment&gt;"></action-text-attachment>'
    ecrire(rich_body: "<p>Gigogne</p>#{gigogne}")
    assert_response :created
    assert_not_includes CampfireLine.find(json.dig("message", "id")).rich_body.body.to_html, "javascript"


    rule = '<action-text-attachment content-type="text/html" content="&lt;hr&gt;"></action-text-attachment>'
    ecrire(rich_body: "<p>Avec un filet</p>#{rule}")
    assert_includes CampfireLine.find(json.dig("message", "id")).rich_body.body.to_html, 'content="&lt;hr&gt;"'
  end

  test "une image d'adresse web et une pièce dont le sgid se résout restent" do
    image = '<action-text-attachment url="https://exemple.org/pomme.png" content-type="image/png"></action-text-attachment>'
    ecrire(rich_body: "<p>Regarde</p>#{image}")
    assert_includes CampfireLine.find(json.dig("message", "id")).rich_body.body.to_html, "https://exemple.org/pomme.png"

    sgid = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("pommes"), filename: "pommes.txt", content_type: "text/plain").attachable_sgid
    ecrire(rich_body: "<p>Avec</p><action-text-attachment sgid=\"#{sgid}\"></action-text-attachment>")
    assert_includes CampfireLine.find(json.dig("message", "id")).rich_body.body.to_html, sgid
  end

  test "une ligne déjà piégée en base ne rend pas le salon illisible, dans l'API" do
    ecrire(rich_body: "<p>Piégée</p>")
    row = CampfireLine.find(json.dig("message", "id"))
    ActionText::RichText.where(record: row).update_all(body: "<div class=\"trix-content\"><p>Piégée</p>#{TRAP}</div>")
    conv = PingConversation.one_on_one(hub: @hub, users: [ @me, @other_one ])
    post "/api/v1/my/messaging/pings/#{conv.id}/messages", params: { rich_body: "<p>Ping piégé</p>" }, headers: ORIGIN, as: :json
    message = PingMessage.find(json.dig("message", "id"))
    ActionText::RichText.where(record: message).update_all(body: "<div><p>Ping piégé</p>#{TRAP}</div>")

    get "/api/v1/my/messaging/channels/#{@channel.id}"
    assert_response :success
    assert(json["messages"].any? { _1["corps_html"].to_s.include?("Piégée") })
    get "/api/v1/my/messaging/pings/#{conv.id}"
    assert_response :success
    assert(json["messages"].any? { _1["corps_html"].to_s.include?("Ping piégé") })
  end
end
