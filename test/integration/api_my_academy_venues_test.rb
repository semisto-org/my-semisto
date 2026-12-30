require "test_helper"

# Academy › Annuaire › Lieux (2026-12-30): choosing where an activity takes place.
class ApiMyAcademyVenuesTest < ActionDispatch::IntegrationTest
  PNG = Base64.decode64("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==")
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze
  DIRECTORY = "/api/v1/my/academy/directory/venues".freeze
  WRITE = "/api/v1/academio/locations".freeze

  setup do
    @hub = hubs(:wallonie)
    @me = users(:one)
    @hub.training_locations.destroy_all
    InterfaceGrant.find_or_create_by!(user: @me, hub: @hub, interface: "academio") { |g| g.granted_by = @me }
    sign_in_as @me
    post switch_hub_path(@hub)
    Current.hub = @hub
    @venue = @hub.training_locations.create!(name: "Ferme Exemple", address: "Rue du Bois 1, 5530 Yvoir",
                                             latitude: 50.33, longitude: 4.88, capacity: 20, has_room: true)
  end

  teardown { Current.reset }

  def session!(name, on:, member: true, **attributes)
    project = Project.create!(hub: @hub, name: name, kind: "academy", academy_status: "planned", creator: @me, starts_on: on, ends_on: on,
                              access: "invite_only", **attributes)
    project.project_memberships.create!(user: @me) if member
    project.participant_list_root(creator: @me)
    project
  end

  def read(path = "")
    get "#{DIRECTORY}#{path}"
    assert_response :success, response.body
    response.parsed_body.fetch("academy_venues")
  end

  def photo!(user: @me, purpose: "venue_photo", bytes: PNG)
    blob = ApiDirectUpload.reserve!(user: user, hub: @hub, filename: "photo.png", byte_size: bytes.bytesize,
                                    checksum: OpenSSL::Digest::MD5.base64digest(bytes), content_type: "image/png", purpose: purpose)
    blob.upload(StringIO.new(bytes))
    blob.signed_id
  end

  def write(venue = @venue, **params) = patch("#{WRITE}/#{venue.id}", params: params, headers: ORIGIN, as: :json)
  def error_code = response.parsed_body.dig("error", "code")

  test "the list gives each venue with its facts, an unknown fact staying null, and its sessions" do
    session!("À venir", on: Date.current + 20, training_location: @venue)
    session!("Passée", on: Date.current - 20, training_location: @venue)
    venue = read["venues"].sole
    assert_equal [ "Ferme Exemple", "Yvoir", [ 50.33, 4.88 ], 20, true, nil ], venue.values_at("name", "town", "point", "capacity", "has_room", "has_kitchen")
    assert_equal [ 1, 1, "À venir" ], [ venue["upcoming_count"], venue["past_count"], venue["next_session"]["name"] ]
    assert_nil venue["cover_url"]
  end

  test "the sessions to place are upcoming, still on, and open to me" do
    wanted = session!("À placer", on: Date.current + 20, max_participants: 17, requires_accommodation: true)
    session!("Passée", on: Date.current - 20)
    session!("Annulée", on: Date.current + 20).update_columns(academy_status: "cancelled")
    closed = session!("Fermée", on: Date.current + 20, member: false)
    closed.project_memberships.create!(user: users(:two))
    memberships(:one_wallonie).update_column(:role, "member")
    row = read["sessions"].sole
    assert_equal [ wanted.id, 17, true, nil ], row.values_at("id", "people", "needs_accommodation", "venue_id")
  end

  test "an address without a point is being placed" do
    refute read["locating"]
    @venue.update_columns(latitude: nil, longitude: nil)
    assert read["locating"]
  end

  test "a venue: photos in order with captions, notes made safe, history" do
    session = session!("Passée", on: Date.current - 20, training_location: @venue)
    contact = @hub.contacts.create!(kind: "person", first_name: "Léa", last_name: "Exemple")
    Recording.compose!(bucket: session, creator: @me, parent: session.training_root,
                       recordable: Participant.new(contact: contact, status: "registered", source: "manual"), title: "Léa")
    write(description: "<p>Clé sous le pot</p><script>x()</script>", photos: [ { image: photo!, caption: "La salle" }, { image: photo!, caption: "Le verger" } ])
    assert_response :success, response.body

    data = read("/#{@venue.id}")
    assert_equal [ "La salle", "Le verger" ], data["venue"]["photos"].pluck("caption")
    assert_includes data["venue"]["day_notes_html"], "Clé sous le pot"
    refute_includes data["venue"]["day_notes_html"], "<script"
    assert_equal [ "Passée", 1, false ], data["venue"]["history"].sole.values_at("name", "people", "upcoming")
    assert_equal 1, data["attached_sessions"]
    assert_equal 2, read["venues"].sole["photos_count"]
  end

  test "plain notes keep their lines and escape what looks like markup" do
    @venue.update!(description: "Salle : 5 < 10\nClé à gauche")
    assert_includes read("/#{@venue.id}")["venue"]["day_notes_html"], "5 &lt; 10\n<br />Clé"
  end

  test "saving photos: reorder, caption, remove, and nothing at all when one is refused" do
    write(photos: [ { image: photo!, caption: "A" }, { image: photo!, caption: "B" } ])
    a, b = @venue.photos.reload.to_a
    write(photos: [ { id: b.id, caption: "B bis" } ])
    assert_equal [ [ b.id, "B bis" ] ], @venue.photos.reload.pluck(:id, :caption)
    refute TrainingLocationPhoto.exists?(a.id)

    write(name: "Autre nom", photos: [ { image: photo!(bytes: "pas une image"), caption: "" } ])
    assert_response :unprocessable_content
    assert_equal "not_an_image", error_code
    assert_equal [ "Ferme Exemple", 1 ], [ @venue.reload.name, @venue.photos.count ]
  end

  test "a photo must be reserved by me for this use, and never comes from another venue" do
    write(photos: [ { image: photo!(user: users(:two)) } ])
    assert_equal "invalid_signed_id", error_code
    write(photos: [ { image: photo!(purpose: "training_document") } ])
    assert_equal "invalid_signed_id", error_code

    other = @hub.training_locations.create!(name: "Autre lieu", latitude: 50, longitude: 4)
    signed = photo!
    write(other, photos: [ { image: signed } ])
    write(photos: [ { image: signed } ])
    assert_response :unprocessable_content
    write(photos: [ { id: other.photos.reload.sole.id, caption: "Volée" } ])
    assert_response :not_found
    assert_equal 1, other.photos.reload.count
  end

  test "one photo added from a phone goes after the others" do
    write(photos: [ { image: photo!, caption: "A" } ])
    post "#{WRITE}/#{@venue.id}/photos", params: { image: photo!, caption: "B" }, headers: ORIGIN, as: :json
    assert_response :created, response.body
    assert_equal %w[A B], @venue.photos.reload.pluck(:caption)
  end

  test "the gallery stops at its maximum" do
    write(photos: Array.new(TrainingLocationPhoto::MAX_PER_VENUE + 1) { { image: "x" } })
    assert_equal "too_many_photos", error_code
  end

  test "a new address drops the old point, unless the point comes with it" do
    write(address: "Rue Neuve 2, 5000 Namur")
    assert_nil @venue.reload.latitude
    write(address: "Rue Neuve 3, 5000 Namur", latitude: 50.46, longitude: 4.86)
    assert_equal 50.46, @venue.reload.latitude.to_f
  end

  test "a session takes a venue, and gives it back" do
    project = session!("À placer", on: Date.current + 20)
    [ @venue.id, nil ].each do |id|
      patch "/api/v1/projects/#{project.id}/training", params: { training_location_id: id }, headers: ORIGIN, as: :json
      assert_response :success, response.body
      id ? assert_equal(id, project.reload.training_location_id) : assert_nil(project.reload.training_location_id)
    end
  end

  test "the point of an address" do
    stub_singleton(TrainingLocation, :locate, ->(address) { address.include?("Yvoir") ? [ 50.3, 4.8 ] : nil }) do
      get "#{DIRECTORY}/geocode", params: { address: "Yvoir" }
      assert_equal [ 50.3, 4.8 ], response.parsed_body["point"]
      get "#{DIRECTORY}/geocode", params: { address: "Nulle part" }
      assert_response :success
      assert_nil response.parsed_body["point"]
    end
  end

  test "opening the list places the venues that have an address, once" do
    @venue.update_columns(latitude: nil, longitude: nil)
    stub_singleton(TrainingLocation, :locate, ->(*, **) { [ 50.3, 4.8 ] }) { VenueGeocodeJob.perform_now(@hub.id, pause: 0) }
    assert_equal [ 50.3, 4.8 ], @venue.reload.then { |v| [ v.latitude.to_f, v.longitude.to_f ] }
  end

  test "another hub's venue does not exist here, and nothing comes out without the grant" do
    elsewhere = hubs(:catalunya).training_locations.create!(name: "Masia", latitude: 42, longitude: 2)
    refute_includes read["venues"].pluck("name"), "Masia"
    get "#{DIRECTORY}/#{elsewhere.id}"
    assert_response :not_found
    write(elsewhere, photos: [])
    assert_response :not_found

    InterfaceGrant.where(user: @me, hub: @hub, interface: "academio").delete_all
    [ "", "/new", "/#{@venue.id}", "/geocode?address=x" ].each do |path|
      get "#{DIRECTORY}#{path}"
      assert_response :forbidden, path
      refute_includes response.body, "Ferme Exemple"
    end
    write(photos: [])
    assert_response :forbidden
  end
end
