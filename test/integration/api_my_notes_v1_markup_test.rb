require "test_helper"

# « Mes notes » v2 garde TOUT ce que l'éditeur de l'app sait relire et renvoyer :
# cases à cocher (Lexxy, `li role="checkbox" aria-checked`), fichiers joints,
# tableaux et surlignage. Une note qui en porte est modifiable (`editable_here`),
# sort avec ses pièces (`<action-text-attachment sgid>`) et se réécrit sans perte.
# Ce que l'éditeur ne sait pas garder (alignement, langage d'un bloc de code,
# exposants, pièce qui n'est pas un fichier…) reste en lecture : l'écran de
# session est refusé en 422 not_editable_here et la note sort intacte. Les
# pièces sont triées à l'écriture : fichier envoyé par une autre personne ou dans
# un autre hub refusé en 422, sgid étranger retiré. Personnes fictives.
class ApiMyNotesV1MarkupTest < ActionDispatch::IntegrationTest
  BASE = "/api/v1/my/notes".freeze
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @user = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @pad = Note.pad_for(@user, @hub)
    @blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("plan"), filename: "plan.txt", content_type: "text/plain")
    @pad.update!(body: <<~HTML)
      <p>Avant l'hiver</p>
      <ul><li role="checkbox" aria-checked="true">Pailler les buttes</li><li role="checkbox" aria-checked="false">Tailler les haies</li></ul>
      <action-text-attachment sgid="#{@blob.attachable_sgid}"></action-text-attachment>
      <table><tbody><tr><th>Arbre</th><th>Nombre</th></tr><tr><td>Pommier</td><td>3</td></tr></tbody></table>
      <p><mark style="color: var(--highlight-1); background-color: var(--highlight-bg-1)">à surveiller</mark></p>
    HTML
    @before = @pad.reload.body.body.to_html
  end

  def json = JSON.parse(response.body)
  def tab(id) = json["tabs"].find { _1["id"] == id }
  def records(note) = note.reload.body.body.attachments.map { _1.attachable.filename.to_s }

  def sending(user: @user, hub: @hub, name: "carte.txt", bytes: "carte du verger")
    blob = ApiDirectUpload.reserve!(user: user, hub: hub, filename: name, byte_size: bytes.bytesize,
                                    checksum: OpenSSL::Digest::MD5.base64digest(bytes), content_type: "text/plain")
    blob.upload(StringIO.new(bytes))
    blob.signed_id
  end

  test "checklists, attached file, table and highlight: the note is editable and comes out with all of it" do
    get BASE, as: :json
    assert_response :success
    assert tab(@pad.id)["editable_here"]
    assert_nil tab(@pad.id)["html"]
    source = Nokogiri::HTML5.fragment(tab(@pad.id)["body"])
    assert_equal %w[true false], source.css("li[role=checkbox]").map { _1["aria-checked"] }
    assert_equal "plan.txt", source.at_css("action-text-attachment[sgid]")["filename"]
    assert_equal "4", source.at_css("action-text-attachment")["filesize"]
    assert_nil source.at_css("action-text-attachment")["content"]
    assert_equal [ "Pommier", "3" ], source.css("td").map(&:text)
    # La couleur du thème de l'éditeur v1 sort telle quelle (l'assainisseur l'effacerait).
    assert_equal "color: var(--highlight-1); background-color: var(--highlight-bg-1)", source.at_css("mark")["style"]
  end

  test "what the editor sends back, saved as read, loses nothing" do
    get BASE, as: :json
    body = tab(@pad.id)["body"]
    put BASE, params: { id: @pad.id, body: body }, headers: ORIGIN, as: :json
    assert_response :success
    @pad.reload
    assert_equal [ "plan.txt" ], records(@pad)
    html = @pad.body.body.to_html
    assert_includes html, %(<li role="checkbox" aria-checked="true">Pailler les buttes</li>)
    assert_includes html, "<th>Arbre</th>"
    assert_includes html, "<mark"
    assert_includes html, "à surveiller"
    assert @pad.editable_in_app?
  end

  test "a ticked task, a new file and a removed file are saved together" do
    get BASE, as: :json
    body = tab(@pad.id)["body"].sub(%(aria-checked="false"), %(aria-checked="true"))
    put BASE, params: { id: @pad.id, body: body + %(<action-text-attachment signed-id="#{sending}" filename="carte.txt"></action-text-attachment>) },
              headers: ORIGIN, as: :json
    assert_response :success
    assert_equal %w[plan.txt carte.txt], records(@pad)
    assert_equal %w[true true], Nokogiri::HTML5.fragment(@pad.body.body.to_html).css("li[role=checkbox]").map { _1["aria-checked"] }

    put BASE, params: { id: @pad.id, body: "<p>Sans fichier</p>" }, headers: ORIGIN, as: :json
    assert_response :success
    assert_equal [], records(@pad)
  end

  test "a file that is not mine, from another hub, never sent, or a foreign sgid: refused or removed, never attached" do
    put BASE, params: { id: @pad.id, body: %(<p>x</p><action-text-attachment signed-id="#{sending(user: @other_one)}"></action-text-attachment>) }, headers: ORIGIN, as: :json
    assert_response :unprocessable_content
    assert_equal "invalid_signed_id", json.dig("error", "code")

    put BASE, params: { id: @pad.id, body: %(<p>x</p><action-text-attachment signed-id="#{sending(hub: hubs(:catalunya))}"></action-text-attachment>) }, headers: ORIGIN, as: :json
    assert_response :unprocessable_content
    assert_equal "invalid_signed_id", json.dig("error", "code")

    empty = ApiDirectUpload.reserve!(user: @user, hub: @hub, filename: "x.txt", byte_size: 3, checksum: OpenSSL::Digest::MD5.base64digest("abc"), content_type: "text/plain")
    put BASE, params: { id: @pad.id, body: %(<p>x</p><action-text-attachment signed-id="#{empty.signed_id}"></action-text-attachment>) }, headers: ORIGIN, as: :json
    assert_response :unprocessable_content
    assert_equal "upload_incomplete", json.dig("error", "code")
    assert_equal @before, @pad.reload.body.body.to_html, "a refusal writes nothing"

    # The sgid of a file that is not in THIS note is dropped without a word.
    foreign = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("secret"), filename: "secret.txt", content_type: "text/plain")
    put BASE, params: { id: @pad.id, body: %(<p>ok</p><action-text-attachment sgid="#{foreign.attachable_sgid}"></action-text-attachment>) }, headers: ORIGIN, as: :json
    assert_response :success
    assert_equal [], records(@pad)

    # Another one's tab: 404.
    other = Note.add_tab!(@other_one, @hub, title: "Privée")
    put BASE, params: { id: other.id, body: "<p>volé</p>" }, headers: ORIGIN, as: :json
    assert_response :not_found
  end

  test "the same gates hold on the tab door (PATCH body)" do
    patch "#{BASE}/tabs/#{@pad.id}", params: { body: %(<p>x</p><action-text-attachment signed-id="#{sending(user: @other_one)}"></action-text-attachment>) }, headers: ORIGIN, as: :json
    assert_response :unprocessable_content
    assert_equal "invalid_signed_id", json.dig("error", "code")
    assert_equal @before, @pad.reload.body.body.to_html

    patch "#{BASE}/tabs/#{@pad.id}", params: { body: %(<p>ok</p><action-text-attachment signed-id="#{sending}" filename="carte.txt"></action-text-attachment>) }, headers: ORIGIN, as: :json
    assert_response :success
    assert_equal [ "carte.txt" ], records(@pad)
  end

  test "the v1 editor's own writes drop a sgid that resolves to nothing" do
    @pad.update!(body: %(<p>x</p><action-text-attachment sgid="pas-un-sgid"></action-text-attachment>))
    assert_equal [], records(@pad)
  end

  test "editable inside the editor's allow-list (riche.ts): checklists, tables, highlights, files, lexxy theme classes" do
    editable = [
      "<p>Du <strong>gras</strong>, de l'<em>italique</em>, <s>barré</s>, <u>souligné</u></p>",
      %(<h2>Titre</h2><blockquote>Citation</blockquote><pre><code>code</code></pre><ol><li>un</li></ol>),
      %(<p><a href="https://exemple.org/haies">un lien</a> et <a href="mailto:lea@exemple.org">un mail</a></p>),
      %(<p><strong class="lexxy-content__bold">gras</strong> <em class="lexxy-content__italic">italique</em></p>),
      %(<ul><li>un<ul><li class="lexxy-nested-listitem">sous</li></ul></li></ul>),
      %(<ul><li role="checkbox" aria-checked="true">fait</li></ul>),
      # Les tâches telles que Lexical les sérialise (notes_web_test).
      %(<ul __lexicallisttype="check"><li role="checkbox" tabindex="-1" aria-checked="true">Semer</li><li role="checkbox" tabindex="-1" aria-checked="false">Pailler</li></ul>),
      %(<table class="lexxy-content__table"><tbody><tr><th class="lexxy-content__table-cell--header">A</th><td colspan="2">b</td></tr></tbody></table>),
      %(<p><mark style="background-color: yellow">surlignage</mark></p>),
      %(<p><mark class="lexxy-content__highlight" style="color: var(--highlight-1)">surlignage</mark></p>),
      %(<p><mark class="lexxy-content__highlight">surlignage sans couleur</mark></p>),
      # Ce que Lexxy écrit vraiment : un numéro sur chaque ligne, le tableau dans une
      # figure de thème, le surlignage en mark + span de thème.
      %(<ul __lexicallisttype="check"><li value="1" role="checkbox" tabindex="-1" aria-checked="false">Semer</li><li value="2" role="checkbox" tabindex="-1" aria-checked="true">Pailler</li></ul>),
      %(<ol><li value="1">un</li><li value="2">deux</li></ol>),
      %(<figure class="lexxy-content__table-wrapper"><table class="lexxy-content__table"><tbody><tr><th class="lexxy-content__table-cell--header">A</th><td>b</td></tr></tbody></table></figure>),
      %(<p><mark><span class="lexxy-content__highlight">surlignage de Lexxy</span></mark></p>),
      "<h5>Petit titre</h5><h6>Plus petit</h6><hr>",
      "<p>CO<sub>2</sub> et m<sup>2</sup></p>"
    ]
    editable.each do |html|
      @pad.update!(body: html)
      assert @pad.reload.editable_in_app?, "should stay editable: #{html}"
    end
  end

  test "read-only: what the editor would strip" do
    v1_only = {
      "code language" => %(<pre data-language="ruby">puts 1</pre>),
      "style" => %(<p style="text-align: center">centré</p>),
      "class" => %(<p class="lead">intro</p>),
      "visual class mixed with another" => %(<p><strong class="lexxy-content__bold lead">gras</strong></p>),
      "unsafe link" => %(<p><a href="javascript:alert(1)">piège</a></p>),
      "link attribute" => %(<p><a href="https://exemple.org" target="_blank">ailleurs</a></p>),
      "unsafe highlight style" => %(<p><mark style="background-image: url(x)">x</mark></p>),
      "highlight on another class" => %(<p><mark class="autre">x</mark></p>),
      "list marker of another type" => %(<ul __lexicallisttype="bullet"><li>x</li></ul>),
      "checkbox with a wild tabindex" => %(<ul><li role="checkbox" tabindex="3" aria-checked="true">x</li></ul>),
      "role on a plain li" => %(<ul><li role="button">x</li></ul>),
      "checkbox without state" => %(<ul><li role="checkbox">x</li></ul>),
      "cell with a wild span" => %(<table><tbody><tr><td colspan="a">x</td></tr></tbody></table>),
      "figure of another class" => %(<figure class="autre"><table><tbody><tr><td>x</td></tr></tbody></table></figure>),
      "figure without a table" => %(<figure class="lexxy-content__table-wrapper"><p>x</p></figure>),
      "theme span outside a highlight" => %(<p><span class="lexxy-content__highlight">x</span></p>),
      "line number that is not a number" => %(<ol><li value="x">un</li></ol>),
      "table with a style" => %(<table style="width: 100%"><tbody><tr><td>x</td></tr></tbody></table>)
    }
    v1_only.each do |what, html|
      @pad.update!(body: html)
      refute @pad.reload.editable_in_app?, "#{what} should be read-only: #{html}"
    end
  end

  test "an editor-v1 horizontal rule (a piece that is not a file) keeps the note editable and comes back intact" do
    ActionText::RichText.where(record: @pad).update_all(body: %(<p>Avant</p><action-text-attachment content-type="application/vnd.actiontext.horizontal-divider" content="&lt;hr&gt;"></action-text-attachment>))
    assert @pad.reload.editable_in_app?
    get BASE, as: :json
    body = tab(@pad.id)["body"]
    assert_includes body, "horizontal-divider"
    put BASE, params: { id: @pad.id, body: body.sub("Avant", "Après") }, headers: ORIGIN, as: :json
    assert_response :success
    assert_equal 1, @pad.reload.body.body.attachments.size
    assert_includes @pad.body.body.to_html, "Après"
  end

  test "a note whose attachment the editor would drop (text/html divider, typeless remote image, relative img) is read-only and refused" do
    {
      "text/html divider" => %(<p>x</p><action-text-attachment content-type="text/html" content="&lt;hr&gt;"></action-text-attachment>),
      "remote image without an image type" => %(<p>x</p><action-text-attachment url="https://exemple.org/pomme.png" content-type="image"></action-text-attachment>),
      "remote image without a type" => %(<p>x</p><action-text-attachment url="https://exemple.org/pomme.png"></action-text-attachment>),
      "relative img" => %(<p>x</p><img src="pomme.png">),
      "data: img" => %(<p>x</p><img src="data:image/png;base64,AAAA">)
    }.each do |item, html|
      ActionText::RichText.where(record: @pad, name: "body").update_all(body: html)
      before = @pad.reload.body.body.to_html
      get BASE, as: :json
      assert_response :success
      assert_equal false, tab(@pad.id)["editable_here"], item
      put BASE, params: { id: @pad.id, body: "<p>écrasé</p>" }, headers: ORIGIN, as: :json
      assert_response :unprocessable_content, item
      assert_equal "not_editable_here", json.dig("error", "code"), item
      assert_equal before, @pad.reload.body.body.to_html, item
    end
  end

  test "a read-only note is refused to the screen session, by either door, and survives" do
    @pad.update!(body: %(<p style="text-align: center">centré</p><ul><li role="checkbox" aria-checked="true">fait</li></ul>))
    before = @pad.reload.body.body.to_html
    get BASE, as: :json
    refute tab(@pad.id)["editable_here"]
    assert_includes tab(@pad.id)["html"], "fait"

    put BASE, params: { id: @pad.id, body: "<p>écrasé</p>" }, headers: ORIGIN, as: :json
    assert_response :unprocessable_content
    assert_equal "not_editable_here", json.dig("error", "code")
    assert_equal @pad.id, json.dig("error", "id")

    patch "#{BASE}/tabs/#{@pad.id}", params: { body: "<p>écrasé</p>" }, headers: ORIGIN, as: :json
    assert_response :unprocessable_content
    assert_equal "not_editable_here", json.dig("error", "code")
    assert_equal before, @pad.reload.body.body.to_html
  end

  test "renaming a read-only note stays possible from the screen" do
    @pad.update!(body: %(<p style="text-align: center">centré</p>))
    before = @pad.reload.body.body.to_html
    patch "#{BASE}/tabs/#{@pad.id}", params: { title: "Hiver" }, headers: ORIGIN, as: :json
    assert_response :success
    assert_equal "Hiver", @pad.reload.title
    assert_equal before, @pad.body.body.to_html
  end

  test "a token client still writes what it sends" do
    token = ApiToken.create!(user: @user, hub: @hub, name: "test-#{SecureRandom.hex(3)}", scopes: %w[projecto])
    put BASE, params: { id: @pad.id, body: "<p>Remplacé</p>" }, headers: { "Authorization" => "Bearer #{token.raw_token}" }, as: :json
    assert_response :success
    assert_equal "Remplacé", @pad.reload.body.to_plain_text.strip
  end
end
