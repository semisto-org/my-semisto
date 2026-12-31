require "test_helper"

# Refonte, étape 6 (2026-10-16) — la rubrique « Personnes » d'Academy :
# participant·es (avec retours et solde dû), formateur·rices, lieux, et
# l'historique de chacun sur sa fiche (Academio::PeopleHistory).
class AcademioPersonnesWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "academio", hub: @hub)

    @lieu = @hub.training_locations.create!(name: "Ferme d'Ahinvaux")
    @christophe = @hub.contacts.create!(kind: "person", first_name: "Christophe", last_name: "Taille")
    @lea = @hub.contacts.create!(kind: "person", first_name: "Léa", last_name: "Martin", email: "lea@example.com")

    @focus = session!("Focus jardin-forêt", starts_on: 20.days.from_now.to_date)
    @ancienne = session!("Taille d'hiver", starts_on: 200.days.ago.to_date)
    @ancienne.update!(status: "archived")

    # Léa : inscrite à Focus (90 € dus, 30 payés), ancienne participante avec un retour.
    focus_list = @focus.training_root
    adult = Recording.compose!(bucket: @focus, creator: @user, parent: focus_list,
                                recordable: ParticipantCategory.new(label: "Adulte", price_cents: 9000)).recordable
    registration = Recording.compose!(bucket: @focus, creator: @user, parent: focus_list,
                                     recordable: Participant.new(contact: @lea, participant_category: adult, status: "registered", source: "manual"),
                                     title: @lea.display_name).recordable
    registration.payments.create!(amount_cents: 3000, status: "paid", kind: "deposit")
    @inscription = registration
    Recording.compose!(bucket: @ancienne, creator: @user, parent: @ancienne.training_root,
                       recordable: Participant.new(contact: @lea, status: "confirmed", source: "manual"), title: @lea.display_name)
    schedule = @ancienne.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
    class_session = Recording.compose!(bucket: @ancienne, creator: @user, parent: schedule,
                                recordable: ScheduleEntry.new(starts_at: 200.days.ago), title: "Jour 1")
    Recording.compose!(bucket: @ancienne, creator: @user, parent: class_session,
                       recordable: SessionFeedback.new(schedule_entry: class_session.recordable, rating: 5, contact: @lea), title: "Retour")
  end

  # 2026-10-28 (Michael) — « comment j'ajoute des personnes à l'annuaire de
  # formateurs ? » : un bouton, qui crée le contact étiqueté « formateur·rice ».
  test "Ajouter un·e formateur·rice crée un contact qui apparaît tout de suite dans la liste" do
    get academio_facilitators_path
    assert_redirected_to "/app/academy/directory/trainers"

    get new_academio_contact_path(role: "facilitator")
    assert_redirected_to "/app/academy/contacts/new?role=facilitator" # le formulaire et ses étiquettes d'office : api_my_academy_contacts_test

    post academio_contacts_path, params: { contact: { kind: "person", first_name: "Nora", last_name: "Saule", tag_list: "academy, formateur·rice" } }
    nora = @hub.contacts.find_by!(first_name: "Nora")
    assert_equal %w[academy formateur·rice], nora.tags.map(&:name).sort

    get "/api/v1/my/academy/directory/trainers"
    assert_match "Nora", response.body
  end

  # 2026-10-27 (demande de Mohammad) — la fiche de la personne montre l'échéancier
  # de chaque inscription (payé, à venir) et mène à « Encaisser », déplié.
  test "la fiche montre l'échéancier et mène à Encaisser dans la formation" do
    get academio_contact_path(@lea)
    assert_redirected_to "/app/academy/contacts/#{@lea.id}" # l'historique et l'échéancier : api_my_academy_contacts_test

    PaymentPlan.define!(@inscription, [
      { label: "Acompte", amount_cents: 3000, due_on: Date.current - 5 },
      { amount_cents: 6000, due_on: Date.current + 30 }
    ])
    get "/api/v1/my/academy/contacts/#{@lea.id}"
    assert_response :success
    assert_match "Acompte", response.body
    rec = Recording.find_by!(recordable: @inscription)

    # An old v1 link keeps its parameter on the way to the v2 screen.
    get participant_list_path(rec.parent_id, collect: rec.id)
    assert_redirected_to "/app/academy/sessions/#{rec.parent_id}?collect=#{rec.id}"
  end

  private

  def session!(name, starts_on:)
    project = Project.create!(hub: @hub, name: name, kind: "academy", creator: @user,
                              training_location: @lieu, starts_on: starts_on, ends_on: starts_on)
    project.project_memberships.create!(user: @user)
    project.participant_list_root(creator: @user)
    project
  end
end
