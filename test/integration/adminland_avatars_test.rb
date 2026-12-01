require "test_helper"

# #76 — admins can set/remove any member's avatar from Adminland › Personnes. The
# lookup is scoped through the hub's memberships (isolation) and the avatar lives
# on the global User; admin-only via Adminland::BaseController.
class AdminlandAvatarsTest < ActionDispatch::IntegrationTest
  setup do
    @admin  = users(:one) # admin in wallonie
    @member = users(:two) # member in wallonie
    @hub    = hubs(:wallonie)
    @membership = @hub.memberships.find_by!(user: @member)
  end

  def avatar_upload
    fixture_file_upload("avatar.png", "image/png")
  end

  test "an admin sets another member's avatar" do
    sign_in_as @admin
    post switch_hub_path(@hub)

    assert_not @member.avatar.attached?
    patch avatar_hub_settings_person_path(@membership), params: { user: { avatar: avatar_upload } }
    assert_redirected_to hub_settings_people_path
    assert @member.reload.avatar.attached?, "the targeted member's avatar should be set"
    assert_not @admin.reload.avatar.attached?, "the admin's own avatar must not change"
  end

  test "an admin removes another member's avatar" do
    @member.avatar.attach(io: file_fixture("avatar.png").open, filename: "avatar.png", content_type: "image/png")
    sign_in_as @admin
    post switch_hub_path(@hub)

    delete avatar_hub_settings_person_path(@membership)
    assert_redirected_to hub_settings_people_path
    assert_not @member.reload.avatar.attached?
  end

  test "a non-admin cannot edit avatars via Adminland" do
    sign_in_as @member # member, not admin
    post switch_hub_path(@hub)

    patch avatar_hub_settings_person_path(@membership), params: { user: { avatar: avatar_upload } }
    assert_response :redirect # require_admin bounces to root
    assert_not @member.reload.avatar.attached?
  end

  test "the people screen renders per-person avatar controls for an admin" do
    sign_in_as @admin
    post switch_hub_path(@hub)
    get hub_settings_people_path
    assert_response :success
    assert_select "[data-testid=person-avatar-input]"
  end
end
