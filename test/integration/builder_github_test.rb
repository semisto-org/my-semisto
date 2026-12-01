require "test_helper"

# ISC-1173/1174/1179/1180/1181 (#1186) — LA BOUCLE GITHUB, PAR LES ÉCRANS ET PAR L'API.
#
# Ce banc ne mesure pas « est-ce que ça répond 200 » : il mesure QUI voit le
# bloc « Fabrication », QUI peut le faire bouger, et que l'API rencontre les
# mêmes refus que l'écran — puisque c'est la même porte de modèle.
class BuilderGithubTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper
  include BuilderGithubTestHelper

  setup do
    @wallonie = hubs(:wallonie)
    @auteur = users(:one)
    @wallon = users(:two)
    Hub.product!
    @recording = demande_simple(status: "planned", creator: @auteur)
    @demande = @recording.recordable
  end

  # ── L'écran ────────────────────────────────────────────────────────────────

  # Zone réservée : ce sont des numéros d'issue dans un dépôt PRIVÉ, et un
  # membre qui les lirait n'y trouverait que du bruit. Ce qu'il voit, lui, c'est
  # la frise et les mots de Nova.
  test "un membre ne voit PAS le bloc Fabrication" do
    connecter(@auteur)
    get builder_request_path(@recording)

    assert_response :success
    assert_select "[data-testid=builder-github]", false
  end

  test "un bâtisseur voit le bloc, et le bouton « Rédiger l'issue » sur une demande planifiée" do
    connecter(batisseur)
    get builder_request_path(@recording)

    assert_response :success
    assert_select "[data-testid=builder-github]"
    assert_select "[data-testid=builder-github-empty]"
    assert_select "[data-testid=builder-github-draft]"
    assert_select "[data-testid=builder-github-resume]", false
  end

  # Un bouton qui répondrait « ce n'est pas possible » est pire qu'un bouton
  # absent : il apprend à ne plus cliquer.
  test "une demande DÉJÀ rédigée montre son issue et « Relancer », plus « Rédiger »" do
    @demande.update_columns(github_issue_number: 4242, github_issue_url: "https://github.com/o/r/issues/4242",
                            github_pr_number: 99, github_synced_at: Time.current)
    connecter(batisseur)
    get builder_request_path(@recording)

    assert_select "[data-testid=builder-github-issue]", text: /4242/
    assert_select "[data-testid=builder-github-pr]", text: /99/
    assert_select "[data-testid=builder-github-synced]"
    assert_select "[data-testid=builder-github-draft]", false
    assert_select "[data-testid=builder-github-resume]"
  end

  test "le bouton enfile la rédaction ; sans grant, la porte est fermée" do
    connecter(batisseur)
    assert_enqueued_with(job: BuilderIssueDraftJob) { post builder_request_issue_path(@recording) }
    assert_redirected_to builder_request_path(@recording)

    connecter(@auteur)
    assert_no_enqueued_jobs(only: BuilderIssueDraftJob) { post builder_request_issue_path(@recording) }
  end

  test "rédiger une issue qui existe déjà est refusé, en français" do
    @demande.update_columns(github_issue_number: 7, github_issue_url: "https://x/7")
    connecter(batisseur)
    assert_no_enqueued_jobs(only: BuilderIssueDraftJob) { post builder_request_issue_path(@recording) }

    assert_equal I18n.t("builder.github.not_draftable"), flash[:alert]
  end

  test "« Relancer la fabrication » enfile la relance, et pas sans issue" do
    connecter(batisseur)
    assert_no_enqueued_jobs(only: BuilderResumeJob) { post builder_request_resume_path(@recording) }
    assert_equal I18n.t("builder.github.not_resumable"), flash[:alert]

    @demande.update_columns(github_issue_number: 7, github_issue_url: "https://x/7")
    assert_enqueued_with(job: BuilderResumeJob) { post builder_request_resume_path(@recording) }
  end

  # ── L'écran Réseau ─────────────────────────────────────────────────────────

  # Le jeton vit dans l'environnement : ce qu'on peut dire, c'est s'il EST là.
  # Sans cet écran, une boucle silencieuse ressemble à un bug applicatif alors
  # que c'est une variable qu'on a oublié de poser.
  test "Réseau dit « configuré » ou « non configuré », et NE MONTRE JAMAIS le jeton" do
    connecter(superadmin)

    avec_github_configure(token: "jeton-tres-secret", repo: "semisto-org/terranova-2026") do
      get network_hubs_path
      assert_response :success
      assert_select "[data-testid=github-state]", text: I18n.t("network.github.configured")
      assert_select "[data-testid=github-repo]", text: "semisto-org/terranova-2026"
      refute_includes response.body, "jeton-tres-secret"
    end

    ancien = ENV.delete("BUILDER_GITHUB_TOKEN")
    get network_hubs_path
    assert_select "[data-testid=github-state]", text: I18n.t("network.github.not_configured")
  ensure
    ENV["BUILDER_GITHUB_TOKEN"] = ancien if ancien
  end

  # ── L'API ──────────────────────────────────────────────────────────────────

  test "POST /issue enfile la rédaction ; 409 si l'issue existe, 422 si ce n'est pas planifié" do
    assert_enqueued_with(job: BuilderIssueDraftJob) do
      post "/api/v1/builder/requests/#{@recording.id}/issue", headers: auth_batisseur
    end
    assert_response :success
    assert JSON.parse(response.body)["queued"]

    @demande.update_columns(github_issue_number: 7)
    post "/api/v1/builder/requests/#{@recording.id}/issue", headers: auth_batisseur
    assert_response :conflict
    assert_equal "issue_exists", JSON.parse(response.body).dig("error", "code")

    autre = demande_simple(creator: @auteur)
    post "/api/v1/builder/requests/#{autre.id}/issue", headers: auth_batisseur
    assert_response :unprocessable_content
    erreur = JSON.parse(response.body)["error"]
    assert_equal "not_planned", erreur["code"]
    assert_equal "new", erreur["status"]
  end

  test "POST /resume enfile la relance ; 422 quand rien n'a jamais été rédigé" do
    post "/api/v1/builder/requests/#{@recording.id}/resume", headers: auth_batisseur
    assert_response :unprocessable_content
    assert_equal "no_issue", JSON.parse(response.body).dig("error", "code")

    @demande.update_columns(github_issue_number: 7)
    assert_enqueued_with(job: BuilderResumeJob) do
      post "/api/v1/builder/requests/#{@recording.id}/resume", headers: auth_batisseur
    end
    assert_response :success
  end

  test "sans le scope builder, les deux gestes sont refusés" do
    jeton = ApiToken.create!(user: @wallon, hub: @wallonie, name: "lecture", scopes: %w[projecto])
    entete = { "Authorization" => "Bearer #{jeton.raw_token}" }

    post "/api/v1/builder/requests/#{@recording.id}/issue", headers: entete
    assert_response :forbidden
    post "/api/v1/builder/requests/#{@recording.id}/resume", headers: entete
    assert_response :forbidden
  end

  test "?without_issue=1 rend la file de fabrication, et il est IGNORÉ sans le grant" do
    avec_issue = demande_simple(titre: "Déjà rédigée", creator: @auteur, status: "planned")
    avec_issue.recordable.update_columns(github_issue_number: 7)

    get "/api/v1/builder/requests", params: { status: "planned", without_issue: "1" }, headers: auth_batisseur
    ids = JSON.parse(response.body)["requests"].map { |r| r["id"] }
    assert_includes ids, @recording.id
    refute_includes ids, avec_issue.id

    jeton = ApiToken.create!(user: @wallon, hub: @wallonie, name: "lecture2", scopes: %w[projecto])
    get "/api/v1/builder/requests", params: { status: "planned", without_issue: "1" },
        headers: { "Authorization" => "Bearer #{jeton.raw_token}" }
    ids = JSON.parse(response.body)["requests"].map { |r| r["id"] }
    assert_includes ids, avec_issue.id, "le filtre de triage est ignoré, pas refusé"
  end

  test "le serializer expose l'état de la fabrication" do
    @demande.update_columns(github_issue_number: 4242, github_issue_url: "https://x/4242",
                            github_pr_number: 99, github_synced_at: Time.utc(2026, 9, 17, 8))

    get "/api/v1/builder/requests", params: { status: "planned" }, headers: auth_batisseur
    ligne = JSON.parse(response.body)["requests"].find { |r| r["id"] == @recording.id }["builder_request"]

    assert_equal 4242, ligne["github_issue_number"]
    assert_equal "https://x/4242", ligne["github_issue_url"]
    assert_equal 99, ligne["github_pr_number"]
    assert ligne["github_synced_at"].present?
  end

  test "les deux chemins et le filtre sont dans l'OpenAPI" do
    get "/api/v1/openapi", headers: auth_batisseur
    spec = JSON.parse(response.body)

    assert spec["paths"].key?("/builder/requests/{id}/issue")
    assert spec["paths"].key?("/builder/requests/{id}/resume")
    parametres = spec.dig("paths", "/builder/requests", "get", "parameters").map { |p| p["name"] }
    assert_includes parametres, "without_issue"
  end

  private

  def connecter(user) = sign_in_as(user)

  # Réseau est réservé aux superadmins : on en fabrique un plutôt que d'en
  # supposer un dans les fixtures.
  def superadmin
    @superadmin ||= users(:one).tap { |u| u.update!(superadmin: true) }
  end

  def auth_batisseur
    @auth_batisseur ||= begin
      InterfaceGrant.find_or_create_by!(user: @wallon, interface: "builder", hub_id: nil)
      jeton = ApiToken.create!(user: @wallon, hub: @wallonie, name: "bâtisseur",
                               scopes: %w[projecto builder])
      { "Authorization" => "Bearer #{jeton.raw_token}" }
    end
  end
end
