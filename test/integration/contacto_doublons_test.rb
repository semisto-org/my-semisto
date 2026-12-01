require "test_helper"

# 2026-10-22 — Contacto › Doublons : voir les groupes, fusionner un groupe.
class ContactoDoublonsTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @admin = users(:one)
    InterfaceGrant.find_or_create_by!(user: @admin, hub: @hub, interface: "contacto")
    sign_in_as(@admin)
    post switch_hub_path(@hub)
    @ancien = @hub.contacts.create!(kind: "person", first_name: "Lydie", last_name: "Lambot")
    @stripe = @hub.contacts.create!(kind: "person", first_name: "Lydie", last_name: "LAMBOT", email: "lc@example.org")
    @recette = @hub.revenues.create!(name: "Inscription — Focus", contact: @stripe, amount_excl_vat_cents: 6000,
                                     vat_rate: "exempt", status: "received", date: Date.new(2026, 7, 27),
                                     received_at: Date.new(2026, 7, 27))
  end

  test "la page liste le groupe et propose la fiche qui porte la recette" do
    get contacto_doublons_path
    assert_response :success
    assert_select "[data-testid=groupe-doublons]", minimum: 1
    assert_select "input[type=radio][name=garder_id][value='#{@stripe.id}'][checked]"
    assert_select "input[type=checkbox][value='#{@ancien.id}'][checked]"
  end

  test "fusionner le groupe garde la fiche choisie et y range la recette" do
    post contacto_doublons_path, params: { garder_id: @ancien.id, absorber_ids: [ @stripe.id ] }

    assert_redirected_to contacto_doublons_path(anchor: "groupes")
    assert_not Contact.exists?(@stripe.id)
    assert_equal @ancien.id, @recette.reload.contact_id
    assert_equal "lc@example.org", @ancien.reload.email
  end

  test "rien de coché : rien ne bouge" do
    post contacto_doublons_path, params: { garder_id: @ancien.id }

    assert_redirected_to contacto_doublons_path
    assert Contact.exists?(@stripe.id)
  end
end
