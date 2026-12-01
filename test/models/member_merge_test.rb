require "test_helper"

# 2026-10-21 — fusionner les doublons « Gmail perso + @semisto.org » : une seule
# fiche, une seule adhésion par hub, et l'adresse absorbée qui ouvre encore la porte.
class MemberMergeTest < ActiveSupport::TestCase
  setup do
    @user = users(:one)
    @garder = @user.member
    @hub = hubs(:wallonie)
    @absorber = Member.create!(email: "ONE.perso@exemple.org", name: "ONE", locale: "fr")
  end

  test "la fiche sans compte rejoint la personne ; son adresse devient secondaire et ouvre la porte" do
    contact = @hub.contacts.create!(kind: "person", first_name: "One", email: "one.perso@exemple.org", member: @absorber)
    @hub.member_enrollments.find_or_create_by!(member: @garder) { |e| e.membership_type = "adherent"; e.joined_on = Date.current }
    autre = @hub.member_enrollments.create!(member: @absorber, membership_type: "adherent", joined_on: Date.current)
    autre.membership_fees.create!(hub: @hub, source: "paid_online", status: "paid", amount_cents: 2000,
                                  starts_on: Date.current, ends_on: Date.current + 1.year - 1.day)

    MemberMerge.new(survivor: @garder, absorbed: @absorber).perform!

    assert_not Member.exists?(@absorber.id)
    assert_equal [ "one.perso@exemple.org" ], @garder.secondary_emails.confirmed.pluck(:email)
    assert_equal @user, User.find_by_any_email("one.perso@exemple.org")
    assert_equal @user.email_address, @garder.reload.email, "les notifications restent sur la principale"
    assert_equal 1, @hub.member_enrollments.where(member: @garder).count, "une seule adhésion par hub"
    assert_equal 1, @hub.member_enrollments.find_by(member: @garder).membership_fees.where(source: "paid_online").count
    assert_equal @garder, contact.reload.member
  end

  test "refuse d'absorber une fiche qui a un compte" do
    assert_raises(MemberMerge::Error) { MemberMerge.new(survivor: @absorber, absorbed: @garder).perform! }
  end

  test "fusion de comptes : keep_email_for_login fait de l'email absorbé une secondaire, pas une simple trace" do
    absorbed = users(:two)
    UserMerge.new(survivor: @user, absorbed: absorbed, actor: @user, keep_email_for_login: true).perform!
    assert_equal @user, User.find_by_any_email("two@example.com")
    assert_empty @user.email_aliases.reload
  end

  test "la liste des doublons regroupe par nom, accents et ordre ignorés, et garde la fiche qui a un compte" do
    @garder.update!(name: "Antoine Fontainas")
    @absorber.update!(name: "FONTAINAS Antoine")
    groupe = AdressesDoublons.groupes.find { _1.cle == "antoine fontainas" }
    assert_equal @garder, groupe.garder
    assert_equal [ @absorber ], groupe.absorber
    assert_match "absorber : ##{@absorber.id} one.perso@exemple.org", AdressesDoublons.to_text([ groupe ])
  end
end
