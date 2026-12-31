require "test_helper"

# 2026-10-22 — Contacto › Doublons : voir les groupes, fusionner un groupe.
class ContactoDuplicatesTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @admin = users(:one)
    InterfaceGrant.find_or_create_by!(user: @admin, hub: @hub, interface: "contacto")
    sign_in_as(@admin)
    post switch_hub_path(@hub)
    @former = @hub.contacts.create!(kind: "person", first_name: "Lydie", last_name: "Lambot")
    @stripe = @hub.contacts.create!(kind: "person", first_name: "Lydie", last_name: "LAMBOT", email: "lc@example.org")
    @revenue = @hub.revenues.create!(name: "Inscription — Focus", contact: @stripe, amount_excl_vat_cents: 6000,
                                     vat_rate: "exempt", status: "received", date: Date.new(2026, 7, 27),
                                     received_at: Date.new(2026, 7, 27))
  end

  test "la page redirige vers l'écran React des doublons (groupes et fiche proposée : api_my_contacts_merge_test)" do
    get contacto_duplicates_path
    assert_redirected_to "/app/contacts/duplicates"
  end

  test "fusionner le groupe garde la fiche choisie et y range la recette" do
    post contacto_duplicates_path, params: { keep_id: @former.id, absorbed_ids: [ @stripe.id ] }

    assert_redirected_to contacto_duplicates_path(anchor: "groupes")
    assert_not Contact.exists?(@stripe.id)
    assert_equal @former.id, @revenue.reload.contact_id
    assert_equal "lc@example.org", @former.reload.email
  end

  test "rien de coché : rien ne bouge" do
    post contacto_duplicates_path, params: { keep_id: @former.id }

    assert_redirected_to contacto_duplicates_path
    assert Contact.exists?(@stripe.id)
  end
end
