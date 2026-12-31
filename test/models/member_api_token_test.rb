require "test_helper"

# La session du portail vue de l'API : aucun droit d'équipe, jamais un `User`.
class MemberApiTokenTest < ActiveSupport::TestCase
  setup do
    @member = Member.create!(email: "ines.portail@exemple.org", name: "Inès Portail", locale: "fr", portal_enabled: true)
    @token = MemberApiToken.new(@member)
  end

  test "elle ne porte aucun scope et n'en accorde aucun, même `projecto` ou `network`" do
    assert_equal [], @token.scopes
    assert_equal [], @token.effective_scopes
    (ApiToken::SCOPES + %w[projecto network]).each do |scope|
      assert_not @token.scope?(scope), scope
      assert_not @token.carries?(scope), scope
    end
  end

  test "elle n'a pas de User, même quand la fiche en a un" do
    with_user = users(:two)
    assert_nil MemberApiToken.new(with_user.member).user
  end

  test "ses écrans sont l'accueil, la profondeur membre, les Semos, la marketplace et les nouvelles" do
    %w[/app /app/ /app/member /app/member/missions/hero-month /app/semos/send /app/marketplace/orders/3 /app/news/9].each do |path|
      assert MemberApiToken.screen?(path), path
    end
    %w[/app/projects /app/academy /app/administration /app/account /app/members /app/network/hubs /app/membership].each do |path|
      assert_not MemberApiToken.screen?(path), path
    end
  end

  test "ses hubs sont ceux de ses adhésions, pas d'autres" do
    MemberEnrollment.create!(member: @member, hub: hubs(:wallonie), structure: structures(:semisto_asbl), status: "active", joined_on: 1.year.ago.to_date)
    assert_equal [ hubs(:wallonie).id ], @token.hubs.pluck(:id)
  end

  test "MemberActor lit la fiche d'un User comme celle d'un Member, et ne remonte jamais d'une fiche à un User" do
    user = users(:two)
    assert_equal user.member, MemberActor.of(user)
    assert_equal user.member, MemberActor.of(user.member)
    assert_nil MemberActor.of(nil)
    assert_equal user, MemberActor.user_of(user)
    assert_nil MemberActor.user_of(user.member)
  end
end
