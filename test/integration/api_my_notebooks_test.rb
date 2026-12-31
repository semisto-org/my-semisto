require "test_helper"

# v2, les carnets de l'Espace Membre (GET /api/v1/my/notebooks, GET
# /api/v1/my/notebooks/:id, POST …/:id/thank), jumeaux des écrans My Semisto
# `MySemisto::NotebooksController` (dont `NotebooksTest` et `NotebooksThanksTest`
# gardent les vues). Ce que ce banc gèle :
# - la liste : les carnets en ligne des hubs où j'adhère, le plus récent
#   d'abord, jamais un brouillon ni le carnet d'un autre hub ; mes propositions ;
# - la liseuse : ouvrir compte une lecture (pas en prise d'identité), le PDF est
#   lu au portail ; un brouillon ou un autre hub répond 404 ;
# - le merci : 0,1 Semos part une fois, puis 422 ; refusé en prise d'identité ;
#   sans portefeuille, le pied le dit ;
# - réservé aux membres de l'association ; sans fiche 404 ; sans session 401 ;
#   un jeton sans projecto 403.
# Personnes fictives.
class ApiMyNotebooksTest < ActionDispatch::IntegrationTest
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    travel_to Time.zone.local(2026, 10, 23, 12, 0)
    @user = users(:one)
    @member = @user.member
    @hub = hubs(:wallonie)
    @patrick = members(:two_member)
    @patrick.update!(name: "Patrick Essai")
    sign_in_as @user
  end

  teardown { travel_back }

  def body = JSON.parse(response.body)

  def read(path = "/api/v1/my/notebooks")
    get path
    assert_response :success
    body.values.first
  end

  def notebook!(title, hub: @hub, authors: [ @patrick ], publish: true)
    notebook = hub.notebooks.new(created_by: users(:one))
    assert notebook.apply({ title: title, description: "<p>Pas à pas, au printemps.</p>" }, pdf: fixture_file_upload("document.pdf", "application/pdf"),
                        author_ids: authors.map(&:id), publish: publish)
    notebook
  end

  def semos!
    @hub.semos_policies.create!(SemosPolicy::RATIFIED_2026_09_20.merge(effective_from: Date.new(2026, 10, 1)))
    SemosAccount.ensure_for!(@hub)
    Semos::Wallet.activate!(@member, accepted_version: SemosCharter::VERSION)
    Semos::Wallet.activate!(@patrick, accepted_version: SemosCharter::VERSION)
  end

  test "la liste : les carnets en ligne de mes hubs, le plus récent d'abord ; mes propositions" do
    registry = notebook!("La greffe pas à pas")
    travel 1.day
    ponds = notebook!("Creuser une mare", authors: [])
    notebook!("Un brouillon", publish: false)
    other_hub = Hub.create!(name: "Hub fictif", slug: "hub-fictif-#{SecureRandom.hex(2)}")
    notebook!("D'un autre hub", hub: other_hub, authors: [])
    proposal = @hub.notebooks.create!(title: "Les champignons", proposed_by: @member, stage: "topic_approved", stage_changed_at: Time.current)

    @user.memberships.update_all(role: "member")
    n = read
    assert_equal [ "Creuser une mare", "La greffe pas à pas" ], n["notebooks"].map { _1["title"] }
    first, second = n["notebooks"]
    assert_nil first["authors"]
    assert_equal "Par Patrick Essai", second["authors"]
    assert_equal "En ligne depuis le 23 octobre 2026", second["online"]
    assert_includes second["description_html"], "Pas à pas, au printemps."
    assert_equal registry.id, second["id"]
    assert_equal ponds.id, first["id"]
    assert_equal 0, n["open_requests"]
    assert_not n["manage"], "pas admin"

    p = n["proposals"].sole
    assert_equal proposal.id, p["id"]
    assert_equal "topic_approved", p["step"]
    assert_match(/\ASujet validé le 24 octobre 2026[[:space:]]! Écris ton carnet/, p["state"])
    assert_equal [ "Sujet", "Document", "Mise en forme", "En ligne" ], p["steps"]
    assert_equal 1, p["reached"]
    assert p["remove"], "un sujet validé se retire encore"
    assert_equal({ "button" => "Envoyer mon document", "help" => I18n.t("carnets.proposals.manuscript_hint"),
                   "accept" => Notebook::Editorial::MANUSCRIPT_ACCEPT }, p["sending"])
    assert_equal [ { "id" => @hub.id, "name" => @hub.name } ], n["hubs"].select { _1["id"] == @hub.id }
  end

  test "la liseuse compte une lecture ; un brouillon ou un autre hub répond 404" do
    registry = notebook!("La greffe pas à pas")
    assert_difference -> { registry.reads.count }, 1 do
      c = read("/api/v1/my/notebooks/#{registry.id}")
      assert_equal "La greffe pas à pas", c["title"]
      assert_equal "/my/notebooks/#{registry.id}/read", c["document_url"]
      # Sans portefeuille Semos : le pied le dit.
      assert_equal "sans_portefeuille", c.dig("thanks", "state")
      assert_equal "Pour remercier Patrick en Semos, active d'abord ton portefeuille.", c.dig("thanks", "text")
    end

    draft = notebook!("Un brouillon", publish: false)
    get "/api/v1/my/notebooks/#{draft.id}"
    assert_response :not_found
    elsewhere = notebook!("D'un autre hub", hub: Hub.create!(name: "Hub fictif", slug: "hub-fictif-#{SecureRandom.hex(2)}"), authors: [])
    get "/api/v1/my/notebooks/#{elsewhere.id}"
    assert_response :not_found
    post "/api/v1/my/notebooks/#{elsewhere.id}/thank", headers: ORIGIN
    assert_response :not_found
  end

  test "remercier Patrick : 0,1 Semos part une fois, puis le pied dit merci ; la seconde fois 422" do
    semos!
    registry = notebook!("La greffe pas à pas")
    thanks = read("/api/v1/my/notebooks/#{registry.id}")["thanks"]
    assert_equal "ouvert", thanks["state"]
    assert_equal "Remercier Patrick", thanks["button"]
    assert_match(/\AEnvoyer 0,1 Semos à Patrick pour ce carnet[[:space:]]\?\z/, thanks["confirm"])

    before = SemosAccount.wallet_of(@patrick).balance_cents
    post "/api/v1/my/notebooks/#{registry.id}/thank", headers: ORIGIN
    assert_response :success
    assert_equal I18n.t("carnets.thanks.flash.sent"), body["message"]
    assert_equal "fait", body.dig("notebook", "thanks", "state")
    assert_match(/\ATu as remercié Patrick \(0,1 Semos\)\. Merci[[:space:]]!\z/, body.dig("notebook", "thanks", "text"))
    assert_equal "1 merci reçu", body.dig("notebook", "thanks", "account")
    assert_equal before + 10, SemosAccount.wallet_of(@patrick).reload.balance_cents

    assert_no_difference -> { SemosEntry.count } do
      post "/api/v1/my/notebooks/#{registry.id}/thank", headers: ORIGIN
    end
    assert_response :unprocessable_entity
    assert_equal "refused", body.dig("error", "code")
    assert_equal "Tu as déjà remercié les auteurs de ce carnet.", body.dig("error", "message")
  end

  test "le merci est un geste de l'écran : un jeton Bearer reçoit 403 screen_only, rien ne part" do
    semos!
    registry = notebook!("La greffe pas à pas")
    token = ApiToken.create!(user: @user, name: "projecto-#{SecureRandom.hex(3)}", scopes: %w[projecto])
    before = SemosAccount.wallet_of(@member).balance_cents
    assert_no_difference -> { NotebookThank.count } do
      post "/api/v1/my/notebooks/#{registry.id}/thank", headers: { "Authorization" => "Bearer #{token.raw_token}", "X-Hub-Id" => @hub.id.to_s }
    end
    assert_response :forbidden
    assert_equal "screen_only", body.dig("error", "code")
    assert_equal before, SemosAccount.wallet_of(@member).reload.balance_cents
  end

  test "l'auteur qui lit son propre carnet n'a rien à remercier, ni compteur à voir" do
    registry = notebook!("La greffe pas à pas", authors: [ @member ])
    NotebookThank.create!(notebook: registry, member: @patrick, amount_cents: 10)
    assert_equal({ "state" => "sans_auteur", "account" => nil }, read("/api/v1/my/notebooks/#{registry.id}")["thanks"])
  end

  test "en prise d'identité : la lecture ne compte pas, le merci est refusé, pas de « Gérer »" do
    semos!
    registry = notebook!("La greffe pas à pas", authors: [ @patrick ])
    target = users(:two)
    @user.update!(superadmin: true)
    post switch_hub_path(@hub)
    post network_impersonations_path, params: { user_id: target.id, hub_id: @hub.id }
    assert_equal target, ImpersonationSession.order(:id).last.target_user

    assert_not read["manage"]
    assert_no_difference -> { registry.reads.count } do
      read("/api/v1/my/notebooks/#{registry.id}")
    end
    assert_no_difference -> { NotebookThank.count } do
      post "/api/v1/my/notebooks/#{registry.id}/thank", headers: ORIGIN
    end
    assert_response :forbidden
    assert_equal "impersonation_refused", body.dig("error", "code")
  end

  test "réservé aux membres de l'association ; sans fiche 404 ; sans session 401 ; un jeton sans projecto 403" do
    @user.memberships.update_all(role: "admin")
    assert read["manage"], "un admin d'un de ses hubs gère les carnets"

    @member.member_enrollments.destroy_all
    get "/api/v1/my/notebooks"
    assert_response :forbidden
    assert_equal "not_a_member", body.dig("error", "code")

    without = User.create!(full_name: "Noa Inconnue", email_address: "noa@exemple.org", password: "password123noa")
    @hub.memberships.create!(user: without, role: "member")
    without.update_columns(member_id: nil)
    sign_in_as without
    get "/api/v1/my/notebooks"
    assert_response :not_found
    assert_equal "no_member", body.dig("error", "code")

    reset!
    get "/api/v1/my/notebooks"
    assert_response :unauthorized

    token = ApiToken.create!(user: @user, name: "planto-#{SecureRandom.hex(3)}", scopes: %w[planto])
    get "/api/v1/my/notebooks", headers: { "Authorization" => "Bearer #{token.raw_token}", "X-Hub-Id" => @hub.id.to_s }
    assert_response :forbidden
    assert_equal "insufficient_scope", body.dig("error", "code")
  end
end
