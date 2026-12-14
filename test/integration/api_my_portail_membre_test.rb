require "test_helper"

# v2, les trois derniers gestes du portail membre : voter pour le Hero du mois,
# pointer la quête du Welcome Day, modérer les annonces du marché.
# (GET/POST /api/v1/my/missions/hero-month, /my/missions/welcome,
# /api/v1/my/marketplace/review). Ce que ce banc gèle, d'après la v1
# (`HeroesTogetherTest`, `WelcomeQuestTest`, `MarketplaceModerationTest`) :
# - Hero du mois : du 1er au 7, une voix changeable, pour quelqu'un qui a semé le
#   mois écoulé, jamais pour soi ; personne ne voit le vote d'un autre ;
# - Welcome Day : les admins seuls (404 sinon) ; le badge tombe une seule fois ;
# - modération : modérateurs désignés et admins, jamais sa propre annonce, un
#   motif pour retirer ; gestes de l'écran seul ;
# - en prise d'identité, tout geste d'écriture est refusé (403 `impersonation_refused`).
# Personnes fictives.
class ApiMyPortailMembreTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    MySemisto::AuthThrottle.reset!
    travel_to Time.zone.local(2026, 12, 3, 10, 0)
    @hub = hubs(:wallonie)
    @admin_user = users(:one)
    @admin = @admin_user.member
    @user = users(:two)
    @member = @user.member
    @member.update!(name: "Mohammad Ali")
    unless @member.asbl_member?
      MemberEnrollment.create!(member: @member, hub: @hub, structure: structures(:semisto_asbl), status: "active", joined_on: 1.year.ago.to_date)
    end
    @mission = Mission.create!(hub: @hub, title: "Tenir la grainothèque", places: 2, status: "open")
  end

  teardown do
    travel_back
    MySemisto::AuthThrottle.reset!
  end

  def json = JSON.parse(response.body)
  def code = json.dig("error", "code")

  def call(verbe, chemin, user, params = {})
    sign_in_as user
    send(verbe, "/api/v1/my#{chemin}", params: params, headers: ORIGINE.dup, as: :json)
  end

  def bearer(user)
    ApiToken.create!(user: user, hub: @hub, name: "cli-#{SecureRandom.hex(3)}", scopes: %w[projecto])
  end

  def with_token(verbe, chemin, user, params = {})
    reset!
    send(verbe, "/api/v1/my#{chemin}", params: params, headers: { "Authorization" => "Bearer #{bearer(user).raw_token}" }, as: :json)
  end

  def impersonate!(superadmin, target)
    superadmin.update!(superadmin: true)
    sign_in_as superadmin
    post switch_hub_path(@hub)
    post network_impersonations_path, params: { user_id: target.id, hub_id: @hub.id }
    assert_equal target, ImpersonationSession.order(:id).last.target_user
  end

  # ── Le Hero du mois ──────────────────────────────────────────────────────
  def sowed!(member, on = Time.zone.local(2026, 11, 10, 9, 0))
    @mission.updates.create!(author: member, body: "<p>Vingt sachets triés</p>", created_at: on)
  end

  test "du 1er au 7 : les candidats sont ceux qui ont semé le mois écoulé, mon vote est le seul dit" do
    sowed!(@member)
    call(:get, "/missions/hero-month", @admin_user, hub_id: @hub.id)
    assert_response :success
    hm = json["hero_month"]
    assert_equal [ @hub.id, "Hero du mois de novembre", true, true ], [ hm["hub"]["id"], hm["title"], hm["open"], hm["can_vote"] ]
    assert_equal [ [ @member.id, false, false ] ], hm["candidates"].map { [ _1["id"], _1["you"], _1["voted"] ] }
    assert_match "Une voix chacun, pas pour soi", hm["intro"]
    assert_empty hm["winners"]

    call(:post, "/missions/hero-month", @admin_user, hub_id: @hub.id, candidate_id: @member.id)
    assert_response :success
    assert_equal [ true ], json["hero_month"]["candidates"].map { _1["voted"] }
    assert_match "Ta voix va à Mohammad Ali", json["notice"]
    assert_equal @member, HeroMonthVote.sole.candidate

    # Le vote d'un autre ne se lit jamais : le candidat ne voit pas qui l'a choisi.
    call(:get, "/missions/hero-month", @user, hub_id: @hub.id)
    assert_equal [ [ true, false ] ], json["hero_month"]["candidates"].map { [ _1["you"], _1["voted"] ] }
  end

  test "une voix, changeable : voter pour quelqu'un d'autre déplace la voix" do
    other = Member.create!(email: "ines@exemple.org", name: "Inès Dubois", locale: "fr")
    MemberEnrollment.create!(member: other, hub: @hub, structure: structures(:semisto_asbl), status: "active", joined_on: 1.year.ago.to_date)
    sowed!(@member)
    sowed!(other)
    call(:post, "/missions/hero-month", @admin_user, hub_id: @hub.id, candidate_id: @member.id)
    call(:post, "/missions/hero-month", @admin_user, hub_id: @hub.id, candidate_id: other.id)
    assert_response :success
    assert_equal other, HeroMonthVote.sole.candidate
  end

  test "pas pour soi, pas hors des 7 premiers jours, pas pour qui n'a pas semé" do
    sowed!(@member)
    call(:post, "/missions/hero-month", @user, hub_id: @hub.id, candidate_id: @member.id)
    assert_response :unprocessable_content
    assert_equal "vote_self", code
    assert_equal 0, HeroMonthVote.count

    call(:post, "/missions/hero-month", @user, hub_id: @hub.id, candidate_id: @admin.id)
    assert_equal "vote_closed", code, "l'admin n'a rien semé"
    assert_match "du 1er au 7", json.dig("error", "message")

    travel_to Time.zone.local(2026, 12, 8, 10, 0)
    call(:post, "/missions/hero-month", @admin_user, hub_id: @hub.id, candidate_id: @member.id)
    assert_equal "vote_closed", code
    assert_equal 0, HeroMonthVote.count
  end

  test "dès le 8 : le résultat, sans candidats ; un hub qui n'est pas le mien est un 404" do
    sowed!(@member)
    HeroMonthVote.create!(hub: @hub, month: Date.new(2026, 11, 1), voter: @admin, candidate: @member)
    travel_to Time.zone.local(2026, 12, 9, 10, 0)
    call(:get, "/missions/hero-month", @admin_user, hub_id: @hub.id)
    hm = json["hero_month"]
    assert_equal [ false, false, [], [ "Mohammad Ali" ] ], [ hm["open"], hm["can_vote"], hm["candidates"], hm["winners"] ]

    call(:post, "/missions/hero-month", @admin_user, hub_id: 0, candidate_id: @member.id)
    assert_response :not_found
  end

  test "voter : un jeton lit et vote ; en prise d'identité on lit, mais on ne vote pas au nom de quelqu'un" do
    sowed!(@member)
    with_token(:get, "/missions/hero-month", @admin_user)
    assert_response :success
    with_token(:post, "/missions/hero-month", @admin_user, hub_id: @hub.id, candidate_id: @member.id)
    assert_response :success
    HeroMonthVote.delete_all

    impersonate!(@admin_user, @user)
    get "/api/v1/my/missions/hero-month", params: { hub_id: @hub.id }, headers: ORIGINE.dup
    assert_response :success
    assert_equal [ true, false ], json["hero_month"].values_at("open", "can_vote")
    post "/api/v1/my/missions/hero-month", params: { hub_id: @hub.id, candidate_id: @member.id }, headers: ORIGINE.dup, as: :json
    assert_response :forbidden
    assert_equal "impersonation_refused", code
    assert_equal 0, HeroMonthVote.count
  end

  # ── Welcome Day ──────────────────────────────────────────────────────────
  test "les admins lisent les trois pas de chacun, ceux qui ont commencé d'abord ; un membre : 404" do
    @member.update!(bio: "<p>Jardinière à Namur, curieuse des haies.</p>", welcome_met_at: nil)
    call(:get, "/missions/welcome", @admin_user)
    assert_response :success
    day = json["welcome_day"]
    assert_match(/Welcome Day.+la quête de Semeur/, day["title"])
    mine = day["members"].find { _1["id"] == @member.id }
    assert_equal [ [ "profile", true ], [ "interest", false ], [ "met", false ] ], mine["steps"].map { [ _1["key"], _1["done"] ] }
    assert mine["can_meet"]
    assert_operator day["members"].index(mine), :<, day["members"].index { _1["id"] == @admin.id } || 99, "commencé avant pas commencé"

    call(:get, "/missions/welcome", @admin_user, q: "mohamm")
    assert_equal [ @member.id ], json["welcome_day"]["members"].map { _1["id"] }

    call(:get, "/missions/welcome", @user)
    assert_response :not_found
    call(:post, "/missions/welcome/#{@member.id}/met", @user)
    assert_response :not_found
    assert_nil @member.reload.welcome_met_at
  end

  test "« A rencontré l'équipe » : la date première reste, le badge tombe une seule fois" do
    @member.update!(bio: "<p>Jardinière à Namur.</p>")
    @mission.interests.create!(member: @member, note: "Partante")
    call(:post, "/missions/welcome/#{@member.id}/met", @admin_user)
    assert_response :success
    assert_match "gagne le badge Semeur", json["notice"]
    badge = @member.member_badges.sole
    assert_equal [ "semeur", @admin ], [ badge.key, badge.awarded_by ]
    met_at = @member.reload.welcome_met_at
    assert met_at
    assert_equal [ false, true ], json["welcome_day"]["members"].find { _1["id"] == @member.id }.values_at("can_meet", "complete")

    travel 1.day
    call(:post, "/missions/welcome/#{@member.id}/met", @admin_user)
    assert_equal 1, @member.member_badges.count
    assert_equal met_at.to_i, @member.reload.welcome_met_at.to_i
  end

  test "pointer : un jeton reçoit 403 screen_only ; en prise d'identité 403 impersonation_refused ; un membre hors de mes hubs : 404" do
    with_token(:post, "/missions/welcome/#{@member.id}/met", @admin_user)
    assert_response :forbidden
    assert_equal "screen_only", code
    assert_nil @member.reload.welcome_met_at

    stranger = Member.create!(email: "lea@exemple.org", name: "Léa Martin", locale: "fr")
    call(:post, "/missions/welcome/#{stranger.id}/met", @admin_user)
    assert_response :not_found
    assert_nil stranger.reload.welcome_met_at

    impersonate!(@user, @admin_user)
    get "/api/v1/my/missions/welcome", headers: ORIGINE.dup
    assert_response :success
    post "/api/v1/my/missions/welcome/#{@member.id}/met", headers: ORIGINE.dup, as: :json
    assert_response :forbidden
    assert_equal "impersonation_refused", code
    assert_nil @member.reload.welcome_met_at
  end

  # ── Modération des annonces ──────────────────────────────────────────────
  def listing!(member = @member, **attrs)
    MarketplaceListing.create!({ hub: @hub, member: member, kind: "product", title: "Figuier greffé",
                                 price_semos: "1", unit: "le figuier", stock: 5,
                                 location_kind: "pickup", location: "Beauvechain", forest_garden_pledge: true }.merge(attrs))
  end

  def moderation_setup
    @hub.semos_policies.create!(SemosPolicy::RATIFIED_2026_09_20.merge(effective_from: Date.new(2026, 10, 1)))
    SemosAccount.ensure_for!(@hub)
  end

  test "un admin lit la file : les annonces en ligne pas relues des AUTRES, la plus ancienne d'abord" do
    first = listing!(title: "Figuier greffé")
    first.update_columns(published_at: 3.days.ago)
    second = listing!(title: "Cours de greffe", kind: "service", unit: "la séance", price_semos: "2")
    own = listing!(@admin, title: "Greffons")
    done = listing!(title: "Déjà vue")
    done.update_columns(validated_at: Time.current)

    call(:get, "/marketplace/review", @admin_user)
    assert_response :success
    queue = json["marketplace_review"]
    assert_equal "Annonces à relire", queue["title"]
    assert_equal [ first.id, second.id ], queue["listings"].map { _1["id"] }
    assert_not_includes queue["listings"].map { _1["id"] }, own.id
    item = queue["listings"].first
    assert_equal [ "Mohammad Ali", "Produit", "1 Semos le figuier" ], [ item["author"]["name"], item["kind_label"], item["price"] ]
  end

  test "un simple membre ne modère pas : la file est un 404" do
    listing!
    call(:get, "/marketplace/review", @user)
    assert_response :not_found
    call(:patch, "/marketplace/review/#{MarketplaceListing.first.id}/approve", @user)
    assert_response :not_found
    assert_not MarketplaceListing.first.validated?
  end

  test "valider : le badge, la phrase de la v1, la file se vide ; jamais sa propre annonce" do
    moderation_setup
    listing = listing!
    own = listing!(@admin, title: "Greffons")

    call(:patch, "/marketplace/review/#{listing.id}/approve", @admin_user)
    assert_response :success
    assert_match "Annonce validée", json["notice"]
    assert_empty json["marketplace_review"]["listings"]
    listing.reload
    assert listing.validated?
    assert_equal @admin, listing.validated_by

    call(:patch, "/marketplace/review/#{own.id}/approve", @admin_user)
    assert_response :forbidden
    assert_equal "own_listing", code
    assert_not own.reload.validated?
  end

  test "valider une annonce déjà retirée ou archivée : 422 not_published ; un autre hub ou un inconnu : 404" do
    moderation_setup
    withdrawn = listing!
    withdrawn.update_columns(status: "withdrawn")
    call(:patch, "/marketplace/review/#{withdrawn.id}/approve", @admin_user)
    assert_response :unprocessable_content
    assert_equal "not_published", code

    call(:patch, "/marketplace/review/0/approve", @admin_user)
    assert_response :not_found
  end

  test "retirer : un motif obligatoire, envoyé à l'auteur ; jamais sa propre annonce" do
    listing = listing!(title: "Cours de djembé")
    call(:patch, "/marketplace/review/#{listing.id}/withdraw", @admin_user, withdrawal_reason: "  ")
    assert_response :unprocessable_content
    assert_equal "reason_required", code
    assert listing.reload.published?

    assert_enqueued_emails 1 do
      call(:patch, "/marketplace/review/#{listing.id}/withdraw", @admin_user, withdrawal_reason: "Le djembé n'a pas de lien avec la forêt comestible.")
    end
    assert_response :success
    assert_match "Mohammad Ali reçoit le motif par email", json["notice"]
    listing.reload
    assert_equal [ true, @admin, "Le djembé n'a pas de lien avec la forêt comestible." ], [ listing.withdrawn?, listing.withdrawn_by, listing.withdrawal_reason ]

    own = listing!(@admin, title: "Greffons")
    call(:patch, "/marketplace/review/#{own.id}/withdraw", @admin_user, withdrawal_reason: "Test")
    assert_response :forbidden
    assert_equal "own_listing", code
    assert own.reload.published?
  end

  test "valider et retirer sont des gestes de l'écran : un jeton lit la file mais reçoit 403 screen_only" do
    listing = listing!
    with_token(:get, "/marketplace/review", @admin_user)
    assert_response :success
    with_token(:patch, "/marketplace/review/#{listing.id}/approve", @admin_user)
    assert_response :forbidden
    assert_equal "screen_only", code
    with_token(:patch, "/marketplace/review/#{listing.id}/withdraw", @admin_user, withdrawal_reason: "x")
    assert_equal "screen_only", code
    assert listing.reload.published?
    assert_not listing.validated?
  end

  test "valider et retirer sont refusés en prise d'identité ; la file se lit" do
    listing = listing!
    impersonate!(@user, @admin_user)
    get "/api/v1/my/marketplace/review", headers: ORIGINE.dup
    assert_response :success
    patch "/api/v1/my/marketplace/review/#{listing.id}/approve", headers: ORIGINE.dup, as: :json
    assert_response :forbidden
    assert_equal "impersonation_refused", code
    patch "/api/v1/my/marketplace/review/#{listing.id}/withdraw", params: { withdrawal_reason: "x" }, headers: ORIGINE.dup, as: :json
    assert_equal "impersonation_refused", code
    assert listing.reload.published?
    assert_not listing.validated?
  end

  # ── Une modératrice désignée, sans être admin ───────────────────────────
  test "une modératrice désignée (pas admin) lit la file, valide l'annonce d'un tiers, mais pas la sienne" do
    moderation_setup
    MarketplaceModerator.create!(hub: @hub, member: @member)
    assert_equal "member", memberships(:two_wallonie).role, "ce n'est pas une admin"
    tiers = Member.create!(email: "ines@exemple.org", name: "Inès Dubois", locale: "fr")
    MemberEnrollment.create!(member: tiers, hub: @hub, structure: structures(:semisto_asbl), status: "active", joined_on: 1.year.ago.to_date)
    d_autrui = listing!(tiers, title: "Greffons de pommier")
    la_sienne = listing!(@member, title: "Figuier greffé")

    call(:get, "/marketplace/review", @user)
    assert_response :success
    assert_equal [ d_autrui.id ], json["marketplace_review"]["listings"].map { _1["id"] }

    call(:patch, "/marketplace/review/#{d_autrui.id}/approve", @user)
    assert_response :success
    assert d_autrui.reload.validated?
    assert_equal @member, d_autrui.validated_by

    call(:patch, "/marketplace/review/#{la_sienne.id}/approve", @user)
    assert_response :forbidden
    assert_equal "own_listing", code
    assert_not la_sienne.reload.validated?
  end

  # ── Isolation avec un vrai second hub ───────────────────────────────────
  def ailleurs!(email: "nuria@exemple.org", name: "Nuria Fictiva")
    other = Member.create!(email: email, name: name, locale: "fr")
    MemberEnrollment.create!(member: other, hub: hubs(:catalunya), structure: structures(:catalunya_default), status: "active", joined_on: 1.year.ago.to_date)
    other
  end

  test "une annonce d'un autre hub : 404 à l'approbation et au retrait, absente de la file d'une modératrice de mon hub" do
    moderation_setup
    MarketplaceModerator.create!(hub: @hub, member: @member)
    chez_moi = listing!(@admin, title: "Greffons")
    ailleurs = listing!(ailleurs!, title: "Empelts", hub: hubs(:catalunya))

    call(:get, "/marketplace/review", @user)
    assert_response :success
    assert_equal [ chez_moi.id ], json["marketplace_review"]["listings"].map { _1["id"] }
    assert_not_includes json["marketplace_review"]["listings"].map { _1["id"] }, ailleurs.id

    call(:patch, "/marketplace/review/#{ailleurs.id}/approve", @user)
    assert_response :not_found
    call(:patch, "/marketplace/review/#{ailleurs.id}/withdraw", @user, withdrawal_reason: "Hors sujet")
    assert_response :not_found
    ailleurs.reload
    assert_not ailleurs.validated?
    assert ailleurs.published?
  end

  test "pointer « a rencontré l'équipe » sur un membre d'un hub que je n'administre pas : 404" do
    memberships(:two_wallonie).update!(role: "admin")
    voisin = ailleurs!
    call(:post, "/missions/welcome/#{voisin.id}/met", @user)
    assert_response :not_found
    assert_nil voisin.reload.welcome_met_at

    call(:get, "/missions/welcome", @user)
    assert_response :success
    assert_not_includes json["welcome_day"]["members"].map { _1["id"] }, voisin.id
  end

  test "voter dans un hub qui n'est pas le mien : 404, aucune voix posée" do
    sowed!(@admin)
    call(:post, "/missions/hero-month", @user, hub_id: hubs(:catalunya).id, candidate_id: @admin.id)
    assert_response :not_found
    assert_equal 0, HeroMonthVote.count
  end
end
