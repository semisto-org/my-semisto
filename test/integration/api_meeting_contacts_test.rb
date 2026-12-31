require "test_helper"

# « Cités dans cette réunion » (Michael, 2026-12-24, CRM lot 4): the contacts
# named in what a meeting left in writing, attached to their card in one click.
class ApiMeetingContactsTest < ActionDispatch::IntegrationTest
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @me = users(:one)
    InterfaceGrant.find_or_create_by!(user: @me, hub: @hub, interface: "contacto") { |g| g.granted_by = @me }
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @me)
    @project.project_memberships.create!(user: @me)
    schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @me).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @me, parent: schedule,
      recordable: ScheduleEntry.new(starts_at: Time.zone.parse("2026-12-18 09:00"), ends_at: Time.zone.parse("2026-12-18 17:00")),
      title: "Semisto Day")
    @entry = @recording.recordable
    @entry.update!(minutes: "<p>Hélène Marchal attend notre visite. La Ferme du Bois a rappelé.</p>")
    @entry.agenda_items.create!(kind: "point", title: "Écoles", position: 0, description: "<p>Voir avec MARCHAL Helene pour la cour. Les Jardins d’Ici ? Pas cette fois.</p>")
    @helene = @hub.contacts.create!(kind: "person", first_name: "Hélène", last_name: "Marchal")
    @closed = @hub.contacts.create!(kind: "organisation", organisation_name: "Ferme du Bois")
    @hub.contacts.create!(kind: "person", first_name: "Hélène", last_name: "Dupont")
    @hub.contacts.create!(kind: "person", first_name: "Paul", last_name: "Bois")
    @hub.contacts.create!(kind: "person", first_name: @me.first_name.presence || "Moi", last_name: @me.last_name.presence || "Même", email: @me.email_address)
    @entry.update!(minutes: "#{@entry.minutes.body.to_html}<p>#{@me.first_name} #{@me.last_name} anime.</p>") if @me.first_name.present? && @me.last_name.present?
    sign_in_as @me
    post switch_hub_path(@hub)
  end

  def json = JSON.parse(response.body)
  def cited = get("/api/v1/my/meetings/#{@recording.id}/contacts").then { json["meeting_contacts"] }

  test "full names only, accents and case aside, never the team" do
    list = cited
    assert_equal [ "Ferme du Bois", "Hélène MARCHAL" ], list.map { |c| c["name"] }
    assert_equal "Hélène Marchal attend notre visite.", list.find { |c| c["id"] == @helene.id }["excerpt"]
    assert_equal "La Ferme du Bois a rappelé.", list.find { |c| c["id"] == @closed.id }["excerpt"]
    assert list.none? { |c| c["attached"] }
  end

  test "attached once, as a meeting on its day, with the sentence and the way back" do
    assert_difference -> { @helene.interactions.count }, 1 do
      2.times { post "/api/v1/my/meetings/#{@recording.id}/contacts/#{@helene.id}/attach", headers: ORIGIN, as: :json }
    end
    assert_response :created
    trace = @helene.interactions.sole
    assert_equal [ "meeting", @me, Time.zone.parse("2026-12-18 09:00"), @entry ], [ trace.kind, trace.author, trace.occurred_at, trace.schedule_entry ]
    assert_includes trace.body.body.to_html, "/app/meetings/#{@recording.id}"
    assert_includes trace.body.to_plain_text, "« Hélène Marchal attend notre visite. »"
    assert cited.find { |c| c["id"] == @helene.id }["attached"]
  end

  test "a contact the meeting does not name is refused" do
    other = @hub.contacts.create!(kind: "person", first_name: "Zoé", last_name: "Absente")
    post "/api/v1/my/meetings/#{@recording.id}/contacts/#{other.id}/attach", headers: ORIGIN, as: :json
    assert_response :unprocessable_content
    assert_equal 0, other.interactions.count
  end

  test "without the Contacts lens, nothing is said" do
    InterfaceGrant.where(user: @me, hub: @hub, interface: "contacto").delete_all
    get "/api/v1/my/meetings/#{@recording.id}/contacts"
    assert_response :forbidden
  end
end
