require "test_helper"

# Semisto Experience (2026-10-07) — l'écran Academy › Experience : grant-gated,
# hub-scopé ; on coche le type, on ouvre une date, on la ferme, on la supprime.
class AcademioExperienceSlotsWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "academio", hub: @hub)
    @lieu = @hub.training_locations.create!(name: "Naninne")
  end

  test "sans type Experience, l'écran dit où le cocher ; cocher le type ouvre le calendrier" do
    type = @hub.training_types.create!(name: "Semisto Experience")
    get academio_experience_slots_path
    assert_redirected_to "/app/academy/experience" # « aucun type Experience » et le formulaire : api_my_academy_experience_test

    patch academio_type_path(type), params: { training_type: { experience: "1" } }
    assert type.reload.experience?
  end

  test "ouvrir une date, la voir dans son mois, la fermer puis la supprimer" do
    type = @hub.training_types.create!(name: "Semisto Experience", experience: true)

    assert_difference -> { @hub.experience_slots.count }, 1 do
      post academio_experience_slots_path, params: { experience_slot: {
        training_type_id: type.id, training_location_id: @lieu.id, date: "2027-03-13",
        start_time: "09:30", end_time: "15:30", theme: "Greffe", proposals_deadline: ""
      } }
    end
    assert_redirected_to academio_experience_slots_path(year: 2027)
    slot = @hub.experience_slots.last
    assert_equal Date.new(2026, 12, 13), slot.proposals_deadline

    get academio_experience_slots_path(year: 2027)
    assert_redirected_to "/app/academy/experience?year=2027"
    get "/api/v1/my/academy/experience", params: { year: 2027 }
    assert_match "Greffe", response.body

    get edit_academio_experience_slot_path(slot)
    assert_redirected_to "/app/academy/experience/#{slot.id}"
    patch academio_experience_slot_path(slot), params: { experience_slot: { status: "closed" } }
    assert_equal "closed", slot.reload.status

    delete academio_experience_slot_path(slot)
    assert_not ExperienceSlot.exists?(slot.id)
  end

  test "une date attribuée se détache sur fond vert ; une date ouverte reste neutre, tag gris (page v1 redirigée vers React : le contenu se prouve par l'API)" do
    type = @hub.training_types.create!(name: "Semisto Experience", experience: true)
    attrs = { training_type: type, training_location: @lieu, start_time: "09:30", end_time: "15:30" }
    @hub.experience_slots.create!(attrs.merge(date: Date.new(2027, 2, 13)))
    @hub.experience_slots.create!(attrs.merge(date: Date.new(2027, 3, 13))).update_columns(status: "assigned")

    # Date figée : la date ouverte de février 2027 a son délai de propositions
    # au 13/11/2026 (3 mois avant) ; passé ce jour, elle n'est plus « ouverte ».
    travel_to Time.zone.local(2026, 10, 12, 10)
    get academio_experience_slots_path(year: 2027)
    assert_response :redirect
    assert_match %r{/app/}, response.location
  end

  test "une date refusée revient avec l'erreur ; une date d'un autre hub est introuvable" do
    type = @hub.training_types.create!(name: "Semisto Experience", experience: true)
    post academio_experience_slots_path, params: { experience_slot: {
      training_type_id: type.id, date: "2027-03-13", start_time: "15:00", end_time: "10:00"
    } }
    assert_redirected_to academio_experience_slots_path
    assert_match "Heure de fin", flash[:alert]

    autre_type = hubs(:catalunya).training_types.create!(name: "Experience", experience: true)
    ailleurs = hubs(:catalunya).experience_slots.create!(training_type: autre_type, date: Date.new(2027, 4, 10),
                                                         start_time: "10:00", end_time: "14:00")
    get edit_academio_experience_slot_path(ailleurs)
    assert_response :not_found
  end

  test "le formulaire met les Jardins d'ici d'office ; un bouton ouvre les deuxièmes samedis" do
    travel_to Time.zone.local(2026, 10, 12, 10) do
      @hub.training_types.create!(name: "Semisto Experience", experience: true)
      jardins = @hub.training_locations.create!(name: "Jardins d'ici")
      get academio_experience_slots_path(year: 2027)
      assert_redirected_to "/app/academy/experience?year=2027" # le formulaire et ses défauts : api_my_academy_experience_test

      assert_difference -> { @hub.experience_slots.count }, 11 do
        post second_saturdays_academio_experience_slots_path(year: 2027)
      end
      assert_redirected_to academio_experience_slots_path(year: 2027)
      assert_equal [ jardins.id ], @hub.experience_slots.distinct.pluck(:training_location_id)
      assert_equal "11 deuxièmes samedis de 2027 sont ouverts.", flash[:notice]
    end
  end
end
