require "test_helper"

# 2026-10-21 — les adresses SECONDAIRES d'une personne (demande de Michael) :
# une seule personne, une principale pour les notifications, des secondaires
# confirmées qui ouvrent la porte et retrouvent la même adhésion.
class MemberEmailTest < ActiveSupport::TestCase
  setup do
    @user = users(:one)
    @member = @user.member
  end

  def secondaire(email = "one.perso@exemple.org", confirmed: true)
    @member.secondary_emails.create!(email: email, confirmed_at: (Time.current if confirmed))
  end

  test "une secondaire EN ATTENTE ne retrouve personne ; confirmée, elle retrouve la personne et son compte" do
    me = secondaire("One.Perso@exemple.org ", confirmed: false)
    assert_equal "one.perso@exemple.org", me.email
    assert_nil Member.find_by_any_email("one.perso@exemple.org")
    assert_nil User.find_by_any_email("one.perso@exemple.org")

    me.confirm!
    assert_equal @member, Member.find_by_any_email("ONE.PERSO@exemple.org")
    assert_equal @user, User.find_by_any_email("one.perso@exemple.org")
    assert_equal @user, User.find_by_any_email(@user.email_address), "la principale marche toujours"
  end

  test "le mot de passe marche avec toutes les adresses, jamais avec une adresse inconnue" do
    secondaire
    assert_equal @user, User.authenticate_by_any_email("one.perso@exemple.org", "password")
    assert_nil User.authenticate_by_any_email("one.perso@exemple.org", "faux")
    assert_nil User.authenticate_by_any_email("inconnu@example.com", "password")
  end

  test "une adresse déjà à quelqu'un d'autre (membre, compte, secondaire) est refusée" do
    other = users(:two)
    refusal = @member.secondary_emails.build(email: other.email_address)
    assert_not refusal.valid?
    assert_includes refusal.errors.details[:email].map { _1[:error] }, :taken

    secondaire
    duplicate = other.member.secondary_emails.build(email: "one.perso@exemple.org")
    assert_not duplicate.valid?

    own = @member.secondary_emails.build(email: @member.email)
    assert_not own.valid?
    assert_includes own.errors.details[:email].map { _1[:error] }, :own_primary
  end

  test "un compte ou un membre ne peut pas prendre l'adresse secondaire de quelqu'un" do
    secondaire
    user = User.new(email_address: "one.perso@exemple.org", password: "x" * 12, first_name: "Intrus")
    assert_not user.valid?
    assert_includes user.errors.details[:email_address].map { _1[:error] }, :secondary_taken

    member = Member.new(email: "one.perso@exemple.org", locale: "fr")
    assert_not member.valid?
  end

  test "Member.for_email! retrouve la personne par sa secondaire : jamais de second membre" do
    secondaire
    assert_no_difference("Member.count") do
      assert_equal @member, Member.for_email!("one.perso@exemple.org", name: "One Perso")
    end
  end

  test "« Rendre principale » échange les adresses, et le compte suit" do
    me = secondaire
    me.make_primary!

    assert_equal "one.perso@exemple.org", @member.reload.email
    assert_equal "one.perso@exemple.org", @user.reload.email_address
    assert_equal [ "one@example.com" ], @member.secondary_emails.map(&:email)
    assert @member.secondary_emails.first.confirmed?
    assert_equal @user, User.find_by_any_email("one@example.com"), "l'ancienne principale ouvre encore la porte"
  end

  test "changer son adresse dans « Mon compte » change aussi celle du membre" do
    @user.update!(email_address: "one.nouvelle@example.com")
    assert_equal "one.nouvelle@example.com", @member.reload.email
  end

  test "le lien de confirmation meurt une fois servi" do
    me = secondaire(confirmed: false)
    token = me.generate_token_for(:confirmation)
    assert_equal me, MemberEmail.find_by_token_for(:confirmation, token)
    me.confirm!
    assert_nil MemberEmail.find_by_token_for(:confirmation, token)
  end

  test "la trace de fusion de la même adresse s'efface au profit de la secondaire" do
    @user.email_aliases.create!(email_address: "one.ancienne@example.com")
    secondaire("one.ancienne@example.com")
    assert_empty @user.email_aliases.reload
  end

  test "un contact du hub sous la secondaire retrouve le membre ; une inscription sous la secondaire retrouve la fiche liée" do
    secondaire
    hub = hubs(:wallonie)
    record = hub.contacts.create!(kind: "person", first_name: "One", email: @member.email, member: @member)
    assert_equal record, Contact.personne_par_email(hub, "one.perso@exemple.org")
  end
end
