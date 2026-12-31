require "test_helper"

# 2026-10-28 — Espace membres : un membre connecté qui n'est pas dans l'annuaire
# est invité à s'y ajouter (accueil + annuaire). Un clic l'y ajoute ; « Plus
# tard » fait taire l'invitation un mois.
class MySemistoDirectoryInviteTest < ActionDispatch::IntegrationTest
  include PortalOnDedicatedHost

  setup do
    MySemisto::AuthThrottle.reset!
    @member = members(:one_member)
    @member.update!(visible_in_directory: false, directory_invite_snoozed_at: nil)
  end

  teardown { MySemisto::AuthThrottle.reset! }

  def sign_in_portal(member = @member)
    get "/my/auth/verify", params: { token: MySemisto::Token.login_link(member) }
  end

  test "a member absent from the directory is invited on the home and the directory" do
    sign_in_portal
    get "/my"
    assert_select "[data-testid=directory-invite]", 1
    assert_select "[data-testid=directory-invite] h2", text: I18n.t("my_semisto.directory.invite.title")

    get "/my/directory"
    assert_select "[data-testid=directory-invite]", 1
  end

  test "a member already in the directory is not invited" do
    @member.update!(visible_in_directory: true)
    sign_in_portal
    get "/my"
    assert_select "[data-testid=directory-invite]", 0
    get "/my/directory"
    assert_select "[data-testid=directory-invite]", 0
  end

  test "joining puts the member in the directory and lands on the profile" do
    sign_in_portal
    post "/my/directory/join"
    assert_redirected_to "/my/profile"
    assert @member.reload.visible_in_directory

    get "/my/directory"
    assert_select "[data-testid=directory-invite]", 0
    assert_select "[data-testid=dir-stat-members]"
  end

  test "later silences the invitation for a month, then it comes back" do
    sign_in_portal
    post "/my/directory/snooze", headers: { "HTTP_REFERER" => "http://#{PortalOnDedicatedHost::DEDICATED_HOST}/directory" }
    assert_redirected_to "/my/directory"
    assert_not @member.reload.visible_in_directory

    get "/my"
    assert_select "[data-testid=directory-invite]", 0

    # Un mois plus tard (la session, elle, ne dure que 30 jours : on recule la date).
    @member.update!(directory_invite_snoozed_at: (Member::DIRECTORY_INVITE_SNOOZE + 1.day).ago)
    get "/my"
    assert_select "[data-testid=directory-invite]", 1
  end

  test "a member without membership is not invited and cannot join" do
    @member.member_enrollments.destroy_all
    assert_not @member.reload.directory_invite?
  end

  test "an unauthenticated visitor cannot join" do
    post "/my/directory/join"
    assert_redirected_to "/my/login"
    assert_not @member.reload.visible_in_directory
  end
end
