require "test_helper"
require "zip"

# v2 (C9) : Réglages du hub › Données (`/api/v1/my/hub/reglages/exports`,
# `/corbeille`, `/emails`). Admins du hub seulement ; rien d'un autre hub ;
# l'archive ne sort que par un lien signé, nominatif et de 5 minutes.
class ApiMyHubDonneesTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  BASE = "/api/v1/my/hub/reglages".freeze
  MEME_ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @admin = users(:one)
    @membre = users(:two)
    @hub = hubs(:wallonie)
    @autre_hub = hubs(:catalunya)
    sign_in_as @admin
    post switch_hub_path(@hub)
  end

  def corps = JSON.parse(response.body)

  def projet!(hub, nom, titre)
    projet = Project.create!(hub: hub, name: nom, kind: "circle", creator: @admin, access: "all_access")
    board = projet.install_tool!(kind: "message_board", name: "Annonces", creator: @admin).root_recording
    message = Recording.compose!(bucket: projet, creator: @admin, parent: board,
                                 recordable: Message.new(body: "<div>#{titre}</div>"), title: titre)
    [ projet, message ]
  end

  def export_pret!(hub = @hub)
    projet!(hub, "Verger Exemple", "Plan de plantation")
    export = hub.hub_exports.create!(requester: @admin)
    HubExportJob.perform_now(export.id)
    export.reload
  end

  def lien(export)
    post "#{BASE}/exports/#{export.id}/telechargement", headers: MEME_ORIGINE
    assert_response :created
    corps.fetch("url")
  end

  test "un membre non admin : 403 partout, aucun export lancé" do
    sign_in_as @membre
    post switch_hub_path(@hub)
    %w[exports corbeille emails].each do |ecran|
      get "#{BASE}/#{ecran}"
      assert_response :forbidden, ecran
    end
    assert_no_difference -> { HubExport.count } do
      post "#{BASE}/exports", headers: MEME_ORIGINE
    end
    assert_response :forbidden
  end

  test "la navigation : une section Données qui ouvre les trois écrans React" do
    get "#{BASE}/exports"
    assert_response :success
    donnees = corps.dig("hub_reglages_exports", "navigation").find { |g| g["cle"] == "donnees" }
    assert_equal({ "exports" => "/app/hub/reglages/exports", "corbeille" => "/app/hub/reglages/corbeille", "emails" => "/app/hub/reglages/emails" },
                 donnees["entrees"].to_h { |e| [ e["cle"], e["url"] ] })
  end

  test "lancer, suivre : un seul export en vol, le job en file, rien d'un autre hub" do
    get "#{BASE}/exports"
    assert_equal [], corps.dig("hub_reglages_exports", "exports")
    assert_not corps.dig("hub_reglages_exports", "en_cours")

    assert_enqueued_with(job: HubExportJob) do
      post "#{BASE}/exports", headers: MEME_ORIGINE
    end
    assert_response :accepted
    id = corps.dig("export", "id")
    assert_equal "pending", corps.dig("export", "statut")
    assert_equal @admin.display_name, corps.dig("export", "par")

    assert_no_difference -> { HubExport.count } do
      post "#{BASE}/exports", headers: MEME_ORIGINE
    end
    assert_response :unprocessable_content
    assert_equal "already_running", corps.dig("error", "code")

    perform_enqueued_jobs
    get "#{BASE}/exports/#{id}"
    assert_response :success
    assert_equal "ready", corps.dig("export", "statut")
    assert corps.dig("export", "telechargeable")

    ailleurs = @autre_hub.hub_exports.create!(requester: @admin)
    get "#{BASE}/exports/#{ailleurs.id}"
    assert_response :not_found
    post "#{BASE}/exports/#{ailleurs.id}/telechargement", headers: MEME_ORIGINE
    assert_response :not_found
    get "#{BASE}/exports"
    assert_not_includes corps.dig("hub_reglages_exports", "exports").map { |e| e["id"] }, ailleurs.id
  end

  test "un export échoué le dit, sans rendre l'erreur brute" do
    @hub.hub_exports.create!(requester: @admin, status: "failed", error_message: "PG::Error Verger de Zoé Exemple", completed_at: Time.current)
    get "#{BASE}/exports"
    assert_equal "failed", corps.dig("hub_reglages_exports", "exports", 0, "statut")
    assert_not_includes response.body, "Zoé Exemple"
  end

  test "télécharger : un lien signé de 5 minutes, à cette personne, pour cet export ; l'archive est un zip" do
    export = export_pret!
    url = lien(export)
    assert_equal 300, corps["expire_dans"]
    assert_match %r{\Ahttp://www\.example\.com/api/v1/my/hub/reglages/exports/#{export.id}/archive\?token=}, url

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
    assert_equal "link_invalid", corps.dig("error", "code")
    get "#{url}x"
    assert_response :forbidden

    # Le jeton d'un AUTRE admin du hub ne m'ouvre rien.
    memberships(:two_wallonie).update!(role: "admin")
    jeton_autre = Api::V1::MyHubDonneesController.verificateur.generate({ "e" => export.id, "u" => @membre.id }, expires_in: 5.minutes, purpose: :archive)
    get "#{BASE}/exports/#{export.id}/archive", params: { token: jeton_autre }
    assert_response :forbidden

    # Le jeton d'un autre export ne vaut pas pour celui-ci.
    autre = export_pret!
    get url.sub("/exports/#{export.id}/", "/exports/#{autre.id}/")
    assert_response :forbidden

    # Après 5 minutes, le lien ne sert plus.
    travel 6.minutes do
      get url
      assert_response :forbidden
    end
  end

  test "un export périmé : plus de lien, et un ancien lien est fermé" do
    export = export_pret!
    url = lien(export)
    export.update!(expires_at: 1.minute.ago)
    get url
    assert_response :gone
    post "#{BASE}/exports/#{export.id}/telechargement", headers: MEME_ORIGINE
    assert_response :unprocessable_content
    assert_equal "not_ready", corps.dig("error", "code")
  end

  test "par l'API : un jeton Bearer d'admin lance, suit et télécharge ; le lien exige encore le jeton" do
    export = export_pret!
    bearer = { "Authorization" => "Bearer #{ApiToken.create!(user: @admin, hub: @hub, name: 'export').raw_token}" }
    post "#{BASE}/exports/#{export.id}/telechargement", headers: bearer
    assert_response :created
    url = corps["url"]
    reset!
    get url
    assert_response :unauthorized, "le lien seul, sans authentification, ne suffit pas"
    get url, headers: bearer
    assert_response :success
    assert_equal "PK".b, response.body.b[0, 2]
  end

  test "rien de personnel dans les journaux : le jeton et la recherche sont filtrés" do
    filtre = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    assert_equal({ "token" => "[FILTERED]", "q" => "[FILTERED]", "statut" => "sent" },
                 filtre.filter("token" => "abc", "q" => "zoe@exemple.org", "statut" => "sent"))
  end

  test "corbeille : projets et éléments jetés du hub, rien d'un autre hub" do
    projet_jete, = projet!(@hub, "Mare Exemple", "Inventaire")
    projet_jete.trash!
    _, message = projet!(@hub, "Haie Exemple", "Note jetée")
    message.trash!
    _, ailleurs = projet!(@autre_hub, "Projet Ailleurs", "Missatge esborrat")
    ailleurs.trash!

    get "#{BASE}/corbeille"
    assert_response :success
    c = corps["hub_reglages_corbeille"]
    assert_equal [ "Mare Exemple" ], c["projets"].map { |p| p["nom"] }
    element = c["elements"].find { |e| e["id"] == message.id }
    assert_equal "Note jetée", element["titre"]
    assert_equal "Haie Exemple", element.dig("projet", "nom")
    assert_not_includes response.body, "Missatge esborrat"
    assert_not c["tronque"]

    # Restaurer passe par les gestes déjà dans l'API.
    post "/api/v1/hub_settings/trash/projects/#{projet_jete.id}/restore", headers: MEME_ORIGINE
    assert_response :success
    post "/api/v1/recordings/#{message.id}/restore", headers: MEME_ORIGINE
    assert_response :success
    get "#{BASE}/corbeille"
    assert_equal [], corps.dig("hub_reglages_corbeille", "projets")
    assert_not_includes corps.dig("hub_reglages_corbeille", "elements").map { |e| e["id"] }, message.id
  end

  test "journal des e-mails : les adresses du hub seulement, filtres, sans tiret cadratin" do
    EmailDelivery.create!(recipient: @membre.email_address.downcase, mailer: "MySemistoMailer", action: "login_link", status: "sent")
    EmailDelivery.create!(recipient: @membre.email_address.downcase, mailer: "AcademyMailer", action: "payment_link", status: "failed", error_message: "554 refus")
    EmailDelivery.create!(recipient: "inconnu@exemple.org", mailer: "MySemistoMailer", action: "login_link", status: "sent")

    get "#{BASE}/emails"
    assert_response :success
    e = corps["hub_reglages_emails"]
    assert_equal 2, e["emails"].size
    assert_not_includes response.body, "inconnu@exemple.org"
    assert_not_includes response.body, "—"
    echec = e["emails"].find { |l| l["statut"] == "failed" }
    assert_equal "554 refus", echec["erreur"]
    assert_equal "Academy : lien de paiement", echec["type"]

    get "#{BASE}/emails", params: { type: "connexion" }
    assert_equal [ "sent" ], corps.dig("hub_reglages_emails", "emails").map { |l| l["statut"] }
    get "#{BASE}/emails", params: { statut: "failed" }
    assert_equal [ "failed" ], corps.dig("hub_reglages_emails", "emails").map { |l| l["statut"] }
    get "#{BASE}/emails", params: { q: "personne-absente" }
    assert_equal [], corps.dig("hub_reglages_emails", "emails")
  end
end
