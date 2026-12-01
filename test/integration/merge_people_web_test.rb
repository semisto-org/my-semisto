require "test_helper"

# Issue #29 — Fusion de contacts en double (« Merge people », Basecamp art. 1182).
# Vit désormais dans Contacto — SEULE surface CRM (décision Michael 2026-07-03) :
# le flux est grant-gated (`contacto`), comme le reste de la lentille. Flux :
# choisir un perdant → un gagnant → écran de résumé → Confirmer.
# Vérifie : garde de grant, isolation hub, report des FK, suppression du perdant,
# log Event, libellés FR.
class MergePeopleWebTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @admin = users(:one)   # admin de Wallonie
    @member = users(:two)  # membre (non-admin) de Wallonie, sans grant contacto
    sign_in_as @admin
    post switch_hub_path(@hub)
    grant_contacto!(@admin) # le flux CRM exige le grant contacto

    @winner = @hub.contacts.create!(kind: "person", first_name: "Léa", last_name: "Martin", email: "lea@example.com")
    @loser  = @hub.contacts.create!(kind: "person", first_name: "Lea", email: "lea.dup@example.com")
  end

  def grant_contacto!(user)
    InterfaceGrant.find_or_create_by!(user: user, interface: "contacto", hub: @hub)
  end

  test "the new merge page lists same-kind candidates and a confirm form (FR labels)" do
    get new_contacto_merge_path(contact_id: @loser.id)
    assert_response :success
    assert_match @loser.display_name, response.body
    # le gagnant candidat (même hub, même kind) apparaît dans la sélection
    assert_match @winner.display_name, response.body
    # libellé FR du design (jamais l'anglais Basecamp verbatim)
    assert_match I18n.t("ui.merge_title"), response.body
    assert_match I18n.t("ui.merge_confirm"), response.body
  end

  # #246 — sans contact_id : écran de choix (200), plus de 404 brut.
  test "the new merge page WITHOUT contact_id renders a chooser, not a raw 404" do
    get new_contacto_merge_path
    assert_response :success
    assert_match I18n.t("ui.merge_pick_intro"), response.body
    # chaque contact du hub est une porte vers l'écran de fusion pré-rempli
    assert_select "[data-testid=merge-candidate]"
    assert_select "a[href=?]", new_contacto_merge_path(contact_id: @loser.id)
    assert_select "a[href=?]", new_contacto_merge_path(contact_id: @winner.id)
  end

  # #246 — isolation hub conservée : un contact_id d'un autre hub → 404 (pas de raise).
  test "the new merge page with a foreign contact_id returns 404 (hub isolation)" do
    foreign = hubs(:catalunya).contacts.create!(kind: "person", first_name: "Pau")
    get new_contacto_merge_path(contact_id: foreign.id)
    assert_response :not_found
  end

  # #246 — porte d'entrée depuis la fiche contact.
  test "the contact page offers a Fusionner avec… entry point" do
    get contacto_contact_path(@loser)
    assert_response :success
    assert_select "a[href=?]", new_contacto_merge_path(contact_id: @loser.id)
  end

  # #246 — porte d'entrée depuis la liste.
  test "the Contacto list offers a merge entry point" do
    get contacto_contacts_path
    assert_response :success
    assert_select "[data-testid=merge-entry]"
    assert_select "a[href=?]", new_contacto_merge_path
  end

  test "the new merge page never proposes a contact of a different kind as winner" do
    org = @hub.contacts.create!(kind: "organisation", organisation_name: "Natagora")
    get new_contacto_merge_path(contact_id: @loser.id)
    assert_response :success
    assert_no_match contacto_contact_path(org), response.body
  end

  test "confirming a merge reassigns associations, deletes the loser, logs an Event" do
    participant = Participant.create!(contact: @loser)
    tag = @hub.tags.create!(name: "bénévole")
    @loser.tags << tag

    assert_difference -> { Contact.count }, -1 do
      assert_difference -> { Event.where(action: "merged").count }, 1 do
        post contacto_merges_path, params: { loser_id: @loser.id, winner_id: @winner.id }
      end
    end

    assert_redirected_to contacto_contact_path(@winner)
    assert_nil Contact.find_by(id: @loser.id)
    assert_equal @winner.id, participant.reload.contact_id
    assert_includes @winner.reload.tags.map(&:name), "bénévole"
  end

  test "a user without the contacto grant cannot reach the merge flow" do
    sign_out
    sign_in_as @member # aucun grant contacto
    post switch_hub_path(@hub)

    get new_contacto_merge_path(contact_id: @loser.id)
    assert_response :redirect # require_interface_grant! redirige vers root

    assert_no_difference -> { Contact.count } do
      post contacto_merges_path, params: { loser_id: @loser.id, winner_id: @winner.id }
    end
    assert_response :redirect
    assert Contact.exists?(@loser.id), "le perdant n'a pas été fusionné sans grant"
  end

  test "merging across hubs is impossible (hub isolation): a foreign winner is rejected" do
    other_hub = hubs(:catalunya)
    foreign = other_hub.contacts.create!(kind: "person", first_name: "Pau")

    # current_hub = wallonie ; on tente de fusionner le perdant wallon vers un gagnant catalan.
    assert_no_difference -> { Contact.count } do
      post contacto_merges_path, params: { loser_id: @loser.id, winner_id: foreign.id }
    end
    # le contrôleur scope par current_hub : le gagnant étranger est introuvable → pas de fusion.
    assert Contact.exists?(@loser.id), "le perdant wallon n'est pas supprimé"
    assert Contact.exists?(foreign.id), "le contact catalan n'est pas touché"
  end

  test "merging a loser from another hub is impossible (loser is hub-scoped)" do
    other_hub = hubs(:catalunya)
    foreign_loser = other_hub.contacts.create!(kind: "person", first_name: "Pau")

    assert_no_difference -> { Contact.count } do
      post contacto_merges_path, params: { loser_id: foreign_loser.id, winner_id: @winner.id }
    end
    assert Contact.exists?(foreign_loser.id)
  end

  # 2026-10-24 (Michael : « aucune info qui me permette de savoir quel contact
  # choisir ») — chaque fiche dit son adresse et ce qu'elle porte ; la recherche
  # filtre ; les doublons repérés sont proposés en premier.
  test "the chooser shows each card's address and what it carries, and filters by search" do
    Participant.create!(contact: @loser)

    get new_contacto_merge_path(q: "lea.dup")
    assert_response :success
    assert_select "[data-testid=merge-candidate]", 1
    assert_match "lea.dup@example.com", response.body
    assert_match "1 inscription", response.body
  end

  test "the keeper step suggests the probable duplicates first" do
    jumeau = @hub.contacts.create!(kind: "person", first_name: "Léa", last_name: "MARTIN")

    get new_contacto_merge_path(contact_id: jumeau.id)
    assert_select "[data-testid=merge-suggestions] input[type=radio][value='#{@winner.id}'][checked]"

    post contacto_merges_path, params: { loser_id: jumeau.id, winner_id: @winner.id, autre_winner_id: "" }
    assert_not Contact.exists?(jumeau.id)
  end
end
