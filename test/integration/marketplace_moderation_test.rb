require "test_helper"

# 2026-10-28 — la marketplace des membres, étape 2 : la modération. Un
# modérateur (désigné, ou admin du hub) valide une annonce (badge, 0,1 Semos du
# pot commun pour l'auteur, 5 par mois au plus) ou la retire avec un motif
# envoyé à l'auteur. Le badge tombe si le titre ou le type change.
class MarketplaceModerationTest < ActionDispatch::IntegrationTest
  include PortalOnDedicatedHost

  include ActionMailer::TestHelper

  setup do
    MySemisto::AuthThrottle.reset!
    @hub = hubs(:wallonie)
    @hub.semos_policies.create!(SemosPolicy::RATIFIED_2026_09_20.merge(effective_from: Date.new(2026, 10, 1)))
    SemosAccount.ensure_for!(@hub)
    @admin = members(:one_member) # admin du hub : modère sans être désigné
    @author = members(:two_member)
    @author.update!(name: "Mohammad Ali")
    @moderator = Member.create!(email: "julie@example.com", name: "Julie Martin", locale: "fr")
    @hub.member_enrollments.create!(member: @moderator, structure: @hub.structures.first, status: "active")
    @pot = SemosAccount.system!(@hub, :community_pot)
  end

  teardown { MySemisto::AuthThrottle.reset! }

  def sign_in_portal(member) = get("/my/auth/verify", params: { token: MySemisto::Token.login_link(member) })

  def listing!(member = @author, **attrs)
    MarketplaceListing.create!({ hub: @hub, member: member, kind: "product", title: "Figuier greffé",
                                 price_semos: "1", unit: "le figuier", stock: 5,
                                 location_kind: "pickup", location: "Beauvechain", forest_garden_pledge: true }.merge(attrs))
  end

  def fund_pot!(cents)
    Semos::Ledger.post!(debit: SemosAccount.system!(@hub, :emission), credit: @pot, amount_cents: cents, kind: "invoice_fee")
  end

  def wallet! = Semos::Wallet.activate!(@author, accepted_version: SemosCharter::VERSION)

  test "un modérateur désigné valide : badge, et 0,1 Semos du pot commun à l'auteur" do
    MarketplaceModerator.assign!(@hub, [ @moderator.id ])
    wallet = wallet!
    before = wallet.balance_cents
    fund_pot!(100)
    listing = listing!

    sign_in_portal(@moderator)
    get "/my/marketplace"
    assert_select "[data-testid=marketplace-review-link]", text: /À relire \(1\)/
    get "/my/marketplace/review"
    assert_select "[data-testid=marketplace-review-item]", 1

    patch "/my/marketplace/#{listing.id}/approve", params: { from: "review" }
    assert_redirected_to "/my/marketplace/review"
    follow_redirect!
    assert_match "Annonce validée. Mohammad Ali reçoit 0,1 Semos du pot commun.", response.body
    assert_select "[data-testid=marketplace-review-empty]"

    listing.reload
    assert listing.validated?
    assert_equal @moderator, listing.validated_by
    assert listing.reward.paid?
    assert_equal before + 10, wallet.balance_cents
    assert_equal 90, @pot.balance_cents
    assert_equal "pot_payout", listing.reward.semos_entry.kind
    assert Semos::Ledger.verify_chain.ok?

    sign_in_portal(@author)
    get "/my/marketplace/#{listing.id}"
    assert_select "[data-testid=marketplace-status-validated]"
    assert_select "[data-testid=marketplace-reward]", text: /tu as reçu 0,1 Semos du pot commun/
    assert_select "[data-testid=marketplace-moderation]", 0
  end

  test "un simple membre ne modère pas, et personne ne valide sa propre annonce" do
    listing = listing!
    sign_in_portal(@moderator)
    get "/my/marketplace/review"
    assert_response :not_found
    patch "/my/marketplace/#{listing.id}/approve"
    assert_response :not_found
    assert_not listing.reload.validated?

    own = listing!(@admin, title: "Greffons")
    sign_in_portal(@admin)
    get "/my/marketplace/review"
    assert_select "[data-testid=marketplace-review-item]", 1, "l'annonce de l'admin n'est pas dans sa file"
    patch "/my/marketplace/#{own.id}/approve"
    follow_redirect!
    assert_match "Tu ne modères pas tes propres annonces", response.body
    assert_not own.reload.validated?
  end

  test "pot vide : la récompense reste à verser, et part la nuit où le pot est réalimenté" do
    wallet = wallet!
    before = wallet.balance_cents
    listing = listing!
    reward = listing.validate_by!(@admin)
    assert reward.pending?
    assert_equal before, wallet.balance_cents

    sign_in_portal(@author)
    get "/my/marketplace/#{listing.id}"
    assert_select "[data-testid=marketplace-reward]", text: /à verser dès que le pot commun le permet/

    assert_equal 0, MarketplaceRewardsJob.perform_now
    fund_pot!(50)
    assert_equal 1, MarketplaceRewardsJob.perform_now
    assert reward.reload.paid?
    assert_equal before + 10, wallet.balance_cents
  end

  test "au-delà du plafond mensuel, le badge sans la récompense ; une annonce ne rapporte qu'une fois" do
    MarketplaceReward.set_monthly_cap!(@hub, 1)
    wallet!
    fund_pot!(100)
    first = listing!
    second = listing!(title: "Confiture de cornouilles")
    assert first.validate_by!(@admin)
    assert_nil second.validate_by!(@admin)
    assert second.reload.validated?
    assert_nil second.reward

    # Le titre change : le badge tombe ; validée à nouveau, elle ne rapporte plus.
    first.update!(title: "Figuier greffé de 3 ans", forest_garden_pledge: true)
    assert_not first.reload.validated?
    MarketplaceReward.set_monthly_cap!(@hub, 5)
    assert_no_difference -> { MarketplaceReward.count } do
      first.validate_by!(@admin)
    end
    assert first.reload.validated?

    # Une correction de la description garde le badge.
    first.update!(description: "<p>Plus de détails.</p>")
    assert first.reload.validated?
  end

  test "retirer demande un motif, l'auteur le reçoit par email, le lit, corrige et remet en ligne" do
    listing = listing!(title: "Cours de djembé")
    sign_in_portal(@admin)
    patch "/my/marketplace/#{listing.id}/withdraw", params: { withdrawal_reason: "" }
    follow_redirect!
    assert_match "Indique le motif du retrait", response.body
    assert listing.reload.published?

    assert_enqueued_emails 1 do
      patch "/my/marketplace/#{listing.id}/withdraw", params: { withdrawal_reason: "Le djembé n'a pas de lien avec le jardin-forêt." }
    end
    listing.reload
    assert listing.withdrawn?
    assert_equal @admin, listing.withdrawn_by
    perform_enqueued_jobs
    mail = ActionMailer::Base.deliveries.last
    assert_equal [ @author.email ], mail.to
    assert_match "Cours de djembé", mail.subject
    assert_match "Le djembé n'a pas de lien avec le jardin-forêt.", mail.text_part.body.to_s

    sign_in_portal(@moderator)
    get "/my/marketplace/#{listing.id}"
    assert_response :not_found
    get "/my/marketplace"
    assert_no_match "Cours de djembé", response.body

    sign_in_portal(@author)
    get "/my/marketplace/#{listing.id}"
    assert_select "[data-testid=marketplace-withdrawal-reason]", text: /Le djembé n'a pas de lien/
    patch "/my/marketplace/#{listing.id}/republish"
    assert listing.reload.published?
    assert_not listing.validated?
  end

  test "Réglages : les admins désignent les modérateurs et fixent le plafond" do
    sign_in_as users(:one)
    post switch_hub_path(@hub)
    get "/hub_settings?ancienne=1"
    assert_select "[data-testid=hub-settings-marketplace-link]"
    get "/hub_settings/marketplace"
    assert_redirected_to "/app/hub/settings/marketplace"
    get "/api/v1/my/hub/settings/marketplace"
    assert_equal 5, response.parsed_body["hub_reglages_marketplace"]["monthly_reward_cap"], "le plafond par défaut"

    patch "/hub_settings/marketplace", params: { moderator_ids: [ @moderator.id, "" ], monthly_reward_cap: "3" }
    assert_redirected_to "/hub_settings/marketplace"
    assert_equal [ @moderator ], MarketplaceModerator.members_for(@hub).to_a
    assert_equal 3, MarketplaceReward.monthly_cap(@hub.reload)

    patch "/hub_settings/marketplace", params: { monthly_reward_cap: "-1" }
    assert_match "Le plafond doit être un nombre entier", flash[:alert]
    assert_equal 3, MarketplaceReward.monthly_cap(@hub.reload)
  end
end
