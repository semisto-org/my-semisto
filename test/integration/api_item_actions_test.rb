require "test_helper"

# Les gestes ••• communs à tout élément (GET /recordings/:id/gestures) : le
# serveur dit ce que la personne peut faire, avec les mêmes prédicats que le ••• de la v1.
class ApiItemActionsTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)   # admin de wallonie
    @other_one = users(:two)  # membre de wallonie
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @target = Project.create!(hub: @hub, name: "Verger d'Erpent", kind: "circle", creator: @user)
    @target.project_memberships.create!(user: @user)
    @board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    @message = Recording.compose!(bucket: @project, creator: @user, parent: @board,
                                  recordable: Message.new, title: "Point météo")
    @auth = auth_for(@user)
  end

  def auth_for(user, hub: @hub)
    token = ApiToken.create!(user: user, hub: hub, name: "test-#{SecureRandom.hex(3)}", scopes: %w[projecto])
    { "Authorization" => "Bearer #{token.raw_token}" }
  end

  def json = JSON.parse(response.body)

  test "un message d'un projet où l'on écrit offre tous les gestes" do
    get "/api/v1/recordings/#{@message.id}/gestures", headers: @auth, as: :json
    assert_response :success
    assert json["writable"]
    assert json["movable"]
    assert json["copyable"]
    assert json["spotlightable"]
    assert_not json["spotlighted"]
    assert json["shareable"]
    assert_nil json["public_link"]
    assert_includes json["destinations"].map { |d| d["id"] }, @target.id
    assert_not_includes json["destinations"].map { |d| d["id"] }, @project.id
  end

  test "un fichier d'un coffre offre déplacer, signet et le fil, mais pas de lien public (le rendu public ne lit pas les fichiers)" do
    vault = @project.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    file = Recording.compose!(bucket: @project, creator: @user, parent: vault, recordable: Upload.new, title: "avatar.png")
    file.recordable.file.attach(io: File.open(Rails.root.join("test/fixtures/files/avatar.png")), filename: "avatar.png", content_type: "image/png")
    get "/api/v1/recordings/#{file.id}/gestures", headers: @auth, as: :json
    assert_response :success
    assert json["writable"]
    assert json["movable"]
    assert_not json["copyable"], "« Copier » n'est offert qu'aux messages, documents et cartes"
    assert_not json["shareable"], "offrir le partage enverrait un lien qui répond 404 chez le destinataire"
    assert_nil json["public_link"]
    assert_equal false, json["bookmarked"]
    assert_includes json["destinations"].map { |d| d["id"] }, @target.id
  end

  test "un document d'un coffre offre les gestes de la page (déplacer, copier, lien public, signet) ; le lien public n'est pas offert à un lecteur" do
    vault = @project.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    doc = Recording.compose!(bucket: @project, creator: @user, parent: vault,
                             recordable: Document.new, title: "Charte du jardin")
    get "/api/v1/recordings/#{doc.id}/gestures", headers: @auth, as: :json
    assert_response :success
    assert json["writable"]
    assert json["movable"]
    assert json["copyable"]
    assert json["shareable"]
    assert_equal false, json["bookmarked"]
    assert_includes json["destinations"].map { |d| d["id"] }, @target.id
    assert_not_includes json["destinations"].map { |d| d["id"] }, @project.id

    @project.update!(access: "invite_only")
    get "/api/v1/recordings/#{doc.id}/gestures", headers: auth_for(@other_one), as: :json
    assert_response :success
    assert_not json["shareable"], "un lecteur ne propose pas le lien public"
  end

  test "l'Agenda du hub (le QG) est la première destination, signalé hq" do
    hq = @hub.ensure_hq!(@user)
    get "/api/v1/recordings/#{@message.id}/gestures", headers: @auth, as: :json
    assert_response :success
    assert_equal [ hq.id, true ], json["destinations"].first.values_at("id", "hq")
    assert_includes json["destinations"].map { |d| d["id"] }, @target.id
    assert_equal [ false ], json["destinations"].drop(1).map { |d| d["hq"] }.uniq
  end

  test "le signet (celui de la barre de la v1) se pose, se lit et se retire, y compris sur un projet qu'on ne fait que lire" do
    get "/api/v1/recordings/#{@message.id}/gestures", headers: @auth, as: :json
    assert_equal false, json["bookmarked"]

    post "/api/v1/recordings/#{@message.id}/bookmark", headers: @auth, as: :json
    assert_response :created
    get "/api/v1/recordings/#{@message.id}/gestures", headers: @auth, as: :json
    assert_equal true, json["bookmarked"]
    assert @message.reload.bookmarked?(@user)
    # Le signet est à moi : celui d'une autre personne ne se lit pas ici.
    get "/api/v1/recordings/#{@message.id}/gestures", headers: auth_for(@other_one), as: :json
    assert_equal false, json["bookmarked"]

    delete "/api/v1/recordings/#{@message.id}/bookmark", headers: @auth, as: :json
    assert_response :success
    get "/api/v1/recordings/#{@message.id}/gestures", headers: @auth, as: :json
    assert_equal false, json["bookmarked"]

    # Lecture seule : la v1 tolère le signet, et rien d'autre.
    @project.update!(access: "invite_only")
    @project.project_memberships.where(user: @other_one).destroy_all
    get "/api/v1/recordings/#{@message.id}/gestures", headers: auth_for(@other_one), as: :json
    assert_response :success
    assert_not json["writable"]
    assert_equal false, json["bookmarked"]
  end

  test "le lien public et la mise en avant se lisent après coup" do
    post "/api/v1/recordings/#{@message.id}/public_link", params: { include_comments: true }, headers: @auth, as: :json
    post "/api/v1/recordings/#{@message.id}/spotlight", headers: @auth, as: :json
    get "/api/v1/recordings/#{@message.id}/gestures", headers: @auth, as: :json
    assert json["spotlighted"]
    assert_equal @message.reload.public_link.token, json.dig("public_link", "token")
    assert json.dig("public_link", "active")
    assert_includes json["events"].map { |e| e["action"] }, "spotlighted"
  end

  test "un projet sur invitation se lit sans qu'aucun geste soit offert à qui n'en est pas membre" do
    @project.update!(access: "invite_only")
    @project.project_memberships.where(user: @other_one).destroy_all
    get "/api/v1/recordings/#{@message.id}/gestures", headers: auth_for(@other_one), as: :json
    assert_response :success
    assert_not json["writable"]
    assert_not json["movable"]
    assert_not json["copyable"]
    assert_not json["spotlightable"]
    assert_not json["shareable"]
    assert_empty json["destinations"]
    assert_nil json["public_link"]
  end

  test "un lien cloud ne propose pas de lien public : le rendu public ne le connaît pas" do
    vault = @project.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    link = Recording.compose!(bucket: @project, creator: @user, parent: vault,
                              recordable: CloudLink.new(url: "https://exemple.test/tableur"), title: "Le tableur")
    get "/api/v1/recordings/#{link.id}/gestures", headers: @auth, as: :json
    assert_response :success
    assert json["writable"]
    assert_not json["shareable"], "ne pas proposer un partage dont l'URL répondra 404 à celui qui la reçoit"
    assert_nil json["public_link"]
  end

  test "« Prévenus » n'est pas offert à qui ne peut pas écrire (la v1 n'affiche pas les abonnés en lecture seule)" do
    Notification.create!(recipient: @other_one, recording: @message, actor: @user, hub: @hub, kind: "mention")
    @project.update!(access: "invite_only")
    @project.project_memberships.where(user: @other_one).destroy_all
    get "/api/v1/recordings/#{@message.id}/gestures", headers: auth_for(@other_one), as: :json
    assert_response :success
    assert_not json["writable"]
    assert_nil json["notified"]
  end

  test "un élément archivé et mis en avant offre de retirer la mise en avant, sans offrir de la poser" do
    # L'archivage lève la mise en avant (modèle) : on pose l'état résiduel à la
    # main (lignes d'avant la règle, importées) pour lire ce que l'API en dit.
    @message.update_columns(status: "archived", archived_at: Time.current, spotlighted_at: Time.current, spotlighted_by_id: @user.id)
    get "/api/v1/recordings/#{@message.id}/gestures", headers: @auth, as: :json
    assert_response :success
    assert json["spotlighted"]
    assert json["unspotlightable"]
    assert_not json["spotlightable"]
  end

  test "le journal n'a pas de ligne « commented » et « Prévenus » nomme ceux qui l'ont été" do
    @message.record_event!(actor: @user, action: "commented")
    Notification.create!(recipient: @other_one, recording: @message, actor: @user, hub: @hub, kind: "mention")
    assert_equal [ @other_one.display_name ], @message.notified_users.map(&:display_name)
    get "/api/v1/recordings/#{@message.id}/gestures", headers: @auth, as: :json
    assert_not_includes json["events"].map { |e| e["action"] }, "commented"
    assert_equal @message.notified_users.map(&:display_name), json["notified"]
  end

  test "une page de Playbook en brouillon : 403 et aucun journal pour un membre non éditeur" do
    @hub.ensure_hq!(@user)
    chapter = PlaybookChapter.compose!(hub: @hub, creator: @user, title: "Notre gouvernance")
    draft = PlaybookPage.compose!(chapter, creator: @user, title: "Rôles en chantier", body: "<p>À écrire</p>")
    get "/api/v1/recordings/#{draft.id}/gestures", headers: auth_for(@other_one), as: :json
    assert_response :forbidden
    assert_equal "forbidden", json.dig("error", "code")
    assert_nil json["events"]
    get "/api/v1/recordings/#{draft.id}/gestures", headers: @auth, as: :json
    assert_response :success
  end

  test "en prise d'identité, le lien public n'est pas offert" do
    @user.update!(superadmin: true)
    @project.project_memberships.create!(user: @other_one)
    sign_in_as @user
    post switch_hub_path(@hub)
    get "/api/v1/recordings/#{@message.id}/gestures"
    assert json["shareable"]
    post network_impersonations_path, params: { user_id: @other_one.id, hub_id: @hub.id }
    get "/api/v1/recordings/#{@message.id}/gestures"
    assert_response :success
    assert json["writable"]
    assert_not json["shareable"]
  end

  test "un élément d'un autre hub reste introuvable" do
    get "/api/v1/recordings/#{@message.id}/gestures", headers: auth_for(@user, hub: hubs(:catalunya)), as: :json
    assert_response :not_found
  end
end
