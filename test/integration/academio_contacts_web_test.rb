require "test_helper"

# 2026-10-06 (Michael, pour Mohammad) — l'onglet « Contacts » d'Academy :
# l'annuaire des contacts étiquetés « academy » et la liste des participants.
class AcademioContactsWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "academio", hub: @hub)

    @academy = @hub.tags.find_or_create_by!(name: "academy")
    @trainer = @hub.tags.find_or_create_by!(name: "formateur·rice")
    @venue = @hub.tags.find_or_create_by!(name: "lieu de formation")

    @anne = @hub.contacts.create!(kind: "person", first_name: "Anne", last_name: "Taille", email: "anne@exemple.be")
    @anne.tags = [ @academy, @trainer ]
    @closed = @hub.contacts.create!(kind: "organisation", organisation_name: "Ferme du Bois", notes: "Grange chauffée, 30 places")
    @closed.tags = [ @academy, @venue ]
    @outside = @hub.contacts.create!(kind: "person", first_name: "Paul", last_name: "Ailleurs")
  end

  test "un contact créé depuis Academy reçoit l'étiquette academy d'office" do
    get new_academio_contact_path
    assert_redirected_to "/app/academy/contacts/new" # l'étiquette posée d'office au formulaire : api_my_academy_contacts_test

    post academio_contacts_path, params: { contact: { kind: "person", first_name: "Léa", last_name: "Greffe", tag_list: "formateur·rice" } }
    lea = @hub.contacts.find_by!(first_name: "Léa")
    assert_redirected_to academio_contact_path(lea)
    assert_equal [ "academy", "formateur·rice" ], lea.tags.map(&:name).sort

    # Retirer « academy » à la main ne le fait pas sortir de l'annuaire.
    patch academio_contact_path(lea), params: { contact: { first_name: "Léa", tag_list: "lieu de formation" } }
    assert_equal [ "academy", "lieu de formation" ], lea.reload.tags.map(&:name).sort
  end

  test "la fiche s'ouvre et se commente dans Academy, sans bouton de suppression" do
    get academio_contact_path(@anne)
    assert_redirected_to "/app/academy/contacts/#{@anne.id}"

    assert_difference -> { @anne.recording.comments.count }, 1 do
      post comment_academio_contact_path(@anne), params: { comment: { body: "Rappeler en janvier" } }
    end
    assert_redirected_to academio_contact_path(@anne)

    # Un contact hors annuaire et hors participants ne s'ouvre pas depuis Academy.
    get academio_contact_path(@outside)
    assert_response :not_found
  end

  # 2026-10-08 (Michael) — avant de créer quelqu'un, vérifier qu'il n'est pas
  # déjà dans le CRM sans l'étiquette.
  test "la recherche continue dans tous les contacts du hub, et range un contact trouvé dans l'annuaire" do
    get academio_contacts_path(q: "paul ailleurs")
    assert_redirected_to "/app/academy/directory/network?q=paul+ailleurs" # la recherche hors annuaire : api_my_academy_directory_test

    post add_to_academy_academio_contact_path(@outside)
    assert_redirected_to academio_contact_path(@outside)
    assert_includes @outside.reload.tags.map(&:name), "academy"
    get "/api/v1/my/academy/directory/network", params: { q: "paul" }
    assert_match "Paul", response.body
  end
end
