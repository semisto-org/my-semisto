require "application_system_test_case"

# Phase 6b (parité Academy, inc. 5) — édition d'une inscription (covoiturage,
# départ, consentement photo, note interne). Capture desktop + mobile.
class RegistrationEditTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Stage taille douce", kind: "academy", creator: @user)
    @project.project_memberships.create!(user: @user)
    @list = @project.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    contact = @hub.contacts.create!(kind: "person", first_name: "Aurore", last_name: "Florin", email: "aurore@example.com")
    @pr = Recording.compose!(bucket: @project, creator: @user, parent: @list,
                             recordable: Participant.new(contact: contact, status: "confirmed", source: "manual",
                                                         carpooling: "offering", departure_city: "Yvoir",
                                                         departure_postal_code: "5530", departure_country: "Belgique",
                                                         photo_consent: true, internal_note: "Vient avec sa fille."),
                             title: contact.display_name)
  end

  test "the registration edit form shows carpooling, departure, consent, note" do
    sign_in_as @user
    visit edit_participant_path(@pr, ancienne: 1)
    assert_selector "[data-testid=registration-form]"
    assert_selector "[data-testid=reg-carpooling]"
    assert_field "participant[departure_city]", with: "Yvoir"
    assert_selector "[data-testid=reg-photo-consent]"
    screenshot_responsive("registration-edit")
  end
end
