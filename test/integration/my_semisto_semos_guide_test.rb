require "test_helper"

# Le guide des Semos dans My Semisto (epic #826, D32, ISC-1602) : sommaire,
# recherche, un chapitre par page avec ce qui concerne le membre, et les
# mécanismes pas encore livrés marqués comme tels.
class MySemistoSemosGuideTest < ActionDispatch::IntegrationTest
  include PortalOnDedicatedHost

  setup do
    MySemisto::AuthThrottle.reset!
    @member = members(:one_member)
    @hub = hubs(:wallonie)
  end

  teardown { MySemisto::AuthThrottle.reset! }

  def sign_in_portal(member = @member)
    get "/my/auth/verify", params: { token: MySemisto::Token.login_link(member) }
  end

  def open_semos!
    @hub.semos_policies.create!(SemosPolicy::RATIFIED_2026_09_20.merge(effective_from: Date.new(2026, 1, 1)))
  end

  def assert_body(text) = assert_match CGI.escapeHTML(text), response.body

  test "sans règle Semos, le guide renvoie à « Mes Semos »" do
    sign_in_portal
    get "/my/semos/guide"
    assert_redirected_to "/my/semos"
    get "/my/semos/guide/demurrage"
    assert_redirected_to "/my/semos"
  end

  test "hors portail, le guide demande de se connecter" do
    open_semos!
    get "/my/semos/guide"
    assert_response :redirect
    refute_match %r{/semos/guide\z}, response.location
  end

  test "le sommaire liste les dix chapitres, et l'activation y mène" do
    open_semos!
    sign_in_portal
    get "/my/semos"
    assert_select "[data-testid=semos-guide-link][href$='/semos/guide']"

    get "/my/semos/guide"
    assert_response :success
    assert_select "[data-testid=semos-guide-toc-item]", 10
    assert_select "a[href$='/semos/guide/demurrage']", text: /#{I18n.t("semos.guide.chapters.demurrage.title")}/
  end

  test "un chapitre : valeurs de la règle, marque « pas encore en service », voisins" do
    open_semos!
    sign_in_portal
    get "/my/semos/guide/demurrage"
    assert_response :success
    assert_body "perd #{Semos.percent(300)}"
    assert_select "[data-testid=semos-guide-soon]", 0 # la fonte est en service (ISC-1605)
    get "/my/semos/guide/earn"
    assert_select "[data-testid=semos-guide-soon]", 0 # le contrôle nocturne est en service (ISC-1610)
    assert_body "plus de 60 h dans une semaine"
    get "/my/semos/guide/demurrage"
    assert_select "[data-testid=semos-guide-previous][href$='/semos/guide/spend']"
    assert_select "[data-testid=semos-guide-next][href$='/semos/guide/overdraft']"
    # pas de portefeuille : l'invitation à l'activer
    assert_select "[data-testid=semos-guide-personal]", text: /#{I18n.t("semos.guide.personal.no_wallet")}/
  end

  test "avec un portefeuille, « Pour toi » parle de son solde" do
    open_semos!
    Semos::Wallet.activate!(@member, accepted_version: SemosCharter::VERSION)
    sign_in_portal

    get "/my/semos/guide/overdraft"
    assert_body I18n.t("semos.guide.personal.spendable", amount: "10")

    get "/my/semos/guide/demurrage"
    assert_body I18n.t("semos.guide.personal.next_demurrage", amount: Semos.amount(15))

    get "/my/semos/guide/charter"
    assert_select "[data-testid=semos-charter] li", 12
    assert_select "[data-testid=semos-guide-personal]", text: /version #{SemosCharter::VERSION}/

    get "/my/semos/guide/ledger"
    assert_body I18n.t("semos.guide.personal.ledger_size", count: 1)
  end

  test "le journal date l'ouverture et la charte ; la FAQ se déplie" do
    open_semos!
    sign_in_portal
    get "/my/semos/guide/journal"
    assert_select "[data-testid=semos-guide-journal-entry]", 2
    assert_body I18n.t("semos.guide.journal.charter", version: 1)

    get "/my/semos/guide/faq"
    assert_select "[data-testid=semos-guide-question]", I18n.t("semos.guide.chapters.faq.questions").size
    assert_select "[data-testid=semos-guide-next]", 0
  end

  test "chercher, et un chapitre inconnu renvoie au sommaire" do
    open_semos!
    sign_in_portal
    get "/my/semos/guide", params: { q: "plancher" }
    assert_select "[data-testid=semos-guide-results] [data-testid=semos-guide-toc-item]", minimum: 1
    assert_select "[data-testid=semos-guide-results] a[href$='/semos/guide/overdraft']"

    get "/my/semos/guide", params: { q: "zzzintrouvable" }
    assert_body I18n.t("semos.guide.search_results", count: 0, query: "zzzintrouvable")

    get "/my/semos/guide/nimporte"
    assert_redirected_to "/my/semos/guide"
  end
end
