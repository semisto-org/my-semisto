require "test_helper"

# v2, les carnets de l'Espace Membre (GET /api/v1/my/notebooks, GET
# /api/v1/my/notebooks/:id, POST …/:id/thank), jumeaux des écrans My Semisto
# `MySemisto::CarnetsController` (dont `CarnetsTest` et `CarnetsThanksTest`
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
  ORIGINE = { "Origin" => "http://www.example.com" }.freeze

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

  def lire(path = "/api/v1/my/notebooks")
    get path
    assert_response :success
    body.values.first
  end

  def carnet!(title, hub: @hub, authors: [ @patrick ], publish: true)
    carnet = hub.carnets.new(created_by: users(:one))
    assert carnet.apply({ title: title, description: "<p>Pas à pas, au printemps.</p>" }, pdf: fixture_file_upload("document.pdf", "application/pdf"),
                        author_ids: authors.map(&:id), publish: publish)
    carnet
  end

  def semos!
    @hub.semos_policies.create!(SemosPolicy::RATIFIED_2026_09_20.merge(effective_from: Date.new(2026, 10, 1)))
    SemosAccount.ensure_for!(@hub)
    Semos::Wallet.activate!(@member, accepted_version: SemosCharter::VERSION)
    Semos::Wallet.activate!(@patrick, accepted_version: SemosCharter::VERSION)
  end

  test "la liste : les carnets en ligne de mes hubs, le plus récent d'abord ; mes propositions" do
    greffe = carnet!("La greffe pas à pas")
    travel 1.day
    mares = carnet!("Creuser une mare", authors: [])
    carnet!("Un brouillon", publish: false)
    autre_hub = Hub.create!(name: "Hub fictif", slug: "hub-fictif-#{SecureRandom.hex(2)}")
    carnet!("D'un autre hub", hub: autre_hub, authors: [])
    proposition = @hub.carnets.create!(title: "Les champignons", proposed_by: @member, stage: "topic_approved", stage_changed_at: Time.current)

    @user.memberships.update_all(role: "member")
    n = lire
    assert_equal [ "Creuser une mare", "La greffe pas à pas" ], n["carnets"].map { _1["titre"] }
    premier, second = n["carnets"]
    assert_nil premier["auteurs"]
    assert_equal "Par Patrick Essai", second["auteurs"]
    assert_equal "En ligne depuis le 23 octobre 2026", second["en_ligne"]
    assert_includes second["description_html"], "Pas à pas, au printemps."
    assert_equal greffe.id, second["id"]
    assert_equal mares.id, premier["id"]
    assert_equal 0, n["demandes_ouvertes"]
    assert_not n["gerer"], "pas admin"

    p = n["propositions"].sole
    assert_equal proposition.id, p["id"]
    assert_equal "topic_approved", p["etape"]
    assert_match(/\ASujet validé le 24 octobre 2026[[:space:]]! Écris ton carnet/, p["etat"])
    assert_equal [ "Sujet", "Document", "Mise en forme", "En ligne" ], p["etapes"]
    assert_equal 1, p["atteinte"]
    assert p["retirer"], "un sujet validé se retire encore"
    assert_equal({ "bouton" => "Envoyer mon document", "aide" => I18n.t("carnets.proposals.manuscript_hint"),
                   "accept" => Carnet::Editorial::MANUSCRIPT_ACCEPT }, p["envoi"])
    assert_equal [ { "id" => @hub.id, "nom" => @hub.name } ], n["hubs"].select { _1["id"] == @hub.id }
  end

  test "la liseuse compte une lecture ; un brouillon ou un autre hub répond 404" do
    greffe = carnet!("La greffe pas à pas")
    assert_difference -> { greffe.reads.count }, 1 do
      c = lire("/api/v1/my/notebooks/#{greffe.id}")
      assert_equal "La greffe pas à pas", c["titre"]
      assert_equal "/my/notebooks/#{greffe.id}/read", c["document_url"]
      # Sans portefeuille Semos : le pied le dit.
      assert_equal "sans_portefeuille", c.dig("merci", "etat")
      assert_equal "Pour remercier Patrick en Semos, active d'abord ton portefeuille.", c.dig("merci", "texte")
    end

    brouillon = carnet!("Un brouillon", publish: false)
    get "/api/v1/my/notebooks/#{brouillon.id}"
    assert_response :not_found
    ailleurs = carnet!("D'un autre hub", hub: Hub.create!(name: "Hub fictif", slug: "hub-fictif-#{SecureRandom.hex(2)}"), authors: [])
    get "/api/v1/my/notebooks/#{ailleurs.id}"
    assert_response :not_found
    post "/api/v1/my/notebooks/#{ailleurs.id}/thank", headers: ORIGINE
    assert_response :not_found
  end

  test "remercier Patrick : 0,1 Semos part une fois, puis le pied dit merci ; la seconde fois 422" do
    semos!
    greffe = carnet!("La greffe pas à pas")
    merci = lire("/api/v1/my/notebooks/#{greffe.id}")["merci"]
    assert_equal "ouvert", merci["etat"]
    assert_equal "Remercier Patrick", merci["bouton"]
    assert_match(/\AEnvoyer 0,1 Semos à Patrick pour ce carnet[[:space:]]\?\z/, merci["confirmer"])

    avant = SemosAccount.wallet_of(@patrick).balance_cents
    post "/api/v1/my/notebooks/#{greffe.id}/thank", headers: ORIGINE
    assert_response :success
    assert_equal I18n.t("carnets.thanks.flash.sent"), body["message"]
    assert_equal "fait", body.dig("notebook", "merci", "etat")
    assert_match(/\ATu as remercié Patrick \(0,1 Semos\)\. Merci[[:space:]]!\z/, body.dig("notebook", "merci", "texte"))
    assert_equal "1 merci reçu", body.dig("notebook", "merci", "compte")
    assert_equal avant + 10, SemosAccount.wallet_of(@patrick).reload.balance_cents

    assert_no_difference -> { SemosEntry.count } do
      post "/api/v1/my/notebooks/#{greffe.id}/thank", headers: ORIGINE
    end
    assert_response :unprocessable_entity
    assert_equal "refused", body.dig("error", "code")
    assert_equal "Tu as déjà remercié les auteurs de ce carnet.", body.dig("error", "message")
  end

  test "le merci est un geste de l'écran : un jeton Bearer reçoit 403 screen_only, rien ne part" do
    semos!
    greffe = carnet!("La greffe pas à pas")
    jeton = ApiToken.create!(user: @user, name: "projecto-#{SecureRandom.hex(3)}", scopes: %w[projecto])
    avant = SemosAccount.wallet_of(@member).balance_cents
    assert_no_difference -> { CarnetThank.count } do
      post "/api/v1/my/notebooks/#{greffe.id}/thank", headers: { "Authorization" => "Bearer #{jeton.raw_token}", "X-Hub-Id" => @hub.id.to_s }
    end
    assert_response :forbidden
    assert_equal "screen_only", body.dig("error", "code")
    assert_equal avant, SemosAccount.wallet_of(@member).reload.balance_cents
  end

  test "l'auteur qui lit son propre carnet n'a rien à remercier, ni compteur à voir" do
    greffe = carnet!("La greffe pas à pas", authors: [ @member ])
    CarnetThank.create!(carnet: greffe, member: @patrick, amount_cents: 10)
    assert_equal({ "etat" => "sans_auteur", "compte" => nil }, lire("/api/v1/my/notebooks/#{greffe.id}")["merci"])
  end

  test "en prise d'identité : la lecture ne compte pas, le merci est refusé, pas de « Gérer »" do
    semos!
    greffe = carnet!("La greffe pas à pas", authors: [ @patrick ])
    cible = users(:two)
    @user.update!(superadmin: true)
    post switch_hub_path(@hub)
    post network_impersonations_path, params: { user_id: cible.id, hub_id: @hub.id }
    assert_equal cible, ImpersonationSession.order(:id).last.target_user

    assert_not lire["gerer"]
    assert_no_difference -> { greffe.reads.count } do
      lire("/api/v1/my/notebooks/#{greffe.id}")
    end
    assert_no_difference -> { CarnetThank.count } do
      post "/api/v1/my/notebooks/#{greffe.id}/thank", headers: ORIGINE
    end
    assert_response :forbidden
    assert_equal "impersonation_refused", body.dig("error", "code")
  end

  test "réservé aux membres de l'association ; sans fiche 404 ; sans session 401 ; un jeton sans projecto 403" do
    @user.memberships.update_all(role: "admin")
    assert lire["gerer"], "un admin d'un de ses hubs gère les carnets"

    @member.member_enrollments.destroy_all
    get "/api/v1/my/notebooks"
    assert_response :forbidden
    assert_equal "not_a_member", body.dig("error", "code")

    sans = User.create!(full_name: "Noa Inconnue", email_address: "noa@exemple.org", password: "password123noa")
    @hub.memberships.create!(user: sans, role: "member")
    sans.update_columns(member_id: nil)
    sign_in_as sans
    get "/api/v1/my/notebooks"
    assert_response :not_found
    assert_equal "no_member", body.dig("error", "code")

    reset!
    get "/api/v1/my/notebooks"
    assert_response :unauthorized

    jeton = ApiToken.create!(user: @user, name: "planto-#{SecureRandom.hex(3)}", scopes: %w[planto])
    get "/api/v1/my/notebooks", headers: { "Authorization" => "Bearer #{jeton.raw_token}", "X-Hub-Id" => @hub.id.to_s }
    assert_response :forbidden
    assert_equal "insufficient_scope", body.dig("error", "code")
  end
end
