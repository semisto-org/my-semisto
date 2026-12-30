require "test_helper"

# ISC-14 — le PIN de messages (relevé 02-messageboard §Pinned) : ••• → Épingler,
# ≤10 par board ENFORCE AU MODÈLE (pas seulement l'UI), section séparée tout en
# haut du board. Découvert manquant au balayage it. 17 — le seul reste
# fonctionnel du Message Board.
class MessagePinsTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @board = @project.install_tool!(kind: "message_board", name: "Messages", creator: @user).root_recording
  end

  def make_message(title: "Annonce")
    m = Recording.compose!(bucket: @project, creator: @user, parent: @board,
                           recordable: Message.new, title: title)
    m.recordable.update!(body: "<div>corps</div>")
    m
  end

  test "pinning a message puts it in the pinned section at the top, out of the flow" do
    pinned = make_message(title: "Charte du cercle")
    make_message(title: "Message ordinaire")

    patch pin_message_path(pinned)
    assert_redirected_to message_path(pinned)
    assert_not_nil pinned.recordable.reload.pinned_at

    get message_board_path(@board, ancienne: 1)
    assert_select "[data-testid=mb-pinned-section]" do
      assert_select "[data-testid=mb-pinned-row]", text: /Charte du cercle/
    end
    # Épinglé = déplacé en tête, pas dupliqué dans le flux.
    assert_select "[data-testid=mb-message-list] [data-testid=mb-message-row]", count: 1
  end

  test "unpinning returns the message to the flow and hides an empty section" do
    m = make_message
    m.recordable.update!(pinned_at: Time.current)

    patch pin_message_path(m)
    assert_nil m.recordable.reload.pinned_at

    get message_board_path(@board, ancienne: 1)
    assert_select "[data-testid=mb-pinned-section]", 0
    assert_select "[data-testid=mb-message-row]", count: 1
  end

  # ≤10 par board, au MODÈLE (le relevé l'exige : « enforce in the model
  # (validation) not just UI »).
  test "the eleventh pin is refused at the model and the screen says it" do
    10.times { |i| make_message(title: "Épinglé #{i}").recordable.update!(pinned_at: Time.current) }
    eleventh = make_message(title: "Le onzième")

    assert_raises(ActiveRecord::RecordInvalid) do
      eleventh.recordable.update!(pinned_at: Time.current)
    end

    patch pin_message_path(eleventh)
    assert_redirected_to message_path(eleventh)
    assert_nil eleventh.recordable.reload.pinned_at
    # La page du message est celle de l'app React (#293) : le refus voyage dans le flash, qu'elle lit
    # (le vitest `MessageEcrire.test.tsx` prouve que l'écran React le dit aussi, sur `pin_cap`).
    assert_equal I18n.t("flash.messages.pin_cap"), flash[:alert]
  end

  # Le cap est PAR BOARD : un autre projet garde ses dix places.
  test "the cap counts per board, not per hub" do
    10.times { |i| make_message(title: "Plein #{i}").recordable.update!(pinned_at: Time.current) }
    other = Project.create!(hub: @hub, name: "Autre cercle", kind: "circle", creator: @user)
    other.project_memberships.create!(user: @user)
    board2 = other.install_tool!(kind: "message_board", name: "Messages", creator: @user).root_recording
    elsewhere = Recording.compose!(bucket: other, creator: @user, parent: board2,
                                  recordable: Message.new, title: "Ailleurs")

    elsewhere.recordable.update!(pinned_at: Time.current)
    assert_not_nil elsewhere.recordable.reload.pinned_at
  end

  test "a member of another hub cannot pin our message" do
    m = make_message
    foreign = User.create!(email_address: "intrus-pin@example.com", password: "password", kind: "human")
    Membership.create!(user: foreign, hub: hubs(:catalunya), role: "member")
    sign_in_as foreign
    post switch_hub_path(hubs(:catalunya))
    patch pin_message_path(m)
    assert_response :not_found
    assert_nil m.recordable.reload.pinned_at
  end
end
