require "test_helper"

# « Mes notes » v2 ne réécrit pas une note v1 qu'elle ne sait pas garder :
# cases à cocher (Lexxy, `li role="checkbox" aria-checked`) et pièces jointes.
# L'écran la reçoit en lecture (`editable_here: false` + `html`) ; l'écriture
# du contenu par le cookie de session est refusée (422 not_editable_here),
# et la note sort intacte. Un client à jeton garde la main. Personnes fictives.
class ApiMyNotesV1MarkupTest < ActionDispatch::IntegrationTest
  BASE = "/api/v1/my/notes".freeze
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @pad = Note.pad_for(@user, @hub)
    blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("plan"), filename: "plan.txt", content_type: "text/plain")
    @pad.update!(body: <<~HTML)
      <p>Avant l'hiver</p>
      <ul><li role="checkbox" aria-checked="true">Pailler les buttes</li><li role="checkbox" aria-checked="false">Tailler les haies</li></ul>
      <action-text-attachment sgid="#{blob.attachable_sgid}"></action-text-attachment>
    HTML
    @before = @pad.reload.body.body.to_html
  end

  def json = JSON.parse(response.body)
  def tab(id) = json["tabs"].find { _1["id"] == id }

  test "a note with v1 checklists or attachments is not editable here; a plain one is" do
    plain = Note.add_tab!(@user, @hub, title: "Simple")
    plain.update!(body: "<p>Commander du BRF</p>")

    get BASE, as: :json
    assert_response :success
    refute tab(@pad.id)["editable_here"]
    assert_includes tab(@pad.id)["html"], "Pailler les buttes"
    assert tab(plain.id)["editable_here"]
    assert_nil tab(plain.id)["html"]
  end

  test "checklist alone, attachment alone: each one is enough" do
    @pad.update!(body: %(<ul><li role="checkbox" aria-checked="false">Semer</li></ul>))
    refute @pad.reload.editable_in_app?
    blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("x"), filename: "x.txt", content_type: "text/plain")
    @pad.update!(body: %(<p>Voir :</p><action-text-attachment sgid="#{blob.attachable_sgid}"></action-text-attachment>))
    refute @pad.reload.editable_in_app?
    @pad.update!(body: "<p>Rien de spécial</p><ul><li>une liste</li></ul>")
    assert @pad.reload.editable_in_app?
  end

  test "editable only inside the editor's allow-list (riche.ts): everything else is read-only" do
    plain = [
      "<p>Du <strong>gras</strong>, de l'<em>italique</em>, <s>barré</s>, <u>souligné</u></p>",
      %(<h2>Titre</h2><blockquote>Citation</blockquote><pre><code>code</code></pre><ol><li>un</li></ol>),
      %(<p><a href="https://exemple.org/haies">un lien</a> et <a href="mailto:lea@exemple.org">un mail</a></p>),
      # Les classes de thème que Lexxy enregistre ne font que répéter la balise.
      %(<p><strong class="lexxy-content__bold">gras</strong> <em class="lexxy-content__italic">italique</em></p>),
      %(<p><s class="lexxy-content__strikethrough">barré</s> <u class="lexxy-content__underline">souligné</u></p>),
      %(<ul><li>un<ul><li class="lexxy-nested-listitem">sous</li></ul></li></ul>),
      %(<p><strong class="lexxy-content__bold lexxy-content__italic">les deux</strong></p>)
    ]
    plain.each do |html|
      @pad.update!(body: html)
      assert @pad.reload.editable_in_app?, "should stay editable: #{html}"
    end

    v1_only = {
      "table" => "<table><tbody><tr><td>Pommier</td><td>3</td></tr></tbody></table>",
      "highlight" => %(<p>Un <mark style="background-color: yellow">surlignage</mark></p>),
      "code language" => %(<pre data-language="ruby">puts 1</pre>),
      "h5" => "<h5>Petit titre</h5>",
      "sub/sup" => "<p>CO<sub>2</sub> et m<sup>2</sup></p>",
      "style" => %(<p style="text-align: center">centré</p>),
      "class" => %(<p class="lead">intro</p>),
      "lexxy highlight class" => %(<p><mark class="lexxy-content__highlight">surligné</mark></p>),
      "highlight class on a kept tag" => %(<p><strong class="lexxy-content__highlight">surligné</strong></p>),
      "visual class mixed with another" => %(<p><strong class="lexxy-content__bold lead">gras</strong></p>),
      "visual class plus style" => %(<p><strong class="lexxy-content__bold" style="color: red">gras</strong></p>),
      "unsafe link" => %(<p><a href="javascript:alert(1)">piège</a></p>),
      "link attribute" => %(<p><a href="https://exemple.org" target="_blank">ailleurs</a></p>)
    }
    v1_only.each do |what, html|
      @pad.update!(body: html)
      refute @pad.reload.editable_in_app?, "#{what} should be read-only: #{html}"
    end
  end

  test "a table, a highlight or a code language is refused to the screen and survives" do
    @pad.update!(body: %(<table><tbody><tr><td>Pommier</td></tr></tbody></table><p><mark style="background-color: yellow">vu</mark></p><pre data-language="ruby">x</pre>))
    before = @pad.reload.body.body.to_html
    put BASE, params: { id: @pad.id, body: "<p>Pommier vu x</p>" }, headers: ORIGIN, as: :json
    assert_response :unprocessable_content
    assert_equal "not_editable_here", json.dig("error", "code")
    assert_equal before, @pad.reload.body.body.to_html
  end

  test "the screen session cannot overwrite it, by either door, and the note survives" do
    put BASE, params: { id: @pad.id, body: "<p>Avant l'hiver tapé</p>" }, headers: ORIGIN, as: :json
    assert_response :unprocessable_content
    assert_equal "not_editable_here", json.dig("error", "code")
    assert_equal @pad.id, json.dig("error", "id")

    patch "#{BASE}/tabs/#{@pad.id}", params: { body: "<p>écrasé</p>" }, headers: ORIGIN, as: :json
    assert_response :unprocessable_content
    assert_equal "not_editable_here", json.dig("error", "code")

    assert_equal @before, @pad.reload.body.body.to_html
    assert_equal 1, @pad.body.body.attachments.size
    assert_includes @pad.body.body.to_html, %(aria-checked="true")
  end

  test "renaming it stays possible from the screen" do
    patch "#{BASE}/tabs/#{@pad.id}", params: { title: "Hiver" }, headers: ORIGIN, as: :json
    assert_response :success
    assert_equal "Hiver", @pad.reload.title
    assert_equal @before, @pad.body.body.to_html
  end

  test "a token client still writes what it sends" do
    token = ApiToken.create!(user: @user, hub: @hub, name: "test-#{SecureRandom.hex(3)}", scopes: %w[projecto])
    put BASE, params: { id: @pad.id, body: "<p>Remplacé</p>" }, headers: { "Authorization" => "Bearer #{token.raw_token}" }, as: :json
    assert_response :success
    assert_equal "Remplacé", @pad.reload.body.to_plain_text.strip
  end
end
