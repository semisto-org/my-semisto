require "test_helper"

# v2 : la page d'une réunion en lecture (`GET /api/v1/my/meetings/:id`), jumelle
# de l'écran v1 `schedule_entries#show`. Garde : l'événement ouvrable, outil
# éteint = 404 ; aucun effet de bord.
class ApiMyMeetingsTest < ActionDispatch::IntegrationTest
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @organizer = users(:one)
    @member = users(:two)
    @hub = hubs(:wallonie)
    sign_in_as @member
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @organizer, access: "invite_only")
    [ @organizer, @member ].each { |u| @project.project_memberships.create!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @organizer).root_recording
    @type = @hub.meeting_types.create!(name: "Réunion d'équipe")
    @previous_value = reunion("Réunion d'équipe : octobre", 30.days.ago)
    @rec = reunion("Réunion d'équipe : novembre", 2.days.ago, location: "Salle du verger · https://meet.exemple.org/abc")
    @entry = @rec.recordable
    @entry.designate_organizers!([ @organizer.id ])
    @entry.designate_participants!([ @organizer.id, @member.id ])
  end

  def reunion(title, at_time, **attrs)
    Recording.compose!(bucket: @project, creator: @organizer, parent: @schedule, title: title,
                       recordable: ScheduleEntry.new(starts_at: at_time.change(hour: 9), ends_at: at_time.change(hour: 11), meeting_type: @type, **attrs))
  end

  def read(id = @rec.id)
    get "/api/v1/my/meetings/#{id}"
    assert_response :success
    JSON.parse(response.body)["meeting"]
  end

  test "reads the header, the neighbours, the agenda with its notes, the notes, the actions and the minutes" do
    Current.set(user: @organizer) do
      point = @entry.agenda_items.create!(title: "Budget 2027", duration_minutes: 20, owner: @organizer, position: 0)
      point.update!(description: "<div>Les <strong>chiffres</strong><script>alert(1)</script><img src=x onerror=alert(2)></div>")
      @entry.agenda_items.create!(kind: "pause", duration_minutes: 10, position: 1)
      AgendaNote.write!(agenda_item: point, user: @organizer, html: "<div>On garde l'enveloppe.</div>")
      point.cover!(@organizer)
      @entry.meeting_notes.create!(user: @organizer, body: "<div>Mes notes</div>")
      @entry.meeting_actions.create!(body: "Demander un second devis", created_by: @organizer, owner: @organizer)
      @entry.update!(minutes: "<div>Décisions : on garde l'enveloppe.</div>", meeting_started_at: 2.days.ago.change(hour: 9), meeting_ended_at: 2.days.ago.change(hour: 11))
    end

    Current.set(user: @member) { @entry.meeting_notes.create!(user: @member, body: "") }

    m = read
    assert_equal "Réunion d'équipe : novembre", m["title"]
    assert_equal "/schedule_entries/#{@rec.id}", m["url_v1"]
    assert_equal({ "id" => @project.id, "name" => "Coordination", "url" => "/app/projects/#{@project.id}" }, m["project"])
    assert_equal "Salle du verger", m["location"]
    assert_nil m["video_url"], "an ended meeting is no longer joinable"
    assert_equal "ended", m["status"]
    assert_equal "/app/meetings/types/#{@type.id}", m.dig("type", "url")
    assert_equal "/app/meetings/#{@previous_value.id}", m.dig("previous", "url")
    assert_nil m["next"]
    assert_equal [ @organizer.display_name ], m["organizers"]
    assert_equal 2, m["participants"].size

    budget, pause = m["agenda"]
    assert_equal [ "Budget 2027", "point", 20, "covered", @organizer.display_name ], budget.values_at("title", "kind", "duration_minutes", "state", "owner")
    assert_includes budget["description_html"], "<strong>chiffres</strong>"
    assert_no_match(/<script|onerror/, budget["description_html"], "rich text is served sanitized")
    assert_includes budget["note_html"], "On garde l'enveloppe."
    assert_equal [ "pause", "pause", nil ], pause.values_at("kind", "state", "note_html")

    assert_equal [ @organizer.display_name ], m["meeting_notes"].map { |n| n["author"] }, "an empty note is not shown"
    action = m["actions"].sole
    assert_equal [ "Demander un second devis", "outstanding", [ @organizer.display_name ] ], action.values_at("body", "state", "assignees")
    assert_includes m.dig("minutes", "html"), "Décisions"
  end

  # #381 : la carte du panneau Agenda ne lit que le lieu de formation du projet, jamais un géocodage.
  test "training_location: the project's training location with coordinates, else null; never one of another hub" do
    assert_nil read["training_location"], "no training location on the project"

    venue = @hub.training_locations.create!(name: "Verger des Tilleuls", address: "Rue du Verger 12, 5000 Namur")
    @project.update!(training_location: venue)
    assert_nil read["training_location"], "a training location without coordinates draws no map"

    venue.update!(latitude: "50.466900", longitude: "4.867500")
    assert_equal({ "name" => "Verger des Tilleuls", "address" => "Rue du Verger 12, 5000 Namur", "latitude" => 50.4669, "longitude" => 4.8675 }, read["training_location"])

    venue.update!(address: "")
    assert_nil read.dig("training_location", "address"), "a blank address is null, not an empty line"

    # A row from another hub (the model refuses it, an old row could still carry it): it never leaks.
    elsewhere = hubs(:catalunya).training_locations.create!(name: "Mas des Oliviers", address: "Carrer Major 3", latitude: 41.4, longitude: 2.17)
    @project.update_column(:training_location_id, elsewhere.id)
    assert_nil read["training_location"]
    refute_includes response.body, "Mas des Oliviers"
    refute_includes response.body, "Carrer Major"
  end

  test "the organizer gestures are offered to an organizer who writes in the project, never to a participant" do
    m = read
    assert_not m["can_organize"], "a participant does not hold the agenda"
    assert_empty m["owner_options"]

    sign_in_as @organizer
    post switch_hub_path(@hub)
    # A project member who is not invited stays out of the point-owner picker.
    colleague = User.create!(email_address: "collegue-odj@exemple.org", password: "secret-123456", first_name: "Cole", last_name: "Gue")
    @project.project_memberships.create!(user: colleague)
    m = read
    assert m["can_organize"]
    assert_equal [ @organizer.id, @member.id ].sort, m["owner_options"].map { |o| o["id"] }.sort
    refute_includes m["owner_options"].map { |o| o["id"] }, colleague.id

    Current.set(user: @organizer) { @entry.update!(cancelled_at: Time.current) }
    m = read
    assert_not m["can_organize"], "a cancelled meeting offers no organizer gesture"
    assert_empty m["owner_options"]
  end

  test "a running meeting with a video link; outside meeting mode, no agenda, status nor minutes" do
    Current.set(user: @organizer) { @entry.update!(starts_at: 10.minutes.ago, ends_at: 1.hour.from_now, meeting_started_at: 5.minutes.ago, minutes: "<div>Brouillon</div>") }
    m = read
    assert_equal "running", m["status"]
    assert_equal "https://meet.exemple.org/abc", m["video_url"]
    # v1 shows the minutes of a running meeting too (`_details`, `skip_minutes:
    # meeting_ended?`); only the ended meeting moves them to its own section.
    assert_includes m.dig("minutes", "html"), "Brouillon"

    Current.set(user: @organizer) { @entry.update_columns(meeting_mode: false, meeting_started_at: nil) }
    m = read
    assert_not m["meeting_mode"]
    assert_nil m["status"]
    assert_empty m["agenda"]
    # Un événement ordinaire garde son compte rendu en lecture (v1 `_details`),
    # avec le lien public offert à qui écrit au projet.
    assert_includes m.dig("minutes", "html"), "Brouillon"
    assert_equal({ "link" => nil }, m.dig("minutes", "public_link"))
    assert_nil m["previous"]
  end

  test "a todo born from an action says where it lives and links to its project" do
    Current.set(user: @organizer, hub: @hub) do
      desktop = Project.create!(hub: @hub, name: "Bureau", kind: "circle", creator: @organizer, access: "all_access")
      desktop.project_memberships.create!(user: @organizer)
      todoset = desktop.install_tool!(kind: "todoset", name: "To-dos", creator: @organizer).root_recording
      list = Recording.compose!(bucket: desktop, creator: @organizer, parent: todoset, recordable: Todolist.new, title: "Suivis")
      a = @entry.meeting_actions.create!(body: "Relancer la commune", created_by: @organizer)
      a.promote!(by: @organizer, todolist_recording_id: list.id)
      @desktop = desktop
    end
    action = read["actions"].sole
    assert_equal "todo_open", action["state"]
    todo = @entry.meeting_actions.sole.todo_recording
    assert_equal({ "location" => "Bureau · Suivis", "list_id" => todo.parent_id, "url" => "/app/projects/#{@desktop.id}/todos/#{todo.id}",
                  "in_meeting_list" => false }, action["todo"], "rangée hors de la liste de la réunion")
    assert_nil action["no_access"]
  end

  test "a writer gets their own note to rewrite, the people and where a task can go; a cancelled event offers none" do
    Current.set(user: @organizer, hub: @hub) do
      desktop = Project.create!(hub: @hub, name: "Bureau", kind: "circle", creator: @organizer, access: "invite_only")
      [ @organizer, @member ].each { |u| desktop.project_memberships.create!(user: u) }
      todoset = desktop.install_tool!(kind: "todoset", name: "To-dos", creator: @organizer).root_recording
      @selected_list = Recording.compose!(bucket: desktop, creator: @organizer, parent: todoset, recordable: Todolist.new, title: "Suivis")
      @desktop = desktop
      @entry.meeting_notes.create!(user: @organizer, body: "<div>Les notes de l'orga</div>")
    end

    m = read
    assert m["can_write"]
    assert_nil m["my_note"], "no note yet: it is born at the first write"
    assert_equal [ false ], m["meeting_notes"].map { |n| n["mine"] }
    assert_includes m["people"].map { |p| p["id"] }, @organizer.id
    assert_includes m.dig("task_targets", "projects").map { |p| p["id"] }, @desktop.id
    assert_includes m.dig("task_targets", "lists"), { "id" => @selected_list.id, "label" => "Bureau · Suivis" }
    assert_includes m.dig("task_targets", "list_projects").map { |p| p["id"] }, @desktop.id

    post "/api/v1/recordings/#{@rec.id}/meeting_notes", params: { body: "<p>Ma <strong>note</strong></p>" }, headers: { "Origin" => "http://www.example.com" }, as: :json
    assert_response :created
    m = read
    assert_includes m.dig("my_note", "html"), "<strong>note</strong>"
    assert_equal [ false, true ], m["meeting_notes"].sort_by { |n| n["mine"] ? 1 : 0 }.map { |n| n["mine"] }

    Current.set(user: @organizer) { @entry.update!(cancelled_at: Time.current) }
    m = read
    assert_not m["can_write"]
    assert_nil m["my_note"]
    assert_nil m["task_targets"]
    assert_empty m["people"]
  end

  test "an assignee who cannot open the project of the task is named" do
    Current.set(user: @organizer, hub: @hub) do
      desktop = Project.create!(hub: @hub, name: "Bureau", kind: "circle", creator: @organizer, access: "invite_only")
      desktop.project_memberships.create!(user: @organizer)
      todoset = desktop.install_tool!(kind: "todoset", name: "To-dos", creator: @organizer).root_recording
      list = Recording.compose!(bucket: desktop, creator: @organizer, parent: todoset, recordable: Todolist.new, title: "Suivis")
      a = @entry.meeting_actions.create!(body: "Relancer la commune", created_by: @organizer)
      a.promote!(by: @organizer, todolist_recording_id: list.id)
      a.assign!([ @member.id ])
    end
    sign_in_as @organizer
    post switch_hub_path(@hub)
    action = read["actions"].sole
    assert_equal [ @member.id ], action["assignee_ids"]
    assert_match(/n'a pas accès à Bureau/, action["no_access"])
  end

  test "the minutes gestures come once the meeting has ended: write for writers, ask Nova, share for organizers" do
    Current.set(user: @organizer) { @entry.update!(starts_at: 10.minutes.ago, ends_at: 1.hour.from_now, meeting_started_at: 5.minutes.ago) }
    assert_nil read["minutes_gestures"], "not while it runs"

    Current.set(user: @organizer) { @entry.update!(meeting_ended_at: 1.minute.ago) }
    g = read["minutes_gestures"]
    assert_equal({ "source" => "", "by_hand" => false, "can_request" => true, "can_share" => false, "public_link" => nil }, g)

    Current.set(user: @organizer) { @entry.write_minutes_by_hand!(@organizer, "<p>Ce qui a été <strong>décidé</strong></p>") }
    m = read
    assert m.dig("minutes_gestures", "by_hand")
    assert_includes m.dig("minutes_gestures", "source"), "<strong>décidé</strong>"
    assert_equal @organizer.display_name, m.dig("minutes", "edited_by")

    patch "/api/v1/recordings/#{@rec.id}/minutes", params: { minutes: "<p>Retouché</p>" }, headers: { "Origin" => "http://www.example.com" }, as: :json
    assert_response :success
    m = read
    assert_includes m.dig("minutes", "html"), "Retouché"
    assert_match(/\AÉcrit par #{Regexp.escape(@member.display_name)} le \d+(er)? \p{L}+ à \d\d h \d\d\z/, m.dig("minutes", "edit_stamp"))
    assert m.dig("minutes", "edited_at").present?
    assert_nil m.dig("minutes", "nova_stamp")

    Current.set(user: @organizer) { @entry.write_nova_minutes!("<p>Par Nova</p>", template_title: "Classique") }
    assert_not read.dig("minutes_gestures", "can_share"), "sharing is for organizers"
    assert_equal false, read["can_regenerate_summary"], "regenerating the summary is for organizers"
    sign_in_as @organizer
    post switch_hub_path(@hub)
    m = read
    assert m.dig("minutes_gestures", "can_share")
    assert_equal true, m["can_regenerate_summary"], "an organizer, minutes present"
    assert_equal [ true, false, "Classique" ], m["minutes"].values_at("by_nova", "retouched", "template")
    assert_match(/\Ale \d+(er)? \p{L}+ à \d\d h \d\d · gabarit « Classique »\z/, m.dig("minutes", "nova_stamp"))
    assert_nil m.dig("minutes", "edit_stamp"), "Nova's own text carries no human signature"
  end

  test "the working HTML of the minutes and of my note is sanitized before it reaches an editor" do
    trap = %(<div>Bon<script>alert(1)</script><img src="x" onerror="alert(2)"><a href="javascript:alert(3)">lien</a><strong>gras</strong></div>)
    Current.set(user: @organizer) do
      @entry.update!(minutes: trap, meeting_started_at: 2.days.ago.change(hour: 9), meeting_ended_at: 2.days.ago.change(hour: 11))
    end
    Current.set(user: @member) { @entry.meeting_notes.create!(user: @member, body: trap) }

    m = read
    [ m.dig("minutes_gestures", "source"), m.dig("my_note", "html") ].each do |html|
      assert_includes html, "<strong>gras</strong>"
      assert_no_match(/<script|onerror|javascript:/i, html)
    end
  end

  test "the creator line, the type links, the last time and the transcript, as on the v1 screen" do
    Current.set(user: @organizer) do
      @previous_value.recordable.meeting_actions.create!(body: "Relire le budget", created_by: @organizer, owner: @organizer).settle!
      @open = @previous_value.recordable.meeting_actions.create!(body: "Écrire le protocole d'accueil", created_by: @organizer, owner: @member)
      @previous_value.recordable.update!(minutes: "<div>Le cursus est lancé.</div>")
      @type.links.create!(label: "Le tableau de bord", url: "/app/projects")
      @type.links.create!(label: "Le dossier partagé", url: "https://drive.exemple.org/dossier")
      @entry.update!(meeting_started_at: 2.days.ago.change(hour: 9, min: 30), meeting_ended_at: 2.days.ago.change(hour: 11, min: 5))
      @entry.update_columns(recurrence: "weekly")
    end

    m = read
    assert_equal @organizer.display_name, m["creator"]
    assert_equal @rec.created_at.iso8601, m["created_at"]
    assert_equal "Toutes les semaines", m["recurrence_label"]
    assert_equal "Réunion terminée, de 09:30 à 11:05", m["ended_times"]
    assert_equal [ [ "Le tableau de bord", true ], [ "Le dossier partagé", false ] ], m["type_links"].map { |l| l.values_at("label", "internal") }

    last = m["last_time"]
    assert_equal "/app/meetings/#{@previous_value.id}", last.dig("previous", "url")
    assert_equal [ "Le cursus est lancé." ], last["summary_paragraphs"]
    assert last["minutes"]
    assert last["can_carry"], "whoever writes in the project carries an open task forward"
    assert_equal 2, last["total"]
    summaries = last["tallies"].index_by { |t| t["owner"] }
    assert_equal "1 faite sur 1", summaries[@organizer.display_name]["count_label"]
    assert_nil summaries[@organizer.display_name]["open_label"]
    assert_equal "aucune faite sur 1", summaries[@member.display_name]["count_label"]
    assert_equal "1 ouverte", summaries[@member.display_name]["open_label"]
    assert_equal [ [ "Écrire le protocole d'accueil", "Encore ouverte" ] ], summaries[@member.display_name]["actions"].map { |a| a.values_at("body", "state_label") }
    assert_equal [ [ @open.id, @member.display_name, false ] ], last["outstanding"].map { |a| a.values_at("id", "owner", "carried") }

    post "/api/v1/recordings/#{@rec.id}/last_time/carry/#{@open.id}", headers: { "Origin" => "http://www.example.com" }, as: :json
    assert_response :created
    m = read
    assert m.dig("last_time", "outstanding", 0, "carried")
    assert_includes m["actions"].map { |a| a["body"] }, "Écrire le protocole d'accueil"

    assert_equal({ "present" => false }, m["transcript"], "an ended meeting offers the transcript section, empty")
    Current.set(user: @organizer) { MeetingTranscript.create!(schedule_entry: @entry, created_by: @organizer, status: "processing") }
    t = read["transcript"]
    assert_equal [ true, "processing", false ], t.values_at("present", "status", "ready")
    assert_nil t["download_url"]
  end

  test "running, the creator line hides; without a previous edition or outside the meeting mode, nothing more" do
    Current.set(user: @organizer) { @entry.update!(meeting_started_at: 1.minute.ago) }
    m = read
    assert_nil m["creator"]
    assert_nil m["ended_times"]
    assert_nil m["recurrence_label"]

    m = read(@previous_value.id)
    assert_nil m["last_time"], "the first edition has no last time"
    assert_nil m["transcript"], "an upcoming meeting without a transcript has no transcript section"
    assert_equal @organizer.display_name, m["creator"]

    Current.set(user: @organizer) { @type.links.create!(label: "Lien", url: "/app/projects"); @previous_value.recordable.update!(meeting_type: nil) }
    assert_equal [], read(@previous_value.id)["type_links"]
  end

  test "the comment thread with its separators, and the boosts, through the doors every recording has" do
    origin = { "Origin" => "http://www.example.com" }
    Current.set(user: @organizer) do
      @entry.update!(meeting_started_at: 2.days.ago.change(hour: 9), meeting_ended_at: 2.days.ago.change(hour: 11))
    end
    post "/api/v1/recordings/#{@rec.id}/comments", params: { body: "<div>On reporte <strong>le budget</strong><script>alert(1)</script></div>" }, headers: origin, as: :json
    assert_response :created
    m = read
    c = m["comments"].sole
    assert_equal @member.display_name, c["author"]
    assert_includes c["body_html"], "<strong>le budget</strong>"
    assert_not_includes c["body_html"], "<script"
    assert_not c["voice_note"]
    assert_match(/\A\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d\.\d{3}/, c["created_at"], "les heures du fil portent les millisecondes")
    assert m["can_comment"]
    assert_equal [ "Pendant la réunion", "Après la réunion" ], m["thread_separators"].map { |sep| sep["label"] }
    assert_equal @entry.meeting_ended_at.iso8601(3), m["thread_separators"].last["at"]

    post "/api/v1/recordings/#{@rec.id}/boost", params: { content: "🎉" }, headers: origin, as: :json
    assert_response :created
    post "/api/v1/recordings/#{@rec.id}/boost", params: { content: "Bravo" }, headers: origin, as: :json
    Current.set(user: @organizer) { @rec.boost!(booster: @organizer, content: "👍") }
    m = read
    assert m["can_boost"]
    assert_equal [ [ "🎉", true ], [ "Bravo", true ], [ "👍", false ] ], m["boosts"].map { |b| b.values_at("content", "mine") }

    bravo = m["boosts"].find { |b| b["content"] == "Bravo" }
    delete "/api/v1/recordings/#{@rec.id}/boost", params: { boost_id: bravo["id"] }, headers: origin, as: :json
    assert_response :no_content
    assert_equal [ "🎉", "👍" ], read["boosts"].map { |b| b["content"] }, "boost_id removes that boost of mine"

    boost_organization = read["boosts"].find { |b| b["content"] == "👍" }
    delete "/api/v1/recordings/#{@rec.id}/boost", params: { boost_id: boost_organization["id"] }, headers: origin, as: :json
    assert_response :not_found, "someone else's boost is not mine to remove"
  end

  test "each comment carries what its ••• menu reads, and the subscribers block sits under the thread" do
    origin = { "Origin" => "http://www.example.com" }
    outside = User.create!(email_address: "dehors@exemple.org", password: "secret-123456", first_name: "Paul", last_name: "Dehors")
    @hub.memberships.create!(user: outside, role: "member")
    nova = User.create!(email_address: "nova-reunion@exemple.org", full_name: "Nova", kind: "ai", password: SecureRandom.hex(16))
    @hub.memberships.create!(user: nova, role: "member")
    @project.project_memberships.create!(user: nova)
    Current.set(user: @organizer) { @rec.comment!(creator: @organizer, body: "<div>Ordre du jour envoyé.</div>") }
    post "/api/v1/recordings/#{@rec.id}/comments", params: { body: "<div>Merci</div>" }, headers: origin, as: :json
    assert_response :created

    m = read
    organization, mine = m["comments"]
    assert_not organization["can_edit"], "on ne corrige que son commentaire"
    assert_not organization["can_trash"]
    assert mine["can_edit"]
    assert mine["can_trash"]
    assert mine["can_boost"]
    assert_not mine["bookmarked"]
    assert_includes mine["notified"], @organizer.display_name
    assert_not_includes mine["notified"], @member.display_name, "l'auteur n'est jamais compté parmi les prévenus"

    post "/api/v1/recordings/#{organization["id"]}/bookmark", headers: origin, as: :json
    post "/api/v1/recordings/#{organization["id"]}/boost", params: { content: "👏" }, headers: origin, as: :json
    patch "/api/v1/recordings/#{organization["id"]}", params: { body: "<div>Réécrit</div>" }, headers: origin, as: :json
    assert_response :forbidden
    organization = read["comments"].first
    assert organization["bookmarked"]
    assert_equal [ [ "👏", true ] ], organization["boosts"].map { |b| b.values_at("content", "mine") }

    patch "/api/v1/recordings/#{mine["id"]}", params: { body: "<div>Merci beaucoup</div>" }, headers: origin, as: :json
    assert_response :success
    assert_includes read["comments"].last["body_html"], "Merci beaucoup"

    sub = read["subscription"]
    assert sub["subscribed"]
    assert sub["can_subscribe"]
    assert_not sub["can_opt_out"], "a participant cannot opt out of meeting comment notifications"
    assert_not sub["can_manage_people"], "meeting notified people are the participants"
    assert_equal sub["subscribers"].size, sub["sentence"][/\d+/].to_i
    assert_includes sub["subscribers"].map { |s| s["id"] }, @organizer.id, "participants are always in the audience"
    assert_includes sub["subscribers"].map { |s| s["id"] }, @member.id
    ids = sub["candidates"].map { |c| c["id"] }
    assert_equal @project.mentionable_users.reject(&:ai?).map(&:id).sort, ids.sort, "la pièce fermée : qui peut voir la réunion"
    assert_not_includes ids, nova.id, "Nova ne lit aucune notification"
    assert_includes ids, @organizer.id
    assert_not_includes ids, outside.id, "invite_only : personne du dehors"
    assert sub["candidates"].find { |c| c["id"] == @organizer.id }["locked"]
    assert sub["candidates"].find { |c| c["id"] == @member.id }["locked"]

    post "/api/v1/recordings/#{@rec.id}/subscription", params: { user_id: outside.id }, headers: origin, as: :json
    assert_response :forbidden
    assert_equal "not_subscribable", JSON.parse(response.body).dig("error", "code")
    assert_not @rec.subscribed?(outside)

    delete "/api/v1/recordings/#{@rec.id}/subscription", params: { user_id: @organizer.id }, headers: origin, as: :json
    assert_response :forbidden
    assert_equal "always_notified", JSON.parse(response.body).dig("error", "code")
    assert read["subscription"]["candidates"].find { |c| c["id"] == @organizer.id }["subscribed"]

    delete "/api/v1/recordings/#{@rec.id}/subscription", headers: origin, as: :json
    assert_response :forbidden
    assert_equal "always_notified", JSON.parse(response.body).dig("error", "code")
    assert read["subscription"]["subscribed"], "a participant stays notified"
  end

  test "commenting on a meeting notifies every participant even without a subscription row" do
    @rec.subscriptions.destroy_all
    assert_empty @rec.subscriptions

    assert_difference -> { Notification.where(recipient: @organizer, recording: @rec, kind: "comment").count }, 1 do
      Current.set(user: @member) { @rec.comment!(creator: @member, body: "<div>Sans abonnement préalable.</div>") }
    end
    assert_equal [ @organizer.id, @member.id ].sort, @rec.reload.comment_audience.map(&:id).sort
  end

  test "the agenda proposals: who proposes, who decides, where a postponement lands" do
    origin = { "Origin" => "http://www.example.com" }
    following = reunion("Réunion d'équipe : décembre", 5.days.from_now)
    the_following = reunion("Réunion d'équipe : janvier", 30.days.from_now)
    [ following, the_following ].each do |r|
      r.recordable.designate_organizers!([ @organizer.id ])
      r.recordable.designate_participants!([ @organizer.id, @member.id ])
    end

    m = read(following.id)["proposals"]
    assert m["can_propose"], "a participant proposes"
    assert_not m["can_decide"]
    assert_nil m["closed_notice"]
    assert_equal [], m["items"]

    post "/api/v1/recordings/#{following.id}/agenda_proposals", params: { title: "Le local à vélos", description: "Deux lignes." }, headers: origin, as: :json
    assert_response :created
    item = read(following.id).dig("proposals", "items").sole
    assert_equal [ "Le local à vélos", "Deux lignes.", @member.display_name, true ], item.values_at("title", "description", "author", "mine")

    sign_in_as @organizer
    post switch_hub_path(@hub)
    m = read(following.id)["proposals"]
    assert m["can_decide"]
    assert m["can_accept"]
    assert_not m.dig("items", 0, "mine")
    assert_match(/« Réunion d'équipe : janvier »/, m["postpone_to"])
    assert_nil m["postpone_unavailable"]

    post "/api/v1/recordings/#{following.id}/agenda_proposals/#{item["id"]}/postpone", headers: origin, as: :json
    assert_response :success
    assert_equal [], read(following.id).dig("proposals", "items")
    postponed = read(the_following.id).dig("proposals", "items").sole
    assert_match(/\Areporté du /, postponed["postponed_from"])
    m = read(the_following.id)["proposals"]
    assert_nil m["postpone_to"]
    assert_equal "Aucune prochaine réunion « Réunion d'équipe » n'est planifiée : planifie-la d'abord pour y reporter ce point.", m["postpone_unavailable"]

    m = read["proposals"]
    assert_not m["can_propose"], "an ended meeting takes no new proposal"
    assert_match(/\ARéunion terminée/, m["closed_notice"])
  end

  test "outside the hub, a calendar off in the hub, or not an event: 404" do
    far = Current.set(user: users(:one), hub: hubs(:catalunya)) do
      p = Project.create!(hub: hubs(:catalunya), name: "Ailleurs", kind: "circle", creator: users(:one))
      cal = p.install_tool!(kind: "schedule", name: "Calendrier", creator: users(:one)).root_recording
      Recording.compose!(bucket: p, creator: users(:one), parent: cal, title: "Loin",
                         recordable: ScheduleEntry.new(starts_at: 1.day.from_now, ends_at: 1.day.from_now + 1.hour))
    end
    get "/api/v1/my/meetings/#{far.id}"
    assert_response :not_found
    get "/api/v1/my/meetings/#{@schedule.id}"
    assert_response :not_found

    @hub.update!(disabled_tools: [ "schedule" ])
    get "/api/v1/my/meetings/#{@rec.id}"
    assert_response :not_found
  end

  test "the Google Meet offer: to anyone who sees the event, only while it has no link and is neither cancelled nor ended" do
    upcoming = reunion("Réunion d'équipe : décembre", 3.days.from_now, location: "Salle du verger")
    assert_equal({ "available" => GoogleMeet::Config.available? }, read(upcoming.id)["meeting_link_offer"],
                 "a participant who is not an organizer is offered the button")

    upcoming.recordable.update!(location: "Salle du verger · https://meet.google.com/abc-defg-hij")
    assert_nil read(upcoming.id)["meeting_link_offer"], "never a second link from the page"

    upcoming.recordable.update!(location: "Salle du verger")
    Current.set(user: @organizer) { upcoming.recordable.cancel!(@organizer) }
    assert_nil read(upcoming.id)["meeting_link_offer"], "a cancelled event offers no room"

    @entry.update!(location: "Salle du verger", meeting_started_at: 2.days.ago.change(hour: 9), meeting_ended_at: 2.days.ago.change(hour: 11))
    assert_nil read["meeting_link_offer"], "nor does a meeting that has ended"
  end

  test "the compte rendu's public link: offered once there are minutes, to whoever writes in the project" do
    @entry.update!(location: "Salle du verger", meeting_started_at: 2.days.ago.change(hour: 9), meeting_ended_at: 2.days.ago.change(hour: 11))
    assert_nil read.dig("minutes_gestures", "public_link"), "nothing to share before the minutes"

    @entry.update!(minutes: "<div>Décisions : on garde l'enveloppe.</div>")
    assert_equal({ "link" => nil }, read.dig("minutes_gestures", "public_link"))

    origin = { "Origin" => "http://www.example.com" }
    post "/api/v1/recordings/#{@rec.id}/public_link", headers: origin, as: :json
    assert_response :created
    link = read.dig("minutes_gestures", "public_link", "link")
    assert_equal true, link["active"]
    assert_equal "/public/#{@rec.reload.public_link.token}", link["path"]

    patch "/api/v1/recordings/#{@rec.id}/public_link", params: { active: false }, headers: origin, as: :json
    assert_response :success
    assert_equal false, read.dig("minutes_gestures", "public_link", "link", "active")
  end

  test "the public link API refuses what the screen does not offer: a read-only reader, an event without minutes" do
    origin = { "Origin" => "http://www.example.com" }
    @entry.update!(meeting_started_at: 2.days.ago.change(hour: 9), meeting_ended_at: 2.days.ago.change(hour: 11))
    post "/api/v1/recordings/#{@rec.id}/public_link", headers: origin, as: :json
    assert_response :unprocessable_content
    assert_equal "not_shareable", JSON.parse(response.body).dig("error", "code")

    @entry.update!(minutes: "<div>Décisions.</div>")
    @project.project_memberships.find_by!(user: @member).destroy!
    post "/api/v1/recordings/#{@rec.id}/public_link", headers: origin, as: :json
    assert_response :not_found, "a reader who no longer writes in the project does not reach it"
    assert_nil @rec.reload.public_link
  end

  test "re-activating a public link checks again that there is something to show (422 not_shareable)" do
    origin = { "Origin" => "http://www.example.com" }
    @entry.update!(minutes: "<div>Décisions.</div>", meeting_started_at: 2.days.ago.change(hour: 9), meeting_ended_at: 2.days.ago.change(hour: 11))
    post "/api/v1/recordings/#{@rec.id}/public_link", headers: origin, as: :json
    assert_response :created
    patch "/api/v1/recordings/#{@rec.id}/public_link", params: { active: false }, headers: origin, as: :json
    assert_response :success

    @entry.reload.update!(minutes: "")
    patch "/api/v1/recordings/#{@rec.id}/public_link", params: { active: true }, headers: origin, as: :json
    assert_response :unprocessable_content
    assert_equal "not_shareable", JSON.parse(response.body).dig("error", "code")
    assert_not @rec.reload.public_link.active
  end

  test "during an impersonation, a public link is neither created nor re-activated (403 impersonation_refused)" do
    origin = { "Origin" => "http://www.example.com" }
    @entry.update!(minutes: "<div>Décisions.</div>", meeting_started_at: 2.days.ago.change(hour: 9), meeting_ended_at: 2.days.ago.change(hour: 11))
    link = PublicLink.publish!(@rec, creator: @member, include_comments: false)
    link.deactivate!

    @organizer.update!(superadmin: true)
    sign_in_as @organizer
    post switch_hub_path(@hub)
    post network_impersonations_path, params: { user_id: @member.id, hub_id: @hub.id }
    assert_equal @member, ImpersonationSession.order(:id).last.target_user

    link.destroy!
    post "/api/v1/recordings/#{@rec.id}/public_link", headers: origin, as: :json
    assert_response :forbidden
    assert_equal "impersonation_refused", JSON.parse(response.body).dig("error", "code")
    assert_equal I18n.t("public_links.impersonation_refused"), JSON.parse(response.body).dig("error", "message")
    assert_nil @rec.reload.public_link

    PublicLink.publish!(@rec, creator: @member, include_comments: false).deactivate!
    patch "/api/v1/recordings/#{@rec.id}/public_link", params: { active: true }, headers: origin, as: :json
    assert_response :forbidden
    assert_equal "impersonation_refused", JSON.parse(response.body).dig("error", "code")
    assert_not @rec.reload.public_link.active
  end

  test "« N en ligne »: read from Google only inside the window of a meeting with a Google Meet link" do
    meet = "https://meet.google.com/abc-defg-hij"
    in_progress = reunion("Réunion d'équipe : décembre", Time.current, location: "Salle · #{meet}")
    in_progress.recordable.update!(starts_at: 10.minutes.ago, ends_at: 50.minutes.from_now)
    stub_singleton(GoogleMeet::Config, :available?, -> { true }) do
      stub_singleton(GoogleMeet, :presents, ->(url) { url == meet ? 3 : nil }) do
        assert_equal true, read(in_progress.id)["meet_presence"]
        get "/api/v1/my/meetings/#{in_progress.id}/meet_presence"
        assert_response :success
        assert_equal({ "count" => 3 }, JSON.parse(response.body)["meet_presence"])

        later = reunion("Réunion d'équipe : janvier", 20.days.from_now, location: "Salle · #{meet}")
        assert_equal false, read(later.id)["meet_presence"]
        get "/api/v1/my/meetings/#{later.id}/meet_presence"
        assert_equal({ "count" => nil }, JSON.parse(response.body)["meet_presence"], "no reading at Google outside the window")
      end
    end
  end

  test "the event block: .ics, the page, and the registrations only to who writes in the project" do
    m = read
    assert_equal "/schedule_entries/#{@rec.id}/ical", m.dig("event", "ics_url")
    assert_nil m.dig("event", "google_sync"), "the hub does not sync with Google"
    assert_nil m.dig("event", "page")
    assert m.dig("event", "can_create_page")
    assert_equal({ "form" => false, "can_open" => true }, m.dig("event", "registrations"))
    assert m.dig("event", "can_cancel"), "who writes in the project cancels (the rights of Modifier)"
    refute m.dig("event", "can_reinstate")
    refute m.dig("event", "can_resync_google"), "the hub does not sync with Google"
    assert_nil m.dig("event", "logistics"), "logistics belong to Academy activities"

    form = @entry.create_registration_form!(enabled: true)
    form.registrations.create!(first_name: "Alex", last_name: "Exemple", email: "alex@exemple.org")
    page = Current.set(user: @organizer) { @entry.create_page!(by: @organizer) }
    m = read
    assert_equal({ "id" => page.id, "title" => page.title, "url" => "/app/projects/#{@project.id}/documents/document/#{page.id}", "excerpt" => nil }, m.dig("event", "page"))
    Current.set(user: @organizer) { page.recordable.update!(body: "<div>#{"Programme du chantier participatif. " * 8}</div>") }
    excerpt = read.dig("event", "page", "excerpt")
    assert_equal 140, excerpt.length
    assert excerpt.start_with?("Programme du chantier participatif.")
    refute m.dig("event", "can_create_page")
    # Fixture event is 2 days ago → enabled but closed: strip still present.
    r = m.dig("event", "registrations")
    assert r["form"], "enabled + closed still exposes the strip"
    refute r["open"]
    assert_match(/ferm/i, r["status_label"])
    assert_equal 1, r["count"]
    assert_equal "/app/events/#{@rec.id}/registrations?hub=#{@hub.id}", r["url"]

    # Enabled and currently open (event in the future).
    @entry.update_columns(starts_at: 3.days.from_now.change(hour: 9), ends_at: 3.days.from_now.change(hour: 11))
    r = read.dig("event", "registrations")
    assert r["form"]
    assert r["open"]

    # Disabled (public_registrations off): hide the strip; composer re-enables.
    form.update!(enabled: false)
    assert_equal({ "form" => false, "can_open" => false }, read.dig("event", "registrations"))
    form.update!(enabled: true)

    # Un projet sur invitation où @membre n'est pas : il le LIT (ISC-1071), sans y écrire.
    closed, event = Current.set(user: @organizer, hub: @hub) do
      project = Project.create!(hub: @hub, name: "Bureau", kind: "circle", creator: @organizer, access: "invite_only")
      project.project_memberships.create!(user: @organizer)
      agenda = project.install_tool!(kind: "schedule", name: "Agenda", creator: @organizer).root_recording
      ev = Recording.compose!(bucket: project, creator: @organizer, parent: agenda, title: "Portes ouvertes",
                              recordable: ScheduleEntry.new(starts_at: 3.days.from_now.change(hour: 9)))
      ev.recordable.create_registration_form!(enabled: true)
      [ project, ev ]
    end
    refute closed.writable_by?(@member)
    assert Recording.openable_by(@member, @hub).exists?(event.id)
    e = read(event.id)["event"]
    assert_nil e["registrations"], "a reader sees no registrations"
    refute e["can_create_page"]
    refute e["can_cancel"], "a reader does not cancel"
    refute e["can_resync_google"]
  end

  test "the event block: Academy logistics, reinstate once cancelled, Google resend to organisers only" do
    @project.update_columns(kind: "academy")
    Current.set(user: @organizer) do
      @entry.update!(meeting_point: "Parking du verger", accommodation_info: "<div>Gîte sur place</div>", packing_list: "Bottes\nGants")
    end
    l = read.dig("event", "logistics")
    assert_equal "Parking du verger", l["meeting_point"]
    assert_includes l["accommodation_html"], "Gîte sur place"
    assert_nil l["meals_html"]
    assert_equal %w[Bottes Gants], l["packing_list"]
    assert_equal [], l["facilitators"]

    Current.set(user: @organizer) { @entry.cancel!(@organizer, reason: "Météo") }
    e = read["event"]
    refute e["can_cancel"]
    assert e["can_reinstate"]

    Current.set(user: @organizer) { @entry.reinstate!(@organizer) }
    GoogleCalendarSync.store!(@hub, true)
    refute read.dig("event", "can_resync_google"), "a participant who is not an organiser does not resend"
    sign_in_as @organizer
    post switch_hub_path(@hub)
    assert read.dig("event", "can_resync_google")
  end

  test "the page carries a task's detail, a point's note source and the next edition offer" do
    Current.set(user: @organizer) do
      point = @entry.agenda_items.create!(title: "Budget", position: 0)
      pause = @entry.agenda_items.create!(kind: "pause", duration_minutes: 10, position: 1)
      AgendaNote.write!(agenda_item: point, user: @organizer, html: "<div>À garder</div>")
      desktop = Project.create!(hub: @hub, name: "Bureau", kind: "circle", creator: @organizer, access: "all_access")
      desktop.project_memberships.create!(user: @organizer)
      todoset = desktop.install_tool!(kind: "todoset", name: "To-dos", creator: @organizer).root_recording
      list = Recording.compose!(bucket: desktop, creator: @organizer, parent: todoset, recordable: Todolist.new, title: "Suivis")
      a = @entry.meeting_actions.create!(body: "Relancer la commune", created_by: @organizer)
      a.promote!(by: @organizer, todolist_recording_id: list.id)
      a.write_todo_description!("<div>Appeler <strong>lundi</strong></div>")
      a.add_todo_subtask!("Trouver le numéro", by: @organizer)
    end
    m = read
    point, pause = m["agenda"]
    assert point["can_note"]
    assert_includes point["note_source"], "À garder"
    refute pause["can_note"], "a pause has no note"
    assert_nil pause["note_source"]
    assert_nil m["next_edition"], "the meeting has not ended"
    a = m["actions"].sole
    assert_includes a.dig("detail", "description_html"), "<strong>lundi</strong>"
    assert_equal [ "Trouver le numéro" ], a.dig("detail", "subtasks").map { |s| s["title"] }
    assert_equal false, a.dig("detail", "subtasks").first["completed"]

    @entry.update_columns(meeting_started_at: 2.days.ago, meeting_ended_at: 2.days.ago + 1.hour)
    no = read["next_edition"]
    assert_equal [ @hub.id, @project.id ], [ no["hub_id"], no["project_id"] ]
    assert_nil no["known"], "no later edition: the button is offered"
    assert_includes no["hint"], "Réunion d'équipe"
  end

  test "next edition: an existing later edition is named instead of offering a duplicate, and nothing outside meeting mode" do
    @entry.update_columns(meeting_started_at: 2.days.ago, meeting_ended_at: 2.days.ago + 1.hour)
    following = reunion("Réunion d'équipe : décembre", 9.days.from_now)
    no = read["next_edition"]
    assert_equal "/app/meetings/#{following.id}", no.dig("known", "url")
    assert_equal I18n.l(following.recordable.starts_at.to_date, format: :long_with_weekday), no.dig("known", "date_label")

    @entry.update_columns(meeting_mode: false)
    assert_nil read["next_edition"], "the v1 block is for meeting mode only"
  end

  # ── Les restes de la réunion v1 : horloge, mode, suppression, heures du groupe ──

  test "clock: a running meeting gives its start and planned duration, its current point gives since when" do
    Current.set(user: @organizer) do
      first = @entry.agenda_items.create!(title: "Budget", duration_minutes: 25, position: 0)
      @entry.agenda_items.create!(title: "Verger", duration_minutes: 30, position: 1)
      @entry.update_columns(meeting_started_at: 42.minutes.ago, meeting_ended_at: nil)
      @entry.move_to_agenda_item!(first, @organizer)
    end
    m = read
    assert_equal "running", m["status"]
    assert_equal 120, m["planned_minutes"]
    assert_in_delta 42.minutes.ago.to_f, Time.zone.parse(m["started_at"]).to_f, 5
    current, other = m["agenda"]
    assert_equal "current", current["state"]
    assert current["current_since"].present?
    assert_nil other["current_since"]
  end

  test "clock: nothing outside a running meeting" do
    m = read
    assert_nil m["started_at"]
    assert_nil m["planned_minutes"]
  end

  test "event gestures: organizers may toggle the meeting mode, never while it runs; delete is organizers and creator only" do
    # @membre writes in the project but neither organizes nor created the event.
    e = read["event"]
    assert_equal false, e["can_toggle_meeting_mode"]
    assert_equal false, e["can_delete"]
    assert_equal false, e["in_series"]
    assert_equal false, e["meeting_data"]

    sign_in_as @organizer
    post switch_hub_path(@hub)
    assert_equal true, read["event"]["can_toggle_meeting_mode"]
    assert_equal true, read["event"]["can_delete"], "organizer (also creator) may delete"
    @entry.agenda_items.create!(title: "Budget", position: 0)
    assert_equal true, read["event"]["meeting_data"]

    @entry.update_columns(meeting_started_at: 5.minutes.ago, meeting_ended_at: nil)
    assert_equal false, read["event"]["can_toggle_meeting_mode"], "not while the meeting runs"
  end

  test "group timesheet: the organizers of an ended meeting, prefilled like the v1 modal" do
    @project.update!(time_tracking_enabled: true)
    own = read["group_timesheet"]
    assert_equal "self", own["scope"], "a participant who does not organize logs their own line only"
    assert_equal [ @member.id ], own["people"].map { |p| p["id"] }
    assert_equal true, own["people"].first["checked"]

    sign_in_as @organizer
    post switch_hub_path(@hub)
    @entry.update_columns(starts_at: 1.hour.from_now, ends_at: 2.hours.from_now)
    assert_nil read["group_timesheet"], "the meeting is not over yet"

    @entry.update_columns(starts_at: 2.days.ago.change(hour: 9), ends_at: 2.days.ago.change(hour: 11), meeting_started_at: 2.days.ago, meeting_ended_at: 2.days.ago + 2.hours)
    g = read["group_timesheet"]
    assert_equal 2.0, g["hours"]
    assert_equal "Réunion d'équipe : novembre", g["note"]
    assert_equal false, g["correction"]
    assert_equal true, g["tracking_enabled"]
    assert_equal Timesheet::NOTE_MAX, g["note_max"]
    assert_equal [ @organizer.id, @member.id ].sort, g["people"].map { |p| p["id"] }.sort
    assert g["people"].all? { |p| p["checked"] && !p["logged"] && p["billable"] && !p["beyond_package"] && p["kilometers"] == 0 }

    Timesheet.compose_for!(project: @project, creator: @organizer,
                           sheet: Timesheet.new(user: @member, worked_on: @entry.group_timesheet_day, hours: 1.5, billable: false,
                                                kilometers: 12, description: "Réunion d'équipe : novembre", schedule_entry: @entry))
    g = read["group_timesheet"]
    assert_equal true, g["correction"]
    assert_equal 1.5, g["hours"]
    row = g["people"].find { |p| p["id"] == @member.id }
    assert_equal [ true, true, 12, false ], [ row["logged"], row["checked"], row["kilometers"], row["billable"] ]
    assert_equal false, g["people"].find { |p| p["id"] == @organizer.id }["checked"], "in correction, only the logged are ticked"
  end

  test "group timesheet: nothing when the meeting is not over for an event outside meeting mode that is still to come" do
    sign_in_as @organizer
    post switch_hub_path(@hub)
    @entry.update_columns(starts_at: 3.days.from_now, ends_at: 3.days.from_now + 1.hour, meeting_mode: false)
    assert_nil read["group_timesheet"]
  end

  # ── Le menu de la fiche (v1 `shared/_recording_management`) ────────────────

  def project_with_calendar(name, hub: @hub, **attrs)
    project = Project.create!(hub: hub, name: name, kind: "circle", creator: @organizer, access: "all_access", **attrs)
    project.install_tool!(kind: "schedule", name: "Calendrier", creator: @organizer)
    project
  end

  test "menu: the page says which gestures are offered, and who was notified" do
    project_with_calendar("Verger commun")
    e = read["event"]
    assert_equal false, e["can_move"], "calendrier unique : un événement ne change plus de projet"
    assert_equal false, e["archived"]
    assert_equal true, e["can_archive"]
    assert_equal [ false, false ], [ e["spotlighted"], e["can_unspotlight"] ]
    assert_kind_of Array, e["notified"]
  end

  test "calendrier unique : move_targets ne propose plus rien, et move est refusé en le nommant" do
    orchard = project_with_calendar("Verger commun")
    qg = @hub.ensure_hq!(@organizer)

    get "/api/v1/my/meetings/#{@rec.id}/move_targets"
    assert_response :success
    assert_equal [], JSON.parse(response.body)["projects"]

    [ orchard.id, qg.id ].each do |target|
      patch "/api/v1/my/meetings/#{@rec.id}/move", params: { target_project_id: target }, as: :json, headers: ORIGIN
      assert_response :unprocessable_content
      assert_equal "not_movable", JSON.parse(response.body).dig("error", "code")
    end
    assert_equal @project.id, @rec.reload.bucket_id
  end

  test "move: an event of another hub or outside the reader's reach is a 404" do
    other = hubs(:catalunya)
    project = Project.create!(hub: other, name: "Autre hub", kind: "circle", creator: @organizer, access: "all_access")
    schedule = project.install_tool!(kind: "schedule", name: "Calendrier", creator: @organizer).root_recording
    rec = Recording.compose!(bucket: project, creator: @organizer, parent: schedule, title: "Ailleurs",
                             recordable: ScheduleEntry.new(starts_at: 1.day.from_now, ends_at: 1.day.from_now + 1.hour))
    get "/api/v1/my/meetings/#{rec.id}/move_targets"
    assert_response :not_found
    patch "/api/v1/my/meetings/#{rec.id}/move", params: { target_project_id: @project.id }, as: :json, headers: ORIGIN
    assert_response :not_found
    assert_equal project.id, rec.reload.bucket_id
  end

  test "archive and restore through the spine are read back by the page, and the spotlight toggles" do
    post "/api/v1/recordings/#{@rec.id}/archive", headers: ORIGIN
    assert_response :success
    assert_equal true, read["event"]["archived"]
    post "/api/v1/recordings/#{@rec.id}/restore", headers: ORIGIN
    assert_response :success
    assert_equal false, read["event"]["archived"]

    assert_equal true, read["event"]["can_spotlight"]
    post "/api/v1/recordings/#{@rec.id}/spotlight", headers: ORIGIN
    assert_response :created
    e = read["event"]
    assert_equal [ true, false, true ], [ e["spotlighted"], e["can_spotlight"], e["can_unspotlight"] ]
  end

  # ISC-1457→1459 : « Heures pointées », en lecture, pour tout lecteur de la fiche.
  def pointer!(person, entry: nil, jour: @entry.group_timesheet_day, hours: 2.5, **fields)
    Timesheet.compose_for!(project: @project, creator: person,
                           sheet: Timesheet.new(user: person, worked_on: jour, hours: hours, schedule_entry: entry, **fields))
  end

  test "heures pointees: a past event shows its attached lines apart from the presumed ones, to any reader who is not an organizer" do
    @entry.update_columns(meeting_mode: false, starts_at: 2.days.ago.change(hour: 9), ends_at: 2.days.ago.change(hour: 11))
    pointer!(@organizer, entry: @entry, hours: 2, description: "Chantier")
    pointer!(@member, entry: @entry, hours: 1.5, billable: false, kilometers: 12)
    pointer!(@member, hours: 8, description: "Ailleurs")

    h = read["timesheets"]
    assert_equal true, h["section"]
    assert_equal false, h["linked_in_participants"]
    assert_equal 2, h["count"]
    assert_equal "3,5 h", h["hours_label"], "only the attached lines are added"
    assert_equal [ "2 h", "1,5 h" ], h["linked"].map { |t| t["hours_label"] }
    assert_equal [ "billable", "volunteer" ], h["linked"].map { |t| t["nature"] }
    assert_equal [ false, true ], h["linked"].map { |t| t["mine"] }, "the edit link is for one's own lines"
    assert_equal "12 km", h["linked"].last["kilometers_label"]
    assert_equal [ "Ailleurs" ], h["presumed"].map { |t| t["note"] }
    assert_includes h["presumed_hint"], "présumée"
    assert_includes h["delete_hint"], "ne supprime aucune heure"
  end

  test "heures pointees: an upcoming event carrying nothing has no section, a past one says it is empty" do
    @entry.update_columns(meeting_mode: false, starts_at: 3.days.from_now, ends_at: 3.days.from_now + 1.hour)
    assert_nil read["timesheets"]

    @entry.update_columns(starts_at: 2.days.ago.change(hour: 9), ends_at: 2.days.ago.change(hour: 11))
    h = read["timesheets"]
    assert_equal true, h["section"]
    assert_equal [ [], [] ], [ h["linked"], h["presumed"] ]
  end

  test "heures pointees: after the meeting, the attached lines move onto each person and the section keeps the presumed" do
    @entry.update_columns(starts_at: 2.days.ago.change(hour: 9), ends_at: 2.days.ago.change(hour: 11), meeting_started_at: 2.days.ago, meeting_ended_at: 2.days.ago + 2.hours)
    passant = User.create!(email_address: "passant@exemple.org", password: "secret-secret-1", first_name: "Passant", last_name: "Exemple")
    @hub.memberships.create!(user: passant, role: "member")
    @project.project_memberships.create!(user: passant)
    pointer!(@member, entry: @entry, hours: 2)
    pointer!(passant, entry: @entry, hours: 1)

    h = read["timesheets"]
    assert_equal false, h["section"], "nothing presumed: the section is silent"
    assert_equal true, h["linked_in_participants"]
    assert_equal [], h["linked"]
    assert_equal 2, h["count"]
    by_name = h["people"].index_by { |p| p["user_id"] }
    assert_equal [ 1, 0 ], [ by_name[@member.id]["timesheets"].size, by_name[@organizer.id]["timesheets"].size ]
    assert_equal false, by_name[passant.id]["invited"], "who logged hours without being on the list is « aussi là »"

    pointer!(@organizer, hours: 4, description: "Ailleurs")
    h = read["timesheets"]
    assert_equal true, h["section"]
    assert_equal [ "Ailleurs" ], h["presumed"].map { |t| t["note"] }
  end

  test "heures pointees: an ended meeting with no timesheet at all still lists every invitee, with nothing logged" do
    @entry.update_columns(starts_at: 2.days.ago.change(hour: 9), ends_at: 2.days.ago.change(hour: 11), meeting_started_at: 2.days.ago, meeting_ended_at: 2.days.ago + 2.hours)

    h = read["timesheets"]
    assert_not_nil h, "the v1 lists each invitee under « Pas d'heures pointées »"
    assert_equal false, h["section"]
    assert_equal true, h["linked_in_participants"]
    assert_predicate h["people"], :present?
    assert h["people"].all? { |p| p["timesheets"] == [] }
    assert_includes h["people"].map { |p| p["user_id"] }, @organizer.id
    assert_equal true, h["people"].find { |p| p["user_id"] == @organizer.id }["organizer"]
  end

  test "heures pointees: never a line from another project" do
    other = Project.create!(hub: @hub, name: "Autre", kind: "circle", creator: @organizer, access: "invite_only")
    [ @organizer, @member ].each { |u| other.project_memberships.create!(user: u) }
    @entry.update_columns(meeting_mode: false, starts_at: 2.days.ago.change(hour: 9), ends_at: 2.days.ago.change(hour: 11))
    Timesheet.compose_for!(project: other, creator: @member,
                           sheet: Timesheet.new(user: @member, worked_on: @entry.group_timesheet_day, hours: 9, description: "Chez les autres"))

    h = read["timesheets"]
    assert_equal [], h["presumed"]
    assert_equal 0, h["count"]
  end

  # ── « Cette réunion a eu lieu » (v1 `meeting_held`) ──────────────────────────

  test "the held gesture is offered to organizers on a past meeting nobody started, with the planned hours" do
    past = reunion("Réunion d'équipe : septembre", 5.days.ago)
    assert_nil read(past.id)["held_defaults"], "a plain member is not offered it"
    assert_equal false, read(past.id)["can_record_past_meeting"]

    past.recordable.designate_organizers!([ @member.id ])
    m = read(past.id)
    assert_equal true, m["can_record_past_meeting"]
    assert_equal [ past.recordable.starts_at.strftime("%Y-%m-%dT%H:%M"), past.recordable.ends_at.strftime("%Y-%m-%dT%H:%M") ],
                 m["held_defaults"].values_at("started_at", "ended_at")

    # Ni démarrée, ni annulée, ni à venir : le geste se tait.
    past.recordable.update_columns(meeting_started_at: 5.days.ago)
    assert_equal false, read(past.id)["can_record_past_meeting"]
    past.recordable.update_columns(meeting_started_at: nil)
    past.recordable.update_columns(cancelled_at: Time.current)
    assert_equal false, read(past.id)["can_record_past_meeting"], "an event cancelled is not recorded as held"
    future = reunion("Réunion d'équipe : demain", 2.days.from_now)
    future.recordable.designate_organizers!([ @member.id ])
    assert_equal false, read(future.id)["can_record_past_meeting"]
  end

  # ── Le compte rendu d'un événement ordinaire reste lisible ───────────────────

  test "the minutes are read on an ordinary event, an upcoming meeting and a running meeting, with the public link for writers; the ended meeting carries the link in its gestures" do
    Current.set(user: @organizer) { @entry.update!(minutes: "<div>Ce qu'on a décidé</div>", meeting_mode: false) }
    m = read
    assert_includes m.dig("minutes", "html"), "décidé"
    assert_equal({ "link" => nil }, m.dig("minutes", "public_link"))

    post "/api/v1/recordings/#{@rec.id}/public_link", headers: ORIGIN, as: :json
    assert_response :success
    path = read.dig("minutes", "public_link", "link", "path")
    assert_match(%r{\A/}, path)

    # À venir, en mode réunion (le défaut) : le compte rendu écrit d'avance se lit.
    Current.set(user: @organizer) { @entry.update_columns(meeting_mode: true, starts_at: 2.days.from_now, ends_at: 2.days.from_now + 1.hour, meeting_started_at: nil, meeting_ended_at: nil) }
    m = read
    assert_equal "upcoming", m["status"]
    assert_includes m.dig("minutes", "html"), "décidé"
    assert_equal path, m.dig("minutes", "public_link", "link", "path")

    # En cours : idem.
    Current.set(user: @organizer) { @entry.update_columns(starts_at: 1.hour.ago, ends_at: 1.hour.from_now, meeting_started_at: 30.minutes.ago) }
    m = read
    assert_equal "running", m["status"]
    assert_includes m.dig("minutes", "html"), "décidé"
    assert_equal path, m.dig("minutes", "public_link", "link", "path")

    # Terminée : la section du compte rendu porte le lien, pas `minutes`.
    Current.set(user: @organizer) { @entry.update_columns(meeting_ended_at: 1.minute.ago) }
    m = read
    assert_includes m.dig("minutes", "html"), "décidé"
    assert_nil m.dig("minutes", "public_link")
    assert_equal path, m.dig("minutes_gestures", "public_link", "link", "path")
  end
end
