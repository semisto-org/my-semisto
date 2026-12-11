require "test_helper"

# #254 : fallback universel d'avatar : câblage client (onerror → initiales) et,
# côté serveur, un blob absent du disque ne fait plus 500 la page au rendu (URL de
# variante paresseuse, pas de N+1 disque).
class AvatarFallbackWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  def attach_avatar!(user)
    user.avatar.attach(io: File.open(Rails.root.join("test/fixtures/files/avatar.png")),
      filename: "avatar.png", content_type: "image/png")
  end

  test "an avatar image renders with the client-side fallback wiring" do
    attach_avatar!(@user)
    get hub_settings_root_path(ancienne: 1)
    assert_response :success
    assert_select "[data-controller~=avatar]"
    assert_select "[data-controller~=avatar] img[data-action*=?]", "avatar#failed"
    assert_select "[data-controller~=avatar] [data-avatar-target=fallback][hidden]"
  end

  test "a user whose avatar blob is missing on disk does not 500 the page (no disk N+1)" do
    attach_avatar!(@user)
    blob = @user.avatar.blob
    blob.service.delete(blob.key) # orphelin : blob en DB, fichier absent du disque

    get hub_settings_root_path(ancienne: 1)
    assert_response :success # plus de 500 au rendu
    # la pastille d'initiales est là pour prendre le relais si l'image échoue
    assert_select "[data-controller~=avatar] [data-avatar-target=fallback]"
  end
end
