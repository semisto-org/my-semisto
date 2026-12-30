require "test_helper"
require "zip"

# v2 (C9) : Réglages du hub › Données (`/api/v1/my/hub/settings/exports`,
# `/trash`, `/emails`). Admins du hub seulement ; rien d'un autre hub ;
# l'archive ne sort que par un lien signé, nominatif et de 5 minutes.
class ApiMyHubDataTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  BASE = "/api/v1/my/hub/settings".freeze
  MEME_ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @admin = users(:one)
    @membre = users(:two)
    @hub = hubs(:wallonie)
    @autre_hub = hubs(:catalunya)
    sign_in_as @admin
    post switch_hub_path(@hub)
  end

  def body_json = JSON.parse(response.body)

  def project!(hub, name, title)
    project = Project.create!(hub: hub, name: name, kind: "circle", creator: @admin, access: "all_access")
    board = project.install_tool!(kind: "message_board", name: "Annonces", creator: @admin).root_recording
    message = Recording.compose!(bucket: project, creator: @admin, parent: board,
                                 recordable: Message.new(body: "<div>#{title}</div>"), title: title)
    [ project, message ]
  end

  def ready_export!(hub = @hub)
    project!(hub, "Verger Exemple", "Plan de plantation")
    export = hub.hub_exports.create!(requester: @admin)
    HubExportJob.perform_now(export.id)
    export.reload
  end

  def download_link(export)
    post "#{BASE}/exports/#{export.id}/download_link", headers: MEME_ORIGINE
    assert_response :created
    body_json.fetch("url")
  end

  test "un membre non admin : 403 partout, aucun export lancé" do
    sign_in_as @membre
    post switch_hub_path(@hub)
    %w[exports trash emails].each do |screen|
      get "#{BASE}/#{screen}"
      assert_response :forbidden, screen
    end
    assert_no_difference -> { HubExport.count } do
      post "#{BASE}/exports", headers: MEME_ORIGINE
    end
    assert_response :forbidden
  end

  test "la navigation : une section Données qui ouvre les trois écrans React" do
    get "#{BASE}/exports"
    assert_response :success
    data = body_json.dig("hub_settings_exports", "navigation").find { |g| g["cle"] == "data" }
    assert_equal({ "exports" => "/app/hub/settings/exports", "trash" => "/app/hub/settings/trash", "emails" => "/app/hub/settings/emails" },
                 data["entrees"].to_h { |e| [ e["cle"], e["url"] ] })
  end

  test "lancer, suivre : un seul export en vol, le job en file, rien d'un autre hub" do
    get "#{BASE}/exports"
    assert_equal [], body_json.dig("hub_settings_exports", "exports")
    assert_not body_json.dig("hub_settings_exports", "running")

    assert_enqueued_with(job: HubExportJob) do
      post "#{BASE}/exports", headers: MEME_ORIGINE
    end
    assert_response :accepted
    id = body_json.dig("export", "id")
    assert_equal "pending", body_json.dig("export", "status")
    assert_nil body_json.dig("export", "recordings"), "pas de compteur tant que l'export n'est pas prêt"
    assert_nil body_json.dig("export", "files")
    assert_equal @admin.display_name, body_json.dig("export", "requested_by")

    assert_no_difference -> { HubExport.count } do
      post "#{BASE}/exports", headers: MEME_ORIGINE
    end
    assert_response :unprocessable_content
    assert_equal "already_running", body_json.dig("error", "code")

    perform_enqueued_jobs
    get "#{BASE}/exports/#{id}"
    assert_response :success
    assert_equal "ready", body_json.dig("export", "status")
    assert body_json.dig("export", "downloadable")
    assert_equal HubExport.find(id).recordings_count, body_json.dig("export", "recordings")
    assert_kind_of Integer, body_json.dig("export", "files")

    elsewhere = @autre_hub.hub_exports.create!(requester: @admin)
    get "#{BASE}/exports/#{elsewhere.id}"
    assert_response :not_found
    post "#{BASE}/exports/#{elsewhere.id}/download_link", headers: MEME_ORIGINE
    assert_response :not_found
    get "#{BASE}/exports"
    assert_not_includes body_json.dig("hub_settings_exports", "exports").map { |e| e["id"] }, elsewhere.id
  end

  test "un export échoué le dit, sans rendre l'erreur brute" do
    @hub.hub_exports.create!(requester: @admin, status: "failed", error_message: "PG::Error Verger de Zoé Exemple", completed_at: Time.current)
    get "#{BASE}/exports"
    assert_equal "failed", body_json.dig("hub_settings_exports", "exports", 0, "status")
    assert_not_includes response.body, "Zoé Exemple"
  end

  test "télécharger : un lien signé de 5 minutes, à cette personne, pour cet export ; l'archive est un zip" do
    export = ready_export!
    get "#{BASE}/exports"
    ready = body_json.dig("hub_settings_exports", "exports").find { |e| e["id"] == export.id }
    assert_operator ready["recordings"], :>, 0
    assert_equal export.recordings_count, ready["recordings"]
    assert_kind_of Integer, ready["files"]
    url = download_link(export)
    assert_equal 300, body_json["expires_in"]
    assert_match %r{\Ahttp://www\.example\.com/api/v1/my/hub/settings/exports/#{export.id}/archive\?token=}, url

    get url
    assert_response :success
    assert_equal "application/zip", response.media_type
    assert_match(/\Aattachment;/, response.headers["Content-Disposition"])
    assert_equal "private, no-store", response.headers["Cache-Control"]
    assert_equal "PK".b, response.body.b[0, 2]
    Tempfile.create([ "export", ".zip" ]) do |f|
      f.binmode
      f.write(response.body)
      f.flush
      Zip::File.open(f.path) { |zip| assert zip.find_entry("index.html") }
    end

    # Sans jeton, ou un jeton altéré : refusé.
    get "#{BASE}/exports/#{export.id}/archive"
    assert_response :forbidden
    assert_equal "link_invalid", body_json.dig("error", "code")
    get "#{url}x"
    assert_response :forbidden

    # Le jeton d'un AUTRE admin du hub ne m'ouvre rien.
    memberships(:two_wallonie).update!(role: "admin")
    other_token = Api::V1::MyHubDataController.verifier.generate({ "e" => export.id, "u" => @membre.id }, expires_in: 5.minutes, purpose: :archive)
    get "#{BASE}/exports/#{export.id}/archive", params: { token: other_token }
    assert_response :forbidden

    # Le jeton d'un autre export ne vaut pas pour celui-ci.
    other = ready_export!
    get url.sub("/exports/#{export.id}/", "/exports/#{other.id}/")
    assert_response :forbidden

    # Après 5 minutes, le lien ne sert plus.
    travel 6.minutes do
      get url
      assert_response :forbidden
    end
  end

  test "un export périmé : plus de lien, et un ancien lien est fermé" do
    export = ready_export!
    url = download_link(export)
    export.update!(expires_at: 1.minute.ago)
    get url
    assert_response :gone
    post "#{BASE}/exports/#{export.id}/download_link", headers: MEME_ORIGINE
    assert_response :unprocessable_content
    assert_equal "not_ready", body_json.dig("error", "code")
  end

  test "par l'API : un jeton Bearer d'admin lit la liste, mais ne lance, ni ne demande de lien, ni ne télécharge" do
    export = ready_export!
    bearer = { "Authorization" => "Bearer #{ApiToken.create!(user: @admin, hub: @hub, name: 'export').raw_token}" }

    get "#{BASE}/exports", headers: bearer
    assert_response :success
    get "#{BASE}/exports/#{export.id}", headers: bearer
    assert_response :success

    assert_no_difference -> { @hub.hub_exports.count } do
      post "#{BASE}/exports", headers: bearer
    end
    assert_response :forbidden
    assert_equal "screen_only", body_json.dig("error", "code")

    post "#{BASE}/exports/#{export.id}/download_link", headers: bearer
    assert_response :forbidden
    assert_equal "screen_only", body_json.dig("error", "code")

    # Même avec un jeton de lien valide pour cette personne et cet export.
    token = Api::V1::MyHubDataController.verifier.generate({ "e" => export.id, "u" => @admin.id }, expires_in: 5.minutes, purpose: :archive)
    get "#{BASE}/exports/#{export.id}/archive", params: { token: token }, headers: bearer
    assert_response :forbidden
    assert_equal "screen_only", body_json.dig("error", "code")
    assert_not_equal "application/zip", response.media_type
  end

  test "rien de personnel dans les journaux : le jeton et la recherche sont filtrés" do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    assert_equal({ "token" => "[FILTERED]", "q" => "[FILTERED]", "status" => "sent" },
                 filter.filter("token" => "abc", "q" => "zoe@exemple.org", "status" => "sent"))
  end

  test "corbeille : projets et éléments jetés du hub, rien d'un autre hub" do
    trashed_project, = project!(@hub, "Mare Exemple", "Inventaire")
    trashed_project.trash!
    _, message = project!(@hub, "Haie Exemple", "Note jetée")
    message.trash!
    _, elsewhere = project!(@autre_hub, "Projet Ailleurs", "Missatge esborrat")
    elsewhere.trash!

    get "#{BASE}/trash"
    assert_response :success
    trash = body_json["hub_settings_trash"]
    assert_equal [ "Mare Exemple" ], trash["projects"].map { |p| p["name"] }
    item = trash["items"].find { |e| e["id"] == message.id }
    assert_equal "Note jetée", item["title"]
    assert_equal "Haie Exemple", item.dig("project", "name")
    assert_not_includes response.body, "Missatge esborrat"
    assert_not trash["truncated"]

    # Restaurer passe par les gestes déjà dans l'API.
    post "/api/v1/hub_settings/trash/projects/#{trashed_project.id}/restore", headers: MEME_ORIGINE
    assert_response :success
    post "/api/v1/recordings/#{message.id}/restore", headers: MEME_ORIGINE
    assert_response :success
    get "#{BASE}/trash"
    assert_equal [], body_json.dig("hub_settings_trash", "projects")
    assert_not_includes body_json.dig("hub_settings_trash", "items").map { |e| e["id"] }, message.id
  end

  test "corbeille : un admin voit l'élément jeté par un membre dans un projet sur invitation dont il n'est pas membre" do
    closed = Project.create!(hub: @hub, name: "Cercle fermé", kind: "circle", access: "invite_only", creator: @membre)
    closed.project_memberships.find_or_create_by!(user: @membre)
    secret = ecrire_en_tant_que(@membre) do
      board = closed.install_tool!(kind: "message_board", name: "Annonces", creator: @membre).root_recording
      Recording.compose!(bucket: closed, creator: @membre, parent: board,
                         recordable: Message.new, title: "Secret du cercle fermé")
    end
    ecrire_en_tant_que(@membre) { secret.trash! }

    get "#{BASE}/trash"
    assert_response :success
    item = body_json.dig("hub_settings_trash", "items").find { |e| e["id"] == secret.id }
    assert item, "l'admin du hub voit toute la corbeille, même d'un cercle dont il n'est pas membre"
    assert_equal "Cercle fermé", item.dig("project", "name"), "sans le projet, un titre ne dit pas d'où il vient"

    post "/api/v1/recordings/#{secret.id}/restore", headers: MEME_ORIGINE
    assert_response :success
    assert_equal "active", secret.reload.status
  end

  test "corbeille : la liste est bornée aux plus récents et dit qu'elle est tronquée" do
    project, = project!(@hub, "Haie Exemple", "Premier")
    board = project.tools.find_by(kind: "message_board").root_recording
    HubDataView::TRASH_LIMIT.times do |i|
      Recording.compose!(bucket: project, creator: @admin, parent: board,
                         recordable: Message.new, title: "Jeté #{i}").trash!
    end

    get "#{BASE}/trash"
    assert_response :success
    trash = body_json["hub_settings_trash"]
    assert_equal HubDataView::TRASH_LIMIT, trash["items"].size
    assert trash["truncated"], "200 lignes sans le dire se liraient comme un total"
    assert_equal 200, trash["limit"]
  end

  test "journal des e-mails : les adresses du hub seulement, filtres, libellés du design" do
    EmailDelivery.create!(recipient: @membre.email_address.downcase, mailer: "MySemistoMailer", action: "login_link", status: "sent")
    EmailDelivery.create!(recipient: @membre.email_address.downcase, mailer: "AcademyMailer", action: "payment_link", status: "failed", error_message: "554 refus")
    EmailDelivery.create!(recipient: "inconnu@exemple.org", mailer: "MySemistoMailer", action: "login_link", status: "sent")

    get "#{BASE}/emails"
    assert_response :success
    emails = body_json["hub_settings_emails"]
    assert_equal 2, emails["emails"].size
    assert_not_includes response.body, "inconnu@exemple.org"
    failed = emails["emails"].find { |l| l["status"] == "failed" }
    assert_equal "554 refus", failed["error"]
    assert_equal "Academy : lien de paiement", failed["kind"]

    get "#{BASE}/emails", params: { kind: "sign_in" }
    assert_equal [ "sent" ], body_json.dig("hub_settings_emails", "emails").map { |l| l["status"] }
    get "#{BASE}/emails", params: { status: "failed" }
    assert_equal [ "failed" ], body_json.dig("hub_settings_emails", "emails").map { |l| l["status"] }
    get "#{BASE}/emails", params: { q: @membre.email_address[0, 4] }
    assert_equal 2, body_json.dig("hub_settings_emails", "emails").size
    assert_not_includes response.body, "inconnu@exemple.org"
    get "#{BASE}/emails", params: { q: "personne-absente" }
    assert_equal [], body_json.dig("hub_settings_emails", "emails")
  end
end
