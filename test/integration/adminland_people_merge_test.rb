require "test_helper"

# « Merge people » (#549) — l'écran Adminland de fusion : récapitulatif chiffré
# AVANT, avertissement définitif, et la règle de périmètre (décision Michael 6) :
# un admin de hub ne fusionne que des comptes mono-hub, sinon superadmin.
class AdminlandPeopleMergeTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @admin = users(:one)
    sign_in_as @admin
    post switch_hub_path(@hub)
    Membership.find_by(user: @admin, hub: @hub).update!(role: "admin")

    @survivor = User.create!(email_address: "gagnant@example.com", password: "password", full_name: "Michael G.")
    @absorbed = User.create!(email_address: "perdant@example.com", password: "password", full_name: "Michael P.")
    Membership.create!(user: @survivor, hub: @hub, role: "member")
    Membership.create!(user: @absorbed, hub: @hub, role: "member")
  end

  test "l'écran montre le récapitulatif chiffré et l'avertissement définitif" do
    projet = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @admin)
    board = projet.install_tool!(kind: "message_board", creator: @admin).root_recording
    Recording.compose!(bucket: projet, creator: @absorbed, parent: board,
                       recordable: Message.new, title: "Un message")

    get adminland_new_people_merge_path(survivor_id: @survivor.id, absorbed_id: @absorbed.id, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=merge-step2]"
    assert_select "[data-testid=merge-counts]" do |noeuds|
      assert_match "1 enregistrement", noeuds.first.text
    end
    assert_select "[data-testid=merge-definitive]"
    assert_select "[data-testid=merge-alias-note]" do |noeuds|
      assert_match @absorbed.email_address, noeuds.first.text
    end
    assert_select "[data-testid=merge-submit]"
  end

  test "un admin fusionne deux comptes mono-hub" do
    absorbed_id = @absorbed.id
    post adminland_people_merges_path(survivor_id: @survivor.id, absorbed_id: @absorbed.id)
    assert_redirected_to adminland_root_path

    assert_not User.exists?(absorbed_id)
    assert @survivor.email_aliases.exists?(email_address: "perdant@example.com")
    assert Event.exists?(action: "user_merged", target: @survivor)
  end

  test "un compte multi-hub bloque l'admin, pas le superadmin" do
    Membership.create!(user: @absorbed, hub: hubs(:catalunya), role: "member")

    get adminland_new_people_merge_path(survivor_id: @survivor.id, absorbed_id: @absorbed.id, ancienne: 1)
    assert_select "[data-testid=merge-blocked]"
    assert_select "[data-testid=merge-step2]", count: 0

    absorbed_id = @absorbed.id
    post adminland_people_merges_path(survivor_id: @survivor.id, absorbed_id: @absorbed.id)
    assert User.exists?(absorbed_id), "la fusion multi-hub ne doit pas passer pour un admin de hub"

    @admin.update!(superadmin: true)
    post adminland_people_merges_path(survivor_id: @survivor.id, absorbed_id: @absorbed.id)
    assert_redirected_to adminland_root_path
    assert_not User.exists?(absorbed_id)
  end

  test "deux fois la même personne : refusé" do
    get adminland_new_people_merge_path(survivor_id: @survivor.id, absorbed_id: @survivor.id, ancienne: 1)
    assert_select "[data-testid=merge-blocked]"
    assert_select "[data-testid=merge-step2]", count: 0
  end

  test "un simple membre n'entre pas" do
    sign_in_as @survivor
    post switch_hub_path(@hub)
    get adminland_new_people_merge_path
    assert_response :redirect
  end
end
