require "test_helper"

# v2 : la page d'une réunion en lecture (`GET /api/v1/my/meetings/:id`), jumelle
# de l'écran v1 `schedule_entries#show`. Garde : l'événement ouvrable, outil
# éteint = 404 ; aucun effet de bord.
class ApiMyMeetingsTest < ActionDispatch::IntegrationTest
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @orga = users(:one)
    @membre = users(:two)
    @hub = hubs(:wallonie)
    sign_in_as @membre
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @orga, access: "invite_only")
    [ @orga, @membre ].each { |u| @project.project_memberships.create!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @orga).root_recording
    @type = @hub.meeting_types.create!(name: "Réunion d'équipe")
    @avant = reunion("Réunion d'équipe : octobre", 30.days.ago)
    @rec = reunion("Réunion d'équipe : novembre", 2.days.ago, location: "Salle du verger · https://meet.exemple.org/abc")
    @entry = @rec.recordable
    @entry.designate_organizers!([ @orga.id ])
    @entry.designate_participants!([ @orga.id, @membre.id ])
  end

  def reunion(titre, quand, **attrs)
    Recording.compose!(bucket: @project, creator: @orga, parent: @schedule, title: titre,
                       recordable: ScheduleEntry.new(starts_at: quand.change(hour: 9), ends_at: quand.change(hour: 11), meeting_type: @type, **attrs))
  end

  def lire(id = @rec.id)
    get "/api/v1/my/meetings/#{id}"
    assert_response :success
    JSON.parse(response.body)["meeting"]
  end

  test "reads the header, the neighbours, the agenda with its notes, the notes, the actions and the minutes" do
    Current.set(user: @orga) do
      point = @entry.agenda_items.create!(title: "Budget 2027", duration_minutes: 20, owner: @orga, position: 0)
      point.update!(description: "<div>Les <strong>chiffres</strong><script>alert(1)</script><img src=x onerror=alert(2)></div>")
      @entry.agenda_items.create!(kind: "pause", duration_minutes: 10, position: 1)
      AgendaNote.write!(agenda_item: point, user: @orga, html: "<div>On garde l'enveloppe.</div>")
      point.cover!(@orga)
      @entry.meeting_notes.create!(user: @orga, body: "<div>Mes notes</div>")
      @entry.meeting_actions.create!(body: "Demander un second devis", created_by: @orga, owner: @orga)
      @entry.update!(minutes: "<div>Décisions : on garde l'enveloppe.</div>", meeting_started_at: 2.days.ago.change(hour: 9), meeting_ended_at: 2.days.ago.change(hour: 11))
    end

    Current.set(user: @membre) { @entry.meeting_notes.create!(user: @membre, body: "") }

    m = lire
    assert_equal "Réunion d'équipe : novembre", m["title"]
    assert_equal "/schedule_entries/#{@rec.id}", m["url_v1"]
    assert_equal({ "id" => @project.id, "name" => "Coordination", "url" => "/app/projets/#{@project.id}" }, m["project"])
    assert_equal "Salle du verger", m["location"]
    assert_nil m["video_url"], "an ended meeting is no longer joinable"
    assert_equal "ended", m["status"]
    assert_equal "/app/meetings/types/#{@type.id}", m.dig("type", "url")
    assert_equal "/app/meetings/#{@avant.id}", m.dig("previous", "url")
    assert_nil m["next"]
    assert_equal [ @orga.display_name ], m["organizers"]
    assert_equal 2, m["participants"].size

    budget, pause = m["agenda"]
    assert_equal [ "Budget 2027", "point", 20, "covered", @orga.display_name ], budget.values_at("title", "kind", "duration_minutes", "state", "owner")
    assert_includes budget["description_html"], "<strong>chiffres</strong>"
    assert_no_match(/<script|onerror/, budget["description_html"], "rich text is served sanitized")
    assert_includes budget["note_html"], "On garde l'enveloppe."
    assert_equal [ "pause", "pause", nil ], pause.values_at("kind", "state", "note_html")

    assert_equal [ @orga.display_name ], m["meeting_notes"].map { |n| n["author"] }, "an empty note is not shown"
    action = m["actions"].sole
    assert_equal [ "Demander un second devis", "outstanding", [ @orga.display_name ] ], action.values_at("body", "state", "assignees")
    assert_includes m.dig("minutes", "html"), "Décisions"
  end

  # #381 : la carte du panneau Agenda ne lit que le lieu de formation du projet, jamais un géocodage.
  test "training_location: the project's training location with coordinates, else null; never one of another hub" do
    assert_nil lire["training_location"], "no training location on the project"

    lieu = @hub.training_locations.create!(name: "Verger des Tilleuls", address: "Rue du Verger 12, 5000 Namur")
    @project.update!(training_location: lieu)
    assert_nil lire["training_location"], "a training location without coordinates draws no map"

    lieu.update!(latitude: "50.466900", longitude: "4.867500")
    assert_equal({ "name" => "Verger des Tilleuls", "address" => "Rue du Verger 12, 5000 Namur", "latitude" => 50.4669, "longitude" => 4.8675 }, lire["training_location"])

    lieu.update!(address: "")
    assert_nil lire.dig("training_location", "address"), "a blank address is null, not an empty line"

    # A row from another hub (the model refuses it, an old row could still carry it): it never leaks.
    ailleurs = hubs(:catalunya).training_locations.create!(name: "Mas des Oliviers", address: "Carrer Major 3", latitude: 41.4, longitude: 2.17)
    @project.update_column(:training_location_id, ailleurs.id)
    assert_nil lire["training_location"]
    refute_includes response.body, "Mas des Oliviers"
    refute_includes response.body, "Carrer Major"
  end

  test "the organizer gestures are offered to an organizer who writes in the project, never to a participant" do
    m = lire
    assert_not m["can_organize"], "a participant does not hold the agenda"
    assert_empty m["owner_options"]

    sign_in_as @orga
    post switch_hub_path(@hub)
    # A project member who is not invited stays out of the point-owner picker.
    collegue = User.create!(email_address: "collegue-odj@exemple.org", password: "secret-123456", first_name: "Cole", last_name: "Gue")
    @project.project_memberships.create!(user: collegue)
    m = lire
    assert m["can_organize"]
    assert_equal [ @orga.id, @membre.id ].sort, m["owner_options"].map { |o| o["id"] }.sort
    refute_includes m["owner_options"].map { |o| o["id"] }, collegue.id

    Current.set(user: @orga) { @entry.update!(cancelled_at: Time.current) }
    m = lire
    assert_not m["can_organize"], "a cancelled meeting offers no organizer gesture"
    assert_empty m["owner_options"]
  end

  test "a running meeting with a video link; outside meeting mode, no agenda, status nor minutes" do
    Current.set(user: @orga) { @entry.update!(starts_at: 10.minutes.ago, ends_at: 1.hour.from_now, meeting_started_at: 5.minutes.ago, minutes: "<div>Brouillon</div>") }
    m = lire
    assert_equal "running", m["status"]
    assert_equal "https://meet.exemple.org/abc", m["video_url"]
    # v1 shows the minutes of a running meeting too (`_details`, `skip_minutes:
    # meeting_ended?`); only the ended meeting moves them to its own section.
    assert_includes m.dig("minutes", "html"), "Brouillon"

    Current.set(user: @orga) { @entry.update_columns(meeting_mode: false, meeting_started_at: nil) }
    m = lire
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
    Current.set(user: @orga, hub: @hub) do
      bureau = Project.create!(hub: @hub, name: "Bureau", kind: "circle", creator: @orga, access: "all_access")
      bureau.project_memberships.create!(user: @orga)
      todoset = bureau.install_tool!(kind: "todoset", name: "To-dos", creator: @orga).root_recording
      liste = Recording.compose!(bucket: bureau, creator: @orga, parent: todoset, recordable: Todolist.new, title: "Suivis")
      a = @entry.meeting_actions.create!(body: "Relancer la commune", created_by: @orga)
      a.promote!(by: @orga, todolist_recording_id: liste.id)
      @bureau = bureau
    end
    action = lire["actions"].sole
    assert_equal "todo_open", action["state"]
    todo = @entry.meeting_actions.sole.todo_recording
    assert_equal({ "location" => "Bureau · Suivis", "list_id" => todo.parent_id, "url" => "/app/projets/#{@bureau.id}/todos/#{todo.id}" }, action["todo"])
    assert_nil action["no_access"]
  end

  test "a writer gets their own note to rewrite, the people and where a task can go; a cancelled event offers none" do
    Current.set(user: @orga, hub: @hub) do
      bureau = Project.create!(hub: @hub, name: "Bureau", kind: "circle", creator: @orga, access: "invite_only")
      [ @orga, @membre ].each { |u| bureau.project_memberships.create!(user: u) }
      todoset = bureau.install_tool!(kind: "todoset", name: "To-dos", creator: @orga).root_recording
      @liste = Recording.compose!(bucket: bureau, creator: @orga, parent: todoset, recordable: Todolist.new, title: "Suivis")
      @bureau = bureau
      @entry.meeting_notes.create!(user: @orga, body: "<div>Les notes de l'orga</div>")
    end

    m = lire
    assert m["can_write"]
    assert_nil m["my_note"], "no note yet: it is born at the first write"
    assert_equal [ false ], m["meeting_notes"].map { |n| n["mine"] }
    assert_includes m["people"].map { |p| p["id"] }, @orga.id
    assert_includes m.dig("task_targets", "projects").map { |p| p["id"] }, @bureau.id
    assert_includes m.dig("task_targets", "lists"), { "id" => @liste.id, "label" => "Bureau · Suivis" }
    assert_includes m.dig("task_targets", "list_projects").map { |p| p["id"] }, @bureau.id

    post "/api/v1/recordings/#{@rec.id}/meeting_notes", params: { body: "<p>Ma <strong>note</strong></p>" }, headers: { "Origin" => "http://www.example.com" }, as: :json
    assert_response :created
    m = lire
    assert_includes m.dig("my_note", "html"), "<strong>note</strong>"
    assert_equal [ false, true ], m["meeting_notes"].sort_by { |n| n["mine"] ? 1 : 0 }.map { |n| n["mine"] }

    Current.set(user: @orga) { @entry.update!(cancelled_at: Time.current) }
    m = lire
    assert_not m["can_write"]
    assert_nil m["my_note"]
    assert_nil m["task_targets"]
    assert_empty m["people"]
  end

  test "an assignee who cannot open the project of the task is named" do
    Current.set(user: @orga, hub: @hub) do
      bureau = Project.create!(hub: @hub, name: "Bureau", kind: "circle", creator: @orga, access: "invite_only")
      bureau.project_memberships.create!(user: @orga)
      todoset = bureau.install_tool!(kind: "todoset", name: "To-dos", creator: @orga).root_recording
      liste = Recording.compose!(bucket: bureau, creator: @orga, parent: todoset, recordable: Todolist.new, title: "Suivis")
      a = @entry.meeting_actions.create!(body: "Relancer la commune", created_by: @orga)
      a.promote!(by: @orga, todolist_recording_id: liste.id)
      a.assign!([ @membre.id ])
    end
    sign_in_as @orga
    post switch_hub_path(@hub)
    action = lire["actions"].sole
    assert_equal [ @membre.id ], action["assignee_ids"]
    assert_match(/n'a pas accès à Bureau/, action["no_access"])
  end

  test "the minutes gestures come once the meeting has ended: write for writers, ask Nova, share for organizers" do
    Current.set(user: @orga) { @entry.update!(starts_at: 10.minutes.ago, ends_at: 1.hour.from_now, meeting_started_at: 5.minutes.ago) }
    assert_nil lire["minutes_gestures"], "not while it runs"

    Current.set(user: @orga) { @entry.update!(meeting_ended_at: 1.minute.ago) }
    g = lire["minutes_gestures"]
    assert_equal({ "source" => "", "by_hand" => false, "can_request" => true, "can_share" => false, "public_link" => nil }, g)

    Current.set(user: @orga) { @entry.write_minutes_by_hand!(@orga, "<p>Ce qui a été <strong>décidé</strong></p>") }
    m = lire
    assert m.dig("minutes_gestures", "by_hand")
    assert_includes m.dig("minutes_gestures", "source"), "<strong>décidé</strong>"
    assert_equal @orga.display_name, m.dig("minutes", "edited_by")

    patch "/api/v1/recordings/#{@rec.id}/minutes", params: { minutes: "<p>Retouché</p>" }, headers: { "Origin" => "http://www.example.com" }, as: :json
    assert_response :success
    m = lire
    assert_includes m.dig("minutes", "html"), "Retouché"
    assert_match(/\AÉcrit par #{Regexp.escape(@membre.display_name)} le \d+(er)? \p{L}+ à \d\d h \d\d\z/, m.dig("minutes", "edit_stamp"))
    assert m.dig("minutes", "edited_at").present?
    assert_nil m.dig("minutes", "nova_stamp")

    Current.set(user: @orga) { @entry.write_nova_minutes!("<p>Par Nova</p>", template_title: "Classique") }
    assert_not lire.dig("minutes_gestures", "can_share"), "sharing is for organizers"
    assert_equal false, lire["can_regenerate_summary"], "regenerating the summary is for organizers"
    sign_in_as @orga
    post switch_hub_path(@hub)
    m = lire
    assert m.dig("minutes_gestures", "can_share")
    assert_equal true, m["can_regenerate_summary"], "an organizer, minutes present"
    assert_equal [ true, false, "Classique" ], m["minutes"].values_at("by_nova", "retouched", "template")
    assert_match(/\Ale \d+(er)? \p{L}+ à \d\d h \d\d · gabarit « Classique »\z/, m.dig("minutes", "nova_stamp"))
    assert_nil m.dig("minutes", "edit_stamp"), "Nova's own text carries no human signature"
  end

  test "the working HTML of the minutes and of my note is sanitized before it reaches an editor" do
    piege = %(<div>Bon<script>alert(1)</script><img src="x" onerror="alert(2)"><a href="javascript:alert(3)">lien</a><strong>gras</strong></div>)
    Current.set(user: @orga) do
      @entry.update!(minutes: piege, meeting_started_at: 2.days.ago.change(hour: 9), meeting_ended_at: 2.days.ago.change(hour: 11))
    end
    Current.set(user: @membre) { @entry.meeting_notes.create!(user: @membre, body: piege) }

    m = lire
    [ m.dig("minutes_gestures", "source"), m.dig("my_note", "html") ].each do |html|
      assert_includes html, "<strong>gras</strong>"
      assert_no_match(/<script|onerror|javascript:/i, html)
    end
  end

  test "the creator line, the type links, the last time and the transcript, as on the v1 screen" do
    Current.set(user: @orga) do
      @avant.recordable.meeting_actions.create!(body: "Relire le budget", created_by: @orga, owner: @orga).settle!
      @ouverte = @avant.recordable.meeting_actions.create!(body: "Écrire le protocole d'accueil", created_by: @orga, owner: @membre)
      @avant.recordable.update!(minutes: "<div>Le cursus est lancé.</div>")
      @type.links.create!(label: "Le tableau de bord", url: "/app/projets")
      @type.links.create!(label: "Le dossier partagé", url: "https://drive.exemple.org/dossier")
      @entry.update!(meeting_started_at: 2.days.ago.change(hour: 9, min: 30), meeting_ended_at: 2.days.ago.change(hour: 11, min: 5))
      @entry.update_columns(recurrence: "weekly")
    end

    m = lire
    assert_equal @orga.display_name, m["creator"]
    assert_equal @rec.created_at.iso8601, m["created_at"]
    assert_equal "Toutes les semaines", m["recurrence_label"]
    assert_equal "Réunion terminée, de 09:30 à 11:05", m["ended_times"]
    assert_equal [ [ "Le tableau de bord", true ], [ "Le dossier partagé", false ] ], m["type_links"].map { |l| l.values_at("label", "internal") }

    dernier = m["last_time"]
    assert_equal "/app/meetings/#{@avant.id}", dernier.dig("previous", "url")
    assert_equal [ "Le cursus est lancé." ], dernier["summary_paragraphs"]
    assert dernier["minutes"]
    assert dernier["can_carry"], "whoever writes in the project carries an open task forward"
    assert_equal 2, dernier["total"]
    bilans = dernier["tallies"].index_by { |t| t["owner"] }
    assert_equal "1 faite sur 1", bilans[@orga.display_name]["count_label"]
    assert_nil bilans[@orga.display_name]["open_label"]
    assert_equal "aucune faite sur 1", bilans[@membre.display_name]["count_label"]
    assert_equal "1 ouverte", bilans[@membre.display_name]["open_label"]
    assert_equal [ [ "Écrire le protocole d'accueil", "Encore ouverte" ] ], bilans[@membre.display_name]["actions"].map { |a| a.values_at("body", "state_label") }
    assert_equal [ [ @ouverte.id, @membre.display_name, false ] ], dernier["outstanding"].map { |a| a.values_at("id", "owner", "carried") }

    post "/api/v1/recordings/#{@rec.id}/last_time/carry/#{@ouverte.id}", headers: { "Origin" => "http://www.example.com" }, as: :json
    assert_response :created
    m = lire
    assert m.dig("last_time", "outstanding", 0, "carried")
    assert_includes m["actions"].map { |a| a["body"] }, "Écrire le protocole d'accueil"

    assert_equal({ "present" => false }, m["transcript"], "an ended meeting offers the transcript section, empty")
    Current.set(user: @orga) { MeetingTranscript.create!(schedule_entry: @entry, created_by: @orga, status: "processing") }
    t = lire["transcript"]
    assert_equal [ true, "processing", false ], t.values_at("present", "status", "ready")
    assert_nil t["download_url"]
  end

  test "running, the creator line hides; without a previous edition or outside the meeting mode, nothing more" do
    Current.set(user: @orga) { @entry.update!(meeting_started_at: 1.minute.ago) }
    m = lire
    assert_nil m["creator"]
    assert_nil m["ended_times"]
    assert_nil m["recurrence_label"]

    m = lire(@avant.id)
    assert_nil m["last_time"], "the first edition has no last time"
    assert_nil m["transcript"], "an upcoming meeting without a transcript has no transcript section"
    assert_equal @orga.display_name, m["creator"]

    Current.set(user: @orga) { @type.links.create!(label: "Lien", url: "/app/projets"); @avant.recordable.update!(meeting_type: nil) }
    assert_equal [], lire(@avant.id)["type_links"]
  end

  test "the comment thread with its separators, and the boosts, through the doors every recording has" do
    origine = { "Origin" => "http://www.example.com" }
    Current.set(user: @orga) do
      @entry.update!(meeting_started_at: 2.days.ago.change(hour: 9), meeting_ended_at: 2.days.ago.change(hour: 11))
    end
    post "/api/v1/recordings/#{@rec.id}/comments", params: { body: "<div>On reporte <strong>le budget</strong><script>alert(1)</script></div>" }, headers: origine, as: :json
    assert_response :created
    m = lire
    c = m["comments"].sole
    assert_equal @membre.display_name, c["author"]
    assert_includes c["body_html"], "<strong>le budget</strong>"
    assert_not_includes c["body_html"], "<script"
    assert_not c["voice_note"]
    assert_match(/\A\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d\.\d{3}/, c["created_at"], "les heures du fil portent les millisecondes")
    assert m["can_comment"]
    assert_not m["comments_closed"]
    assert_equal [ "Pendant la réunion", "Après la réunion" ], m["thread_separators"].map { |sep| sep["label"] }
    assert_equal @entry.meeting_ended_at.iso8601(3), m["thread_separators"].last["at"]

    post "/api/v1/recordings/#{@rec.id}/boost", params: { content: "🎉" }, headers: origine, as: :json
    assert_response :created
    post "/api/v1/recordings/#{@rec.id}/boost", params: { content: "Bravo" }, headers: origine, as: :json
    Current.set(user: @orga) { @rec.boost!(booster: @orga, content: "👍") }
    m = lire
    assert m["can_boost"]
    assert_equal [ [ "🎉", true ], [ "Bravo", true ], [ "👍", false ] ], m["boosts"].map { |b| b.values_at("content", "mine") }

    bravo = m["boosts"].find { |b| b["content"] == "Bravo" }
    delete "/api/v1/recordings/#{@rec.id}/boost", params: { boost_id: bravo["id"] }, headers: origine, as: :json
    assert_response :no_content
    assert_equal [ "🎉", "👍" ], lire["boosts"].map { |b| b["content"] }, "boost_id removes that boost of mine"

    orga_boost = lire["boosts"].find { |b| b["content"] == "👍" }
    delete "/api/v1/recordings/#{@rec.id}/boost", params: { boost_id: orga_boost["id"] }, headers: origine, as: :json
    assert_response :not_found, "someone else's boost is not mine to remove"

    Current.set(user: @orga) { @rec.update!(comments_closed_at: Time.current) }
    m = lire
    assert m["comments_closed"]
    assert_not m["can_comment"]
  end

  test "each comment carries what its ••• menu reads, and the subscribers block sits under the thread" do
    origine = { "Origin" => "http://www.example.com" }
    dehors = User.create!(email_address: "dehors@exemple.org", password: "secret-123456", first_name: "Paul", last_name: "Dehors")
    @hub.memberships.create!(user: dehors, role: "member")
    nova = User.create!(email_address: "nova-reunion@exemple.org", full_name: "Nova", kind: "ai", password: SecureRandom.hex(16))
    @hub.memberships.create!(user: nova, role: "member")
    @project.project_memberships.create!(user: nova)
    Current.set(user: @orga) { @rec.comment!(creator: @orga, body: "<div>Ordre du jour envoyé.</div>") }
    post "/api/v1/recordings/#{@rec.id}/comments", params: { body: "<div>Merci</div>" }, headers: origine, as: :json
    assert_response :created

    m = lire
    du_orga, le_mien = m["comments"]
    assert_not du_orga["can_edit"], "on ne corrige que son commentaire"
    assert_not du_orga["can_trash"]
    assert le_mien["can_edit"]
    assert le_mien["can_trash"]
    assert le_mien["can_boost"]
    assert_not le_mien["bookmarked"]
    assert_includes le_mien["notified"], @orga.display_name
    assert_not_includes le_mien["notified"], @membre.display_name, "l'auteur n'est jamais compté parmi les prévenus"

    post "/api/v1/recordings/#{du_orga["id"]}/bookmark", headers: origine, as: :json
    post "/api/v1/recordings/#{du_orga["id"]}/boost", params: { content: "👏" }, headers: origine, as: :json
    patch "/api/v1/recordings/#{du_orga["id"]}", params: { body: "<div>Réécrit</div>" }, headers: origine, as: :json
    assert_response :forbidden
    du_orga = lire["comments"].first
    assert du_orga["bookmarked"]
    assert_equal [ [ "👏", true ] ], du_orga["boosts"].map { |b| b.values_at("content", "mine") }

    patch "/api/v1/recordings/#{le_mien["id"]}", params: { body: "<div>Merci beaucoup</div>" }, headers: origine, as: :json
    assert_response :success
    assert_includes lire["comments"].last["body_html"], "Merci beaucoup"

    sub = lire["subscription"]
    assert sub["subscribed"]
    assert sub["can_subscribe"]
    assert_not sub["can_opt_out"], "a participant cannot opt out of meeting comment notifications"
    assert_not sub["can_manage_people"], "meeting notified people are the participants"
    assert_equal sub["subscribers"].size, sub["sentence"][/\d+/].to_i
    assert_includes sub["subscribers"].map { |s| s["id"] }, @orga.id, "participants are always in the audience"
    assert_includes sub["subscribers"].map { |s| s["id"] }, @membre.id
    ids = sub["candidates"].map { |c| c["id"] }
    assert_equal @project.mentionable_users.reject(&:ai?).map(&:id).sort, ids.sort, "la pièce fermée : qui peut voir la réunion"
    assert_not_includes ids, nova.id, "Nova ne lit aucune notification"
    assert_includes ids, @orga.id
    assert_not_includes ids, dehors.id, "invite_only : personne du dehors"
    assert sub["candidates"].find { |c| c["id"] == @orga.id }["locked"]
    assert sub["candidates"].find { |c| c["id"] == @membre.id }["locked"]

    post "/api/v1/recordings/#{@rec.id}/subscription", params: { user_id: dehors.id }, headers: origine, as: :json
    assert_response :forbidden
    assert_equal "not_subscribable", JSON.parse(response.body).dig("error", "code")
    assert_not @rec.subscribed?(dehors)

    delete "/api/v1/recordings/#{@rec.id}/subscription", params: { user_id: @orga.id }, headers: origine, as: :json
    assert_response :forbidden
    assert_equal "always_notified", JSON.parse(response.body).dig("error", "code")
    assert lire["subscription"]["candidates"].find { |c| c["id"] == @orga.id }["subscribed"]

    delete "/api/v1/recordings/#{@rec.id}/subscription", headers: origine, as: :json
    assert_response :forbidden
    assert_equal "always_notified", JSON.parse(response.body).dig("error", "code")
    assert lire["subscription"]["subscribed"], "a participant stays notified"
  end

  test "commenting on a meeting notifies every participant even without a subscription row" do
    @rec.subscriptions.destroy_all
    assert_empty @rec.subscriptions

    assert_difference -> { Notification.where(recipient: @orga, recording: @rec, kind: "comment").count }, 1 do
      Current.set(user: @membre) { @rec.comment!(creator: @membre, body: "<div>Sans abonnement préalable.</div>") }
    end
    assert_equal [ @orga.id, @membre.id ].sort, @rec.reload.comment_audience.map(&:id).sort
  end

  test "the agenda proposals: who proposes, who decides, where a postponement lands" do
    origine = { "Origin" => "http://www.example.com" }
    prochaine = reunion("Réunion d'équipe : décembre", 5.days.from_now)
    suivante = reunion("Réunion d'équipe : janvier", 30.days.from_now)
    [ prochaine, suivante ].each do |r|
      r.recordable.designate_organizers!([ @orga.id ])
      r.recordable.designate_participants!([ @orga.id, @membre.id ])
    end

    m = lire(prochaine.id)["proposals"]
    assert m["can_propose"], "a participant proposes"
    assert_not m["can_decide"]
    assert_nil m["closed_notice"]
    assert_equal [], m["items"]

    post "/api/v1/recordings/#{prochaine.id}/agenda_proposals", params: { title: "Le local à vélos", description: "Deux lignes." }, headers: origine, as: :json
    assert_response :created
    item = lire(prochaine.id).dig("proposals", "items").sole
    assert_equal [ "Le local à vélos", "Deux lignes.", @membre.display_name, true ], item.values_at("title", "description", "author", "mine")

    sign_in_as @orga
    post switch_hub_path(@hub)
    m = lire(prochaine.id)["proposals"]
    assert m["can_decide"]
    assert m["can_accept"]
    assert_not m.dig("items", 0, "mine")
    assert_match(/« Réunion d'équipe : janvier »/, m["postpone_to"])
    assert_nil m["postpone_unavailable"]

    post "/api/v1/recordings/#{prochaine.id}/agenda_proposals/#{item["id"]}/postpone", headers: origine, as: :json
    assert_response :success
    assert_equal [], lire(prochaine.id).dig("proposals", "items")
    reportee = lire(suivante.id).dig("proposals", "items").sole
    assert_match(/\Areporté du /, reportee["postponed_from"])
    m = lire(suivante.id)["proposals"]
    assert_nil m["postpone_to"]
    assert_equal "Aucune prochaine réunion « Réunion d'équipe » n'est planifiée : planifie-la d'abord pour y reporter ce point.", m["postpone_unavailable"]

    m = lire["proposals"]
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
    a_venir = reunion("Réunion d'équipe : décembre", 3.days.from_now, location: "Salle du verger")
    assert_equal({ "available" => GoogleMeet::Config.available? }, lire(a_venir.id)["meeting_link_offer"],
                 "a participant who is not an organizer is offered the button")

    a_venir.recordable.update!(location: "Salle du verger · https://meet.google.com/abc-defg-hij")
    assert_nil lire(a_venir.id)["meeting_link_offer"], "never a second link from the page"

    a_venir.recordable.update!(location: "Salle du verger")
    Current.set(user: @orga) { a_venir.recordable.cancel!(@orga) }
    assert_nil lire(a_venir.id)["meeting_link_offer"], "a cancelled event offers no room"

    @entry.update!(location: "Salle du verger", meeting_started_at: 2.days.ago.change(hour: 9), meeting_ended_at: 2.days.ago.change(hour: 11))
    assert_nil lire["meeting_link_offer"], "nor does a meeting that has ended"
  end

  test "the compte rendu's public link: offered once there are minutes, to whoever writes in the project" do
    @entry.update!(location: "Salle du verger", meeting_started_at: 2.days.ago.change(hour: 9), meeting_ended_at: 2.days.ago.change(hour: 11))
    assert_nil lire.dig("minutes_gestures", "public_link"), "nothing to share before the minutes"

    @entry.update!(minutes: "<div>Décisions : on garde l'enveloppe.</div>")
    assert_equal({ "link" => nil }, lire.dig("minutes_gestures", "public_link"))

    origine = { "Origin" => "http://www.example.com" }
    post "/api/v1/recordings/#{@rec.id}/public_link", headers: origine, as: :json
    assert_response :created
    lien = lire.dig("minutes_gestures", "public_link", "link")
    assert_equal true, lien["active"]
    assert_equal "/public/#{@rec.reload.public_link.token}", lien["path"]

    patch "/api/v1/recordings/#{@rec.id}/public_link", params: { active: false }, headers: origine, as: :json
    assert_response :success
    assert_equal false, lire.dig("minutes_gestures", "public_link", "link", "active")
  end

  test "the public link API refuses what the screen does not offer: a read-only reader, an event without minutes" do
    origine = { "Origin" => "http://www.example.com" }
    @entry.update!(meeting_started_at: 2.days.ago.change(hour: 9), meeting_ended_at: 2.days.ago.change(hour: 11))
    post "/api/v1/recordings/#{@rec.id}/public_link", headers: origine, as: :json
    assert_response :unprocessable_content
    assert_equal "not_shareable", JSON.parse(response.body).dig("error", "code")

    @entry.update!(minutes: "<div>Décisions.</div>")
    @project.project_memberships.find_by!(user: @membre).destroy!
    post "/api/v1/recordings/#{@rec.id}/public_link", headers: origine, as: :json
    assert_response :not_found, "a reader who no longer writes in the project does not reach it"
    assert_nil @rec.reload.public_link
  end

  test "re-activating a public link checks again that there is something to show (422 not_shareable)" do
    origine = { "Origin" => "http://www.example.com" }
    @entry.update!(minutes: "<div>Décisions.</div>", meeting_started_at: 2.days.ago.change(hour: 9), meeting_ended_at: 2.days.ago.change(hour: 11))
    post "/api/v1/recordings/#{@rec.id}/public_link", headers: origine, as: :json
    assert_response :created
    patch "/api/v1/recordings/#{@rec.id}/public_link", params: { active: false }, headers: origine, as: :json
    assert_response :success

    @entry.reload.update!(minutes: "")
    patch "/api/v1/recordings/#{@rec.id}/public_link", params: { active: true }, headers: origine, as: :json
    assert_response :unprocessable_content
    assert_equal "not_shareable", JSON.parse(response.body).dig("error", "code")
    assert_not @rec.reload.public_link.active
  end

  test "during an impersonation, a public link is neither created nor re-activated (403 impersonation_refused)" do
    origine = { "Origin" => "http://www.example.com" }
    @entry.update!(minutes: "<div>Décisions.</div>", meeting_started_at: 2.days.ago.change(hour: 9), meeting_ended_at: 2.days.ago.change(hour: 11))
    lien = PublicLink.publish!(@rec, creator: @membre, include_comments: false)
    lien.deactivate!

    @orga.update!(superadmin: true)
    sign_in_as @orga
    post switch_hub_path(@hub)
    post network_impersonations_path, params: { user_id: @membre.id, hub_id: @hub.id }
    assert_equal @membre, ImpersonationSession.order(:id).last.target_user

    lien.destroy!
    post "/api/v1/recordings/#{@rec.id}/public_link", headers: origine, as: :json
    assert_response :forbidden
    assert_equal "impersonation_refused", JSON.parse(response.body).dig("error", "code")
    assert_equal I18n.t("public_links.impersonation_refused"), JSON.parse(response.body).dig("error", "message")
    assert_nil @rec.reload.public_link

    PublicLink.publish!(@rec, creator: @membre, include_comments: false).deactivate!
    patch "/api/v1/recordings/#{@rec.id}/public_link", params: { active: true }, headers: origine, as: :json
    assert_response :forbidden
    assert_equal "impersonation_refused", JSON.parse(response.body).dig("error", "code")
    assert_not @rec.reload.public_link.active
  end

  test "« N en ligne »: read from Google only inside the window of a meeting with a Google Meet link" do
    meet = "https://meet.google.com/abc-defg-hij"
    en_cours = reunion("Réunion d'équipe : décembre", Time.current, location: "Salle · #{meet}")
    en_cours.recordable.update!(starts_at: 10.minutes.ago, ends_at: 50.minutes.from_now)
    stub_singleton(GoogleMeet::Config, :available?, -> { true }) do
      stub_singleton(GoogleMeet, :presents, ->(url) { url == meet ? 3 : nil }) do
        assert_equal true, lire(en_cours.id)["meet_presence"]
        get "/api/v1/my/meetings/#{en_cours.id}/meet_presence"
        assert_response :success
        assert_equal({ "count" => 3 }, JSON.parse(response.body)["meet_presence"])

        plus_tard = reunion("Réunion d'équipe : janvier", 20.days.from_now, location: "Salle · #{meet}")
        assert_equal false, lire(plus_tard.id)["meet_presence"]
        get "/api/v1/my/meetings/#{plus_tard.id}/meet_presence"
        assert_equal({ "count" => nil }, JSON.parse(response.body)["meet_presence"], "no reading at Google outside the window")
      end
    end
  end

  test "the event block: .ics, the page, and the registrations only to who writes in the project" do
    m = lire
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
    page = Current.set(user: @orga) { @entry.create_page!(by: @orga) }
    m = lire
    assert_equal({ "id" => page.id, "title" => page.title, "url" => "/app/projets/#{@project.id}/documents/document/#{page.id}", "excerpt" => nil }, m.dig("event", "page"))
    Current.set(user: @orga) { page.recordable.update!(body: "<div>#{"Programme du chantier participatif. " * 8}</div>") }
    extrait = lire.dig("event", "page", "excerpt")
    assert_equal 140, extrait.length
    assert extrait.start_with?("Programme du chantier participatif.")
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
    r = lire.dig("event", "registrations")
    assert r["form"]
    assert r["open"]

    # Disabled (public_registrations off): hide the strip; composer re-enables.
    form.update!(enabled: false)
    assert_equal({ "form" => false, "can_open" => false }, lire.dig("event", "registrations"))
    form.update!(enabled: true)

    # Un projet sur invitation où @membre n'est pas : il le LIT (ISC-1071), sans y écrire.
    ferme, evenement = Current.set(user: @orga, hub: @hub) do
      projet = Project.create!(hub: @hub, name: "Bureau", kind: "circle", creator: @orga, access: "invite_only")
      projet.project_memberships.create!(user: @orga)
      agenda = projet.install_tool!(kind: "schedule", name: "Agenda", creator: @orga).root_recording
      ev = Recording.compose!(bucket: projet, creator: @orga, parent: agenda, title: "Portes ouvertes",
                              recordable: ScheduleEntry.new(starts_at: 3.days.from_now.change(hour: 9)))
      ev.recordable.create_registration_form!(enabled: true)
      [ projet, ev ]
    end
    refute ferme.writable_by?(@membre)
    assert Recording.openable_by(@membre, @hub).exists?(evenement.id)
    e = lire(evenement.id)["event"]
    assert_nil e["registrations"], "a reader sees no registrations"
    refute e["can_create_page"]
    refute e["can_cancel"], "a reader does not cancel"
    refute e["can_resync_google"]
  end

  test "the event block: Academy logistics, reinstate once cancelled, Google resend to organisers only" do
    @project.update_columns(kind: "academy")
    Current.set(user: @orga) do
      @entry.update!(meeting_point: "Parking du verger", accommodation_info: "<div>Gîte sur place</div>", packing_list: "Bottes\nGants")
    end
    l = lire.dig("event", "logistics")
    assert_equal "Parking du verger", l["meeting_point"]
    assert_includes l["accommodation_html"], "Gîte sur place"
    assert_nil l["meals_html"]
    assert_equal %w[Bottes Gants], l["packing_list"]
    assert_equal [], l["facilitators"]

    Current.set(user: @orga) { @entry.cancel!(@orga, reason: "Météo") }
    e = lire["event"]
    refute e["can_cancel"]
    assert e["can_reinstate"]

    Current.set(user: @orga) { @entry.reinstate!(@orga) }
    GoogleCalendarSync.store!(@hub, true)
    refute lire.dig("event", "can_resync_google"), "a participant who is not an organiser does not resend"
    sign_in_as @orga
    post switch_hub_path(@hub)
    assert lire.dig("event", "can_resync_google")
  end

  test "the page carries a task's detail, a point's note source and the next edition offer" do
    Current.set(user: @orga) do
      point = @entry.agenda_items.create!(title: "Budget", position: 0)
      pause = @entry.agenda_items.create!(kind: "pause", duration_minutes: 10, position: 1)
      AgendaNote.write!(agenda_item: point, user: @orga, html: "<div>À garder</div>")
      bureau = Project.create!(hub: @hub, name: "Bureau", kind: "circle", creator: @orga, access: "all_access")
      bureau.project_memberships.create!(user: @orga)
      todoset = bureau.install_tool!(kind: "todoset", name: "To-dos", creator: @orga).root_recording
      liste = Recording.compose!(bucket: bureau, creator: @orga, parent: todoset, recordable: Todolist.new, title: "Suivis")
      a = @entry.meeting_actions.create!(body: "Relancer la commune", created_by: @orga)
      a.promote!(by: @orga, todolist_recording_id: liste.id)
      a.write_todo_description!("<div>Appeler <strong>lundi</strong></div>")
      a.add_todo_subtask!("Trouver le numéro", by: @orga)
    end
    m = lire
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
    ne = lire["next_edition"]
    assert_equal [ @hub.id, @project.id ], [ ne["hub_id"], ne["project_id"] ]
    assert_nil ne["known"], "no later edition: the button is offered"
    assert_includes ne["hint"], "Réunion d'équipe"
  end

  test "next edition: an existing later edition is named instead of offering a duplicate, and nothing outside meeting mode" do
    @entry.update_columns(meeting_started_at: 2.days.ago, meeting_ended_at: 2.days.ago + 1.hour)
    suivante = reunion("Réunion d'équipe : décembre", 9.days.from_now)
    ne = lire["next_edition"]
    assert_equal "/app/meetings/#{suivante.id}", ne.dig("known", "url")
    assert_equal I18n.l(suivante.recordable.starts_at.to_date, format: :long_with_weekday), ne.dig("known", "date_label")

    @entry.update_columns(meeting_mode: false)
    assert_nil lire["next_edition"], "the v1 block is for meeting mode only"
  end

  # ── Les restes de la réunion v1 : horloge, mode, suppression, heures du groupe ──

  test "clock: a running meeting gives its start and planned duration, its current point gives since when" do
    Current.set(user: @orga) do
      premier = @entry.agenda_items.create!(title: "Budget", duration_minutes: 25, position: 0)
      @entry.agenda_items.create!(title: "Verger", duration_minutes: 30, position: 1)
      @entry.update_columns(meeting_started_at: 42.minutes.ago, meeting_ended_at: nil)
      @entry.move_to_agenda_item!(premier, @orga)
    end
    m = lire
    assert_equal "running", m["status"]
    assert_equal 120, m["planned_minutes"]
    assert_in_delta 42.minutes.ago.to_f, Time.zone.parse(m["started_at"]).to_f, 5
    courant, autre = m["agenda"]
    assert_equal "current", courant["state"]
    assert courant["current_since"].present?
    assert_nil autre["current_since"]
  end

  test "clock: nothing outside a running meeting" do
    m = lire
    assert_nil m["started_at"]
    assert_nil m["planned_minutes"]
  end

  test "event gestures: organizers may toggle the meeting mode, never while it runs; delete is organizers and creator only" do
    # @membre writes in the project but neither organizes nor created the event.
    e = lire["event"]
    assert_equal false, e["can_toggle_meeting_mode"]
    assert_equal false, e["can_delete"]
    assert_equal false, e["in_series"]
    assert_equal false, e["meeting_data"]

    sign_in_as @orga
    post switch_hub_path(@hub)
    assert_equal true, lire["event"]["can_toggle_meeting_mode"]
    assert_equal true, lire["event"]["can_delete"], "organizer (also creator) may delete"
    @entry.agenda_items.create!(title: "Budget", position: 0)
    assert_equal true, lire["event"]["meeting_data"]

    @entry.update_columns(meeting_started_at: 5.minutes.ago, meeting_ended_at: nil)
    assert_equal false, lire["event"]["can_toggle_meeting_mode"], "not while the meeting runs"
  end

  test "group timesheet: only the organizers of an ended meeting, prefilled like the v1 modal" do
    @project.update!(time_tracking_enabled: true)
    assert_nil lire["group_timesheet"], "a participant who does not organize has no such gesture"

    sign_in_as @orga
    post switch_hub_path(@hub)
    @entry.update_columns(starts_at: 1.hour.from_now, ends_at: 2.hours.from_now)
    assert_nil lire["group_timesheet"], "the meeting is not over yet"

    @entry.update_columns(starts_at: 2.days.ago.change(hour: 9), ends_at: 2.days.ago.change(hour: 11), meeting_started_at: 2.days.ago, meeting_ended_at: 2.days.ago + 2.hours)
    g = lire["group_timesheet"]
    assert_equal 2.0, g["hours"]
    assert_equal "Réunion d'équipe : novembre", g["note"]
    assert_equal false, g["correction"]
    assert_equal true, g["tracking_enabled"]
    assert_equal Timesheet::NOTE_MAX, g["note_max"]
    assert_equal [ @orga.id, @membre.id ].sort, g["people"].map { |p| p["id"] }.sort
    assert g["people"].all? { |p| p["checked"] && !p["logged"] && p["billable"] && !p["beyond_package"] && p["kilometers"] == 0 }

    Timesheet.compose_for!(project: @project, creator: @orga,
                           sheet: Timesheet.new(user: @membre, worked_on: @entry.group_timesheet_day, hours: 1.5, billable: false,
                                                kilometers: 12, description: "Réunion d'équipe : novembre", schedule_entry: @entry))
    g = lire["group_timesheet"]
    assert_equal true, g["correction"]
    assert_equal 1.5, g["hours"]
    ligne = g["people"].find { |p| p["id"] == @membre.id }
    assert_equal [ true, true, 12, false ], [ ligne["logged"], ligne["checked"], ligne["kilometers"], ligne["billable"] ]
    assert_equal false, g["people"].find { |p| p["id"] == @orga.id }["checked"], "in correction, only the logged are ticked"
  end

  test "group timesheet: nothing when the meeting is not over for an event outside meeting mode that is still to come" do
    sign_in_as @orga
    post switch_hub_path(@hub)
    @entry.update_columns(starts_at: 3.days.from_now, ends_at: 3.days.from_now + 1.hour, meeting_mode: false)
    assert_nil lire["group_timesheet"]
  end

  # ── Le menu de la fiche (v1 `shared/_recording_management`) ────────────────

  def projet_avec_calendrier(nom, hub: @hub, **attrs)
    projet = Project.create!(hub: hub, name: nom, kind: "circle", creator: @orga, access: "all_access", **attrs)
    projet.install_tool!(kind: "schedule", name: "Calendrier", creator: @orga)
    projet
  end

  test "menu: the page says which gestures are offered, and who was notified" do
    projet_avec_calendrier("Verger commun")
    e = lire["event"]
    assert_equal true, e["can_move"]
    assert_equal false, e["archived"]
    assert_equal true, e["can_archive"]
    assert_equal true, e["can_close_comments"]
    assert_equal [ false, false ], [ e["spotlighted"], e["can_unspotlight"] ]
    assert_kind_of Array, e["notified"]
  end

  test "move_targets lists the projects where the reader writes, with a calendar, in the hub, never the current one" do
    verger = projet_avec_calendrier("Verger commun")
    sans_calendrier = Project.create!(hub: @hub, name: "Sans agenda", kind: "circle", creator: @orga, access: "all_access")
    gabarit = projet_avec_calendrier("Gabarit", is_template: true)
    ailleurs = projet_avec_calendrier("Ailleurs", hub: hubs(:catalunya))

    get "/api/v1/my/meetings/#{@rec.id}/move_targets"
    assert_response :success
    ids = JSON.parse(response.body)["projects"].map { |p| p["id"] }
    assert_includes ids, verger.id
    [ @project, sans_calendrier, gabarit, ailleurs ].each { |p| assert_not_includes ids, p.id }
  end

  test "move_targets puts the hub calendar (HQ) first, even without a Calendar tool, and move accepts it" do
    verger = projet_avec_calendrier("Verger commun")
    qg = @hub.hq_project || @hub.ensure_hq!(@orga)
    qg.tools.where(kind: "schedule").destroy_all
    assert_not_equal qg.id, @rec.bucket_id

    get "/api/v1/my/meetings/#{@rec.id}/move_targets"
    assert_response :success
    projets = JSON.parse(response.body)["projects"]
    assert_equal [ qg.id, verger.id ], projets.map { |p| p["id"] }.first(2)
    assert_equal I18n.t("ui.cal_hub_calendar"), projets.first["name"]
    assert_equal true, lire["event"]["can_move"]

    patch "/api/v1/my/meetings/#{@rec.id}/move", params: { target_project_id: qg.id }, as: :json, headers: ORIGIN
    assert_response :success
    assert_equal qg.id, @rec.reload.bucket_id
    assert qg.tools.exists?(kind: "schedule"), "le Calendrier est installé à l'atterrissage"
  end

  test "move: the event lands in the calendar of the target project" do
    verger = projet_avec_calendrier("Verger commun")
    patch "/api/v1/my/meetings/#{@rec.id}/move", params: { target_project_id: verger.id }, as: :json, headers: ORIGIN
    assert_response :success
    assert_equal verger.id, @rec.reload.bucket_id
    assert_equal verger.id, JSON.parse(response.body).dig("meeting", "project", "id")
  end

  test "move: a project outside move_targets is refused (another hub, no calendar, the project itself)" do
    ailleurs = projet_avec_calendrier("Ailleurs", hub: hubs(:catalunya))
    sans_calendrier = Project.create!(hub: @hub, name: "Sans agenda", kind: "circle", creator: @orga, access: "all_access")
    [ ailleurs.id, sans_calendrier.id, @project.id ].each do |cible|
      patch "/api/v1/my/meetings/#{@rec.id}/move", params: { target_project_id: cible }, as: :json, headers: ORIGIN
      assert_response :unprocessable_content
      assert_equal "target_project_not_found", JSON.parse(response.body).dig("error", "code")
    end
    assert_equal @project.id, @rec.reload.bucket_id
  end

  test "move: a project the reader cannot write is not offered" do
    ferme = Project.create!(hub: @hub, name: "Fermé", kind: "circle", creator: @orga, access: "invite_only")
    ferme.project_memberships.create!(user: @orga)
    Current.set(user: @orga) { ferme.install_tool!(kind: "schedule", name: "Calendrier", creator: @orga) }
    get "/api/v1/my/meetings/#{@rec.id}/move_targets"
    assert_not_includes JSON.parse(response.body)["projects"].map { |p| p["id"] }, ferme.id
    patch "/api/v1/my/meetings/#{@rec.id}/move", params: { target_project_id: ferme.id }, as: :json, headers: ORIGIN
    assert_response :unprocessable_content
    assert_equal @project.id, @rec.reload.bucket_id
  end

  test "move: an event of another hub or outside the reader's reach is a 404" do
    autre = hubs(:catalunya)
    projet = Project.create!(hub: autre, name: "Autre hub", kind: "circle", creator: @orga, access: "all_access")
    schedule = projet.install_tool!(kind: "schedule", name: "Calendrier", creator: @orga).root_recording
    rec = Recording.compose!(bucket: projet, creator: @orga, parent: schedule, title: "Ailleurs",
                             recordable: ScheduleEntry.new(starts_at: 1.day.from_now, ends_at: 1.day.from_now + 1.hour))
    get "/api/v1/my/meetings/#{rec.id}/move_targets"
    assert_response :not_found
    patch "/api/v1/my/meetings/#{rec.id}/move", params: { target_project_id: @project.id }, as: :json, headers: ORIGIN
    assert_response :not_found
    assert_equal projet.id, rec.reload.bucket_id
  end

  test "close_comments and reopen_comments are idempotent and the page reads them" do
    post "/api/v1/my/meetings/#{@rec.id}/close_comments", headers: ORIGIN
    assert_response :success
    assert_equal true, JSON.parse(response.body).dig("meeting", "comments_closed")
    post "/api/v1/my/meetings/#{@rec.id}/close_comments", headers: ORIGIN
    assert_response :success
    assert @rec.reload.comments_closed?
    post "/api/v1/my/meetings/#{@rec.id}/reopen_comments", headers: ORIGIN
    assert_response :success
    assert_equal false, JSON.parse(response.body).dig("meeting", "comments_closed")
    assert_not @rec.reload.comments_closed?
  end

  test "archive and restore through the spine are read back by the page, and the spotlight toggles" do
    post "/api/v1/recordings/#{@rec.id}/archive", headers: ORIGIN
    assert_response :success
    assert_equal true, lire["event"]["archived"]
    post "/api/v1/recordings/#{@rec.id}/restore", headers: ORIGIN
    assert_response :success
    assert_equal false, lire["event"]["archived"]

    assert_equal true, lire["event"]["can_spotlight"]
    post "/api/v1/recordings/#{@rec.id}/spotlight", headers: ORIGIN
    assert_response :created
    e = lire["event"]
    assert_equal [ true, false, true ], [ e["spotlighted"], e["can_spotlight"], e["can_unspotlight"] ]
  end

  # ISC-1457→1459 : « Heures pointées », en lecture, pour tout lecteur de la fiche.
  def pointer!(personne, entry: nil, jour: @entry.group_timesheet_day, hours: 2.5, **champs)
    Timesheet.compose_for!(project: @project, creator: personne,
                           sheet: Timesheet.new(user: personne, worked_on: jour, hours: hours, schedule_entry: entry, **champs))
  end

  test "heures pointees: a past event shows its attached lines apart from the presumed ones, to any reader who is not an organizer" do
    @entry.update_columns(meeting_mode: false, starts_at: 2.days.ago.change(hour: 9), ends_at: 2.days.ago.change(hour: 11))
    pointer!(@orga, entry: @entry, hours: 2, description: "Chantier")
    pointer!(@membre, entry: @entry, hours: 1.5, billable: false, kilometers: 12)
    pointer!(@membre, hours: 8, description: "Ailleurs")

    h = lire["timesheets"]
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
    assert_nil lire["timesheets"]

    @entry.update_columns(starts_at: 2.days.ago.change(hour: 9), ends_at: 2.days.ago.change(hour: 11))
    h = lire["timesheets"]
    assert_equal true, h["section"]
    assert_equal [ [], [] ], [ h["linked"], h["presumed"] ]
  end

  test "heures pointees: after the meeting, the attached lines move onto each person and the section keeps the presumed" do
    @entry.update_columns(starts_at: 2.days.ago.change(hour: 9), ends_at: 2.days.ago.change(hour: 11), meeting_started_at: 2.days.ago, meeting_ended_at: 2.days.ago + 2.hours)
    passant = User.create!(email_address: "passant@exemple.org", password: "secret-secret-1", first_name: "Passant", last_name: "Exemple")
    @hub.memberships.create!(user: passant, role: "member")
    @project.project_memberships.create!(user: passant)
    pointer!(@membre, entry: @entry, hours: 2)
    pointer!(passant, entry: @entry, hours: 1)

    h = lire["timesheets"]
    assert_equal false, h["section"], "nothing presumed: the section is silent"
    assert_equal true, h["linked_in_participants"]
    assert_equal [], h["linked"]
    assert_equal 2, h["count"]
    par_nom = h["people"].index_by { |p| p["user_id"] }
    assert_equal [ 1, 0 ], [ par_nom[@membre.id]["timesheets"].size, par_nom[@orga.id]["timesheets"].size ]
    assert_equal false, par_nom[passant.id]["invited"], "who logged hours without being on the list is « aussi là »"

    pointer!(@orga, hours: 4, description: "Ailleurs")
    h = lire["timesheets"]
    assert_equal true, h["section"]
    assert_equal [ "Ailleurs" ], h["presumed"].map { |t| t["note"] }
  end

  test "heures pointees: an ended meeting with no timesheet at all still lists every invitee, with nothing logged" do
    @entry.update_columns(starts_at: 2.days.ago.change(hour: 9), ends_at: 2.days.ago.change(hour: 11), meeting_started_at: 2.days.ago, meeting_ended_at: 2.days.ago + 2.hours)

    h = lire["timesheets"]
    assert_not_nil h, "the v1 lists each invitee under « Pas d'heures pointées »"
    assert_equal false, h["section"]
    assert_equal true, h["linked_in_participants"]
    assert_predicate h["people"], :present?
    assert h["people"].all? { |p| p["timesheets"] == [] }
    assert_includes h["people"].map { |p| p["user_id"] }, @orga.id
    assert_equal true, h["people"].find { |p| p["user_id"] == @orga.id }["organizer"]
  end

  test "heures pointees: never a line from another project" do
    autre = Project.create!(hub: @hub, name: "Autre", kind: "circle", creator: @orga, access: "invite_only")
    [ @orga, @membre ].each { |u| autre.project_memberships.create!(user: u) }
    @entry.update_columns(meeting_mode: false, starts_at: 2.days.ago.change(hour: 9), ends_at: 2.days.ago.change(hour: 11))
    Timesheet.compose_for!(project: autre, creator: @membre,
                           sheet: Timesheet.new(user: @membre, worked_on: @entry.group_timesheet_day, hours: 9, description: "Chez les autres"))

    h = lire["timesheets"]
    assert_equal [], h["presumed"]
    assert_equal 0, h["count"]
  end

  # ── « Cette réunion a eu lieu » (v1 `meeting_held`) ──────────────────────────

  test "the held gesture is offered to organizers on a past meeting nobody started, with the planned hours" do
    passe = reunion("Réunion d'équipe : septembre", 5.days.ago)
    assert_nil lire(passe.id)["held_defaults"], "a plain member is not offered it"
    assert_equal false, lire(passe.id)["can_record_past_meeting"]

    passe.recordable.designate_organizers!([ @membre.id ])
    m = lire(passe.id)
    assert_equal true, m["can_record_past_meeting"]
    assert_equal [ passe.recordable.starts_at.strftime("%Y-%m-%dT%H:%M"), passe.recordable.ends_at.strftime("%Y-%m-%dT%H:%M") ],
                 m["held_defaults"].values_at("started_at", "ended_at")

    # Ni démarrée, ni annulée, ni à venir : le geste se tait.
    passe.recordable.update_columns(meeting_started_at: 5.days.ago)
    assert_equal false, lire(passe.id)["can_record_past_meeting"]
    passe.recordable.update_columns(meeting_started_at: nil)
    passe.recordable.update_columns(cancelled_at: Time.current)
    assert_equal false, lire(passe.id)["can_record_past_meeting"], "an event cancelled is not recorded as held"
    futur = reunion("Réunion d'équipe : demain", 2.days.from_now)
    futur.recordable.designate_organizers!([ @membre.id ])
    assert_equal false, lire(futur.id)["can_record_past_meeting"]
  end

  # ── Le compte rendu d'un événement ordinaire reste lisible ───────────────────

  test "the minutes are read on an ordinary event, an upcoming meeting and a running meeting, with the public link for writers; the ended meeting carries the link in its gestures" do
    Current.set(user: @orga) { @entry.update!(minutes: "<div>Ce qu'on a décidé</div>", meeting_mode: false) }
    m = lire
    assert_includes m.dig("minutes", "html"), "décidé"
    assert_equal({ "link" => nil }, m.dig("minutes", "public_link"))

    post "/api/v1/recordings/#{@rec.id}/public_link", headers: ORIGIN, as: :json
    assert_response :success
    chemin = lire.dig("minutes", "public_link", "link", "path")
    assert_match(%r{\A/}, chemin)

    # À venir, en mode réunion (le défaut) : le compte rendu écrit d'avance se lit.
    Current.set(user: @orga) { @entry.update_columns(meeting_mode: true, starts_at: 2.days.from_now, ends_at: 2.days.from_now + 1.hour, meeting_started_at: nil, meeting_ended_at: nil) }
    m = lire
    assert_equal "upcoming", m["status"]
    assert_includes m.dig("minutes", "html"), "décidé"
    assert_equal chemin, m.dig("minutes", "public_link", "link", "path")

    # En cours : idem.
    Current.set(user: @orga) { @entry.update_columns(starts_at: 1.hour.ago, ends_at: 1.hour.from_now, meeting_started_at: 30.minutes.ago) }
    m = lire
    assert_equal "running", m["status"]
    assert_includes m.dig("minutes", "html"), "décidé"
    assert_equal chemin, m.dig("minutes", "public_link", "link", "path")

    # Terminée : la section du compte rendu porte le lien, pas `minutes`.
    Current.set(user: @orga) { @entry.update_columns(meeting_ended_at: 1.minute.ago) }
    m = lire
    assert_includes m.dig("minutes", "html"), "décidé"
    assert_nil m.dig("minutes", "public_link")
    assert_equal chemin, m.dig("minutes_gestures", "public_link", "link", "path")
  end
end
