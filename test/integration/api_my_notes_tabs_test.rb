require "test_helper"

# v2 : « Mes notes » en React (`/app/notes`), les gestes des onglets par l'API
# (`/api/v1/my/notes/tabs`), comme ceux de la v1 `NotesController` : créer,
# renommer, écrire, supprimer (jamais la dernière), réordonner. Toujours parmi
# MES notes de CE hub : celle d'un autre, ou d'un autre hub, est un 404.
# Personnes fictives.
class ApiMyNotesTabsTest < ActionDispatch::IntegrationTest
  BASE = "/api/v1/my/notes".freeze
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @first = Note.pad_for(@user, @hub)
  end

  def json = JSON.parse(response.body)
  def titles = Note.tabs_for(@user, @hub).map(&:title)

  test "create: a new tab at the end, named by default or as asked" do
    post "#{BASE}/tabs", headers: ORIGIN, as: :json
    assert_response :created
    assert_equal "Nouvelle note", json.dig("note", "title")
    post "#{BASE}/tabs", params: { title: "  Pépinière  " }, headers: ORIGIN, as: :json
    assert_equal [ "Mes notes", "Nouvelle note", "Pépinière" ], titles
  end

  test "rename and write: the title is squished and cut, a blank one refused, the body saved" do
    patch "#{BASE}/tabs/#{@first.id}", params: { title: "  Idées   de  haies " }, headers: ORIGIN, as: :json
    assert_response :success
    assert_equal "Idées de haies", json.dig("note", "title")
    patch "#{BASE}/tabs/#{@first.id}", params: { title: "x" * 80 }, headers: ORIGIN, as: :json
    assert_equal 60, @first.reload.title.length

    patch "#{BASE}/tabs/#{@first.id}", params: { title: "   " }, headers: ORIGIN, as: :json
    assert_response :unprocessable_content
    assert_equal "title_blank", json.dig("error", "code")
    assert_equal 60, @first.reload.title.length

    patch "#{BASE}/tabs/#{@first.id}", params: { body: "<p>Commander du BRF</p>" }, headers: ORIGIN, as: :json
    assert_includes @first.reload.body.to_plain_text, "BRF"
  end

  test "delete: another tab goes, the last one stays" do
    second = Note.add_tab!(@user, @hub, title: "Pépinière")
    delete "#{BASE}/tabs/#{second.id}", headers: ORIGIN, as: :json
    assert_response :success
    assert_equal [ @first.id ], json["tabs"].map { _1["id"] }

    delete "#{BASE}/tabs/#{@first.id}", headers: ORIGIN, as: :json
    assert_response :unprocessable_content
    assert_equal "last_note", json.dig("error", "code")
    assert Note.exists?(@first.id)
  end

  test "move: the row is renumbered in the new order" do
    second = Note.add_tab!(@user, @hub, title: "B")
    third = Note.add_tab!(@user, @hub, title: "C")
    patch "#{BASE}/tabs/#{third.id}/move", params: { position: 0 }, headers: ORIGIN, as: :json
    assert_response :success
    assert_equal [ third.id, @first.id, second.id ], json["tabs"].map { _1["id"] }
    assert_equal [ 0, 1, 2 ], json["tabs"].map { _1["position"] }
  end

  test "someone else's note, or mine in another hub, is not found and stays untouched" do
    theirs = Note.pad_for(users(:two), @hub)
    elsewhere = Note.add_tab!(@user, hubs(:catalunya), title: "Ailleurs")
    [ theirs, elsewhere ].each do |note|
      patch "#{BASE}/tabs/#{note.id}", params: { title: "Pris" }, headers: ORIGIN, as: :json
      assert_response :not_found
      delete "#{BASE}/tabs/#{note.id}", headers: ORIGIN, as: :json
      assert_response :not_found
      patch "#{BASE}/tabs/#{note.id}/move", params: { position: 0 }, headers: ORIGIN, as: :json
      assert_response :not_found
      assert Note.exists?(note.id)
      assert_not_equal "Pris", note.reload.title
    end
  end

  test "a write from another origin is refused" do
    post "#{BASE}/tabs", headers: { "Origin" => "https://ailleurs.exemple.org" }, as: :json
    assert_response :forbidden
    assert_equal [ "Mes notes" ], titles
  end

  test "the body comes back sanitized, in the list and in each tab" do
    @first.update!(body: %(<p>BRF <img src="x" onerror="alert(1)"><a href="javascript:alert(2)">lien</a></p><script>alert(3)</script>))
    get BASE
    assert_response :success
    [ json.dig("note", "body"), json["tabs"].first["body"] ].each do |html|
      assert_includes html, "BRF"
      assert_no_match(/onerror|javascript:|<script/, html)
    end
  end
end
