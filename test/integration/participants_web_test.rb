require "test_helper"

class ParticipantsWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Taille douce", kind: "academy", creator: @user)
    @project.project_memberships.create!(user: @user)
    @list = @project.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
  end

  test "add a tariff category and register a participant (creating a contact)" do
    post participant_list_participant_categories_path(@list),
         params: { participant_category: { label: "Tarif standard", price_euros: "85", quota: "12" } }
    category = Recording.where(recordable_type: "ParticipantCategory").order(:created_at).last

    assert_difference -> { Participant.count } => 1, -> { Contact.count } => 1 do
      post participant_list_participants_path(@list),
           params: { participant: { first_name: "Aurore", last_name: "Florin", email: "aurore@example.com", participant_category_id: category.id, status: "registered" } }
    end
    assert_redirected_to participant_list_path(@list)
    assert_equal "Aurore", Contact.find_by!(email: "aurore@example.com").first_name

    # Epic #355 P6 — l'ajout admin d'un participant n'ouvre PLUS l'accès My Semisto :
    # le gate est l'adhésion ASBL (opt-in au 1er paiement, ou promotion explicite).
    member = Member.find_by(email: "aurore@example.com")
    assert member.nil? || !member.asbl_member?,
      "l'ajout admin d'un participant ne crée aucune adhésion ASBL"
  end

  # inc. 5 (parité academy_training_registrations) — édition d'une inscription :
  # covoiturage + départ, consentement photo, note interne.
  test "édite une inscription (covoiturage, départ, consentement, note interne)" do
    contact = current_hub_contact("m@example.com", "Malo")
    pr = Recording.compose!(bucket: @project, creator: @user, parent: @list,
                            recordable: Participant.new(contact: contact, status: "registered", source: "manual"),
                            title: contact.display_name)

    get edit_participant_path(pr, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=registration-form]"
    assert_select "[data-testid=reg-carpooling]"
    assert_select "[data-testid=reg-photo-consent]"

    patch participant_path(pr), params: { participant: {
      status: "confirmed", carpooling: "offering", departure_city: "Yvoir",
      departure_postal_code: "5530", departure_country: "Belgique",
      photo_consent: "1", internal_note: "Vient avec sa fille."
    } }
    assert_response :redirect

    pa = pr.recordable.reload
    assert_equal "confirmed", pa.status
    assert_equal "offering", pa.carpooling
    assert pa.carpooling?
    assert_equal "5530 Yvoir Belgique", pa.departure
    assert pa.photo_consent
    assert_equal "Vient avec sa fille.", pa.internal_note.to_plain_text
  end

  # Les badges covoiturage et consentement et le lien vers la fiche d'inscription
  # sont ceux de l'écran React (api_my_academy_session_test).
  test "la liste v1 d'une formation mène à l'écran React" do
    get participant_list_path(@list)
    assert_redirected_to "/app/academy/sessions/#{@list.id}"
  end

  test "covoiturage invalide refusé" do
    contact = current_hub_contact("x@example.com", "X")
    pr = Recording.compose!(bucket: @project, creator: @user, parent: @list,
                            recordable: Participant.new(contact: contact, status: "registered", source: "manual"), title: "X")
    patch participant_path(pr), params: { participant: { carpooling: "n_importe_quoi" } }
    assert_response :redirect
    assert_not_equal "n_importe_quoi", pr.recordable.reload.carpooling
  end

  private

  def current_hub_contact(email, first)
    @hub.contacts.create!(kind: "person", first_name: first, email: email)
  end
end
