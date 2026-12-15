require "test_helper"

# v2, le guide des Semos (GET /api/v1/my/semos/guide et /guide/:chapter),
# jumeau de l'écran My Semisto `MySemisto::SemosGuideController` : le sommaire,
# la recherche, un chapitre avec « Pour toi » et ce qui lui est propre (charte,
# débouchés, journal, FAQ), réservé aux membres de l'association quand les
# Semos sont ouverts. Personnes et montants fictifs.
class ApiMySemosGuideTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Time.zone.local(2026, 10, 20, 12, 0)
    @hub = hubs(:wallonie)
    @me = User.create!(email_address: "camille.essai@exemple.org", password: "password")
    Membership.create!(user: @me, hub: @hub, role: "member")
  end

  teardown { travel_back }

  def open_semos!
    @hub.semos_policies.create!(SemosPolicy::RATIFIED_2026_09_20.merge(effective_from: Date.new(2026, 10, 1)))
    SemosAccount.ensure_for!(@hub)
  end

  def body = JSON.parse(response.body)
  def chapter = body["my_semos_guide_chapter"]

  test "the contents lists the ten chapters; a search lists those that speak of it" do
    open_semos!
    sign_in_as @me
    get "/api/v1/my/semos/guide"
    assert_response :success
    guide = body["my_semos_guide"]
    assert_equal SemosGuide::CHAPTERS, guide["chapters"].map { _1["key"] }
    assert_equal [ 1, I18n.t("semos.guide.chapters.why.title") ], guide["chapters"].first.values_at("number", "title")
    assert_nil guide["results"]

    get "/api/v1/my/semos/guide", params: { q: "  FONTE " }
    guide = body["my_semos_guide"]
    assert_equal "FONTE", guide["query"]
    expected = SemosGuide.new(SemosPolicy.current_for(@hub)).search("fonte").map(&:key)
    assert_includes expected, "demurrage"
    assert_equal expected, guide["results"].map { _1["key"] }
  end

  test "a chapter: its paragraphs with the rule's values, its neighbours, and what it means for the member" do
    open_semos!
    sign_in_as @me
    get "/api/v1/my/semos/guide/demurrage"
    assert_response :success
    assert_equal [ "demurrage", 4 ], chapter.values_at("key", "number")
    assert chapter["paragraphs"].any? { _1["text"].include?("perd #{Semos.percent(300)}") }
    assert chapter["paragraphs"].none? { _1["soon"] }
    assert_equal [ "overdraft", "spend" ], [ chapter.dig("next", "key"), chapter.dig("previous", "key") ]
    assert_equal [], chapter["personal"]
    assert chapter["invite_to_activate"], "no wallet: the chapter invites to activate it"
    assert_nil chapter["charter"]

    wallet = Semos::Wallet.activate!(@me.member, accepted_version: SemosCharter::VERSION)
    get "/api/v1/my/semos/guide/overdraft"
    refute chapter["invite_to_activate"]
    assert_equal [ I18n.t("semos.guide.personal.spendable", amount: Semos.amount(wallet.balance_cents - wallet.floor_cents)) ], chapter["personal"]

    get "/api/v1/my/semos/guide/why"
    assert_nil chapter["previous"]
  end

  test "the spend chapter lists the outlets on sale; the charter, journal and FAQ chapters carry theirs" do
    open_semos!
    pole = @hub.poles.create!(label: "Pépinière-école", canonical_key: "nursery")
    @hub.semos_outlets.create!(pole: pole, title: "Godet", price_cents: 100, member_yearly_cap: 30, pole_wide_cap: true, stock: 4)
    sign_in_as @me
    get "/api/v1/my/semos/guide/spend"
    outlet = chapter["outlets"].sole
    assert_equal [ "Godet", "Pépinière-école", 100 ], outlet.values_at("title", "pole", "price_cents")
    assert_equal "30 par an, plafond commun du pôle · plus que 4", outlet["limits"]
    assert_nil chapter["journal"]

    get "/api/v1/my/semos/guide/charter"
    assert_equal SemosCharter.new(SemosPolicy.current_for(@hub)).articles.size, chapter.dig("charter", "articles").size

    get "/api/v1/my/semos/guide/journal"
    entry = chapter["journal"].find { _1["date"] == "2026-10-01" }
    assert_equal "1 octobre 2026", entry["date_text"]
    refute entry["upcoming"]

    get "/api/v1/my/semos/guide/faq"
    assert_equal SemosGuide.new(SemosPolicy.current_for(@hub)).questions.size, chapter["questions"].size

    get "/api/v1/my/semos/guide/ledger"
    assert_equal [ I18n.t("semos.guide.personal.ledger_size", count: 0) ], chapter["personal"]
  end

  test "an unknown chapter is 404; Semos not open yet is 404 not_open; members of the association only" do
    get "/api/v1/my/semos/guide"
    assert_response :unauthorized
    sign_in_as @me
    get "/api/v1/my/semos/guide"
    assert_response :not_found
    assert_equal "not_open", body.dig("error", "code")

    open_semos!
    get "/api/v1/my/semos/guide/inconnu"
    assert_response :not_found
    assert_equal "not_found", body.dig("error", "code")

    # Un compte d'un hub, sans adhésion à l'ASBL.
    product = Hub.create!(name: "Hub d\'essai", slug: "hub-essai").tap(&:ensure_default_structure!)
    outsider = User.create!(email_address: "ali.produit@exemple.org", password: "password")
    Membership.create!(user: outsider, hub: product, role: "member")
    outsider.member.member_enrollments.destroy_all
    sign_in_as outsider
    get "/api/v1/my/semos/guide"
    assert_response :forbidden
    assert_equal "asbl_members_only", body.dig("error", "code")
  end
end
