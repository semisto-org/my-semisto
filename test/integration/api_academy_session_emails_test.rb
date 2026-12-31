require "test_helper"

# v2 : l'onglet « E-mails » d'une session (`GET /api/v1/my/academy/sessions/:id/emails`)
# et un e-mail écrit aux participant·es (`GET /api/v1/my/academy/sessions/:id/messages/:id`),
# jumeaux de l'écran v1 `participant_lists/emails` et `participant_lists/messages#show`.
# Même ordre, mêmes règles : le journal complet, la matrice qui ne suit aucun
# filtre, les dates à venir de la règle du job, le rattrapage de qui s'est
# inscrit après un envoi. Lecture pure, sans grant, par appartenance au projet.
class ApiAcademySessionEmailsTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @user = users(:two) # simple membre du hub, sans grant
    sign_in_as @user
    post switch_hub_path(@hub)
    GmailAcademy.reset_token!

    @type = @hub.training_types.create!(name: "Cursus")
    @activity = Project.create!(hub: @hub, name: "Concevoir sa forêt comestible", kind: "academy", academy_status: "confirmed",
                                registration_mode: "closed", creator: @user, access: "invite_only", training_type: @type)
    @activity.project_memberships.create!(user: @user)
    @list = @activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    @ada = register!("Ada")
    @bruno = register!("Bruno")
    @class_session = Recording.compose!(bucket: @activity, creator: @user, title: "Week-end 1",
                                 recordable: ScheduleEntry.new(starts_at: Time.zone.local(2026, 10, 3, 9), ends_at: Time.zone.local(2026, 10, 4, 17))).recordable
    record_log!(@ada, "confirmation", Time.zone.local(2026, 8, 1, 9, 15))
    record_log!(@ada, "reminder", Time.zone.local(2026, 9, 26, 8, 0), class_session: @class_session)
    record_log!(@bruno, "payment_link", Time.zone.local(2026, 9, 30, 17, 42), manual: true)
  end

  teardown { GmailAcademy.reset_token! }

  def register!(first_name)
    contact = @hub.contacts.create!(kind: "person", first_name: first_name, last_name: "Exemple", email: "#{first_name.downcase}@exemple.org")
    Recording.compose!(bucket: @activity, creator: @user, parent: @list, title: first_name,
                       recordable: Participant.new(contact: contact, status: "confirmed", source: "manual"))
  end

  def record_log!(rec, kind, at, class_session: nil, manual: false)
    AcademyEmailDelivery.create!(participant: rec.recordable, kind: kind, schedule_entry: class_session, sent_at: at, manual: manual)
  end

  def write!(subject = "Infos pratiques")
    perform_enqueued_jobs do
      Academio::TrainingMessages.compose!(project: @activity, author: @user, attributes: { subject: subject, body: "<p>Prends tes bottes.</p>", recipients_mode: "bcc" },
                                          participant_ids: [ @ada.recordable_id, @bruno.recordable_id ], cc_facilitators: false, files: [])
    end
  end

  def read(path = "/api/v1/my/academy/sessions/#{@list.id}/emails")
    get path
    assert_response :success
    JSON.parse(response.body)
  end

  test "the journal, newest first, says who, what, which seance and whether it was by hand" do
    e = read["academy_session_emails"]
    rows = e.dig("journal", "rows")
    assert_equal %w[payment_link reminder confirmation], rows.map { |r| r["kind"] }
    assert_equal [ "Bruno EXEMPLE", true, "30/09/2026 à 17:42" ], rows.first.values_at("name", "manual", "sent_at_label")
    assert_equal "/app/academy/sessions/#{@list.id}/registrations/#{@bruno.id}", rows.first["url"]
    assert_equal "Week-end 1", rows.second["class_session"]
    assert_equal AcademyEmailDelivery::KINDS, e.dig("journal", "kinds").map { |k| k["value"] }
    assert_equal [ @ada.id, @bruno.id ], e.dig("journal", "participants").map { |p| p["id"] }
    assert_equal "/app/academy/sessions/#{@list.id}/emails", e.dig("header", "tabs").find { |o| o["key"] == "emails" }["url"]
  end

  test "the matrix holds the last send per person and kind, on the whole journal" do
    m = read.dig("academy_session_emails", "matrix")
    col = ->(kind) { m["kinds"].index { |k| k["value"] == kind } }
    ada, bruno = m["rows"]
    assert_equal "01/08/2026 à 09:15", ada["cells"][col.("confirmation")]["label"]
    assert_nil ada["cells"][col.("payment_link")]
    assert_nil bruno["cells"][col.("confirmation")], "Bruno never got his confirmation: that is what one comes to see"
    assert bruno["cells"][col.("payment_link")]
  end

  test "what will leave comes from the job's rule, and a kind switched off says so" do
    @type.update!(email_settings: { "reminder" => "0" })
    travel_to Time.zone.local(2026, 9, 1, 10) do
      u = read.dig("academy_session_emails", "upcoming")
      assert_equal "Cursus", u.dig("type", "name")
      assert_nil u.dig("type", "url"), "no link to the type without the academio grant"
      reminder = u["settings"].find { |s| s["kind"] == "reminder" }
      assert_equal [ false, I18n.t("training.emails.disabled") ], reminder.values_at("enabled", "off")
      cells = u["sessions"].sole["cells"].index_by { |c| c["kind"] }
      assert_nil cells.dig("reminder", "date")
      assert_equal "2026-09-26", cells.dig("balance", "date")
      assert_equal "2026-10-05", cells.dig("feedback", "date")
    end
    travel_to Time.zone.local(2026, 12, 1, 10) do
      assert_empty read.dig("academy_session_emails", "upcoming", "sessions")
    end
  end

  test "written emails are listed; someone who registered after is offered the catch-up, through the API" do
    message = write!
    cleo = register!("Cleo")
    e = read["academy_session_emails"]
    assert e["can_write"]
    assert_equal [ [ "Infos pratiques", "sent", "/app/academy/sessions/#{@list.id}/messages/#{message.id}" ] ], e["messages"].map { |m| m.values_at("subject", "status", "url") }
    assert_match(/2 destinataires, en Cci/, e["messages"].first["meta"])
    assert_equal [ [ cleo.id, "Cleo EXEMPLE", 1 ] ], e["catch_ups"].map { |c| c.values_at("registration_id", "name", "count") }

    post "/api/v1/participants/#{cleo.id}/catch_up_messages", headers: ORIGIN, as: :json
    assert_response :success
    assert_equal 1, JSON.parse(response.body)["sent_count"]
    assert_empty read.dig("academy_session_emails", "catch_ups")
  end

  test "a catch-up that cannot leave says so in French, without the technical detail" do
    write!
    cleo = register!("Cleo")
    boom = ->(*_a, **_k) { raise IOError, "smtp.exemple.org:587 connection reset" }
    stub_singleton(Academio::TrainingMessages, :catch_up!, boom) do
      post "/api/v1/participants/#{cleo.id}/catch_up_messages", headers: ORIGIN, as: :json
    end
    assert_response :bad_gateway
    body = JSON.parse(response.body)["error"]
    assert_equal [ "send_failed", I18n.t("training_messages.catch_up.failed_generic") ], body.values_at("code", "message")
    assert_no_match(/smtp/, response.body)
  end

  test "one written email, as it left: headers, body, who got it, retry only when failed" do
    message = write!
    m = read("/api/v1/my/academy/sessions/#{@list.id}/messages/#{message.id}")["academy_session_message"]
    assert_equal "Infos pratiques", m["subject"]
    assert_includes m["body_html"], "Prends tes bottes."
    assert_equal I18n.t("training_messages.modes.bcc"), m["mode"]
    assert_equal [ "Ada EXEMPLE", "Bruno EXEMPLE" ], m["delivered"].map { |r| r["name"] }
    assert_not m["can_retry"]

    message.update!(status: "failed", error: "Le serveur a refusé l'envoi.")
    m = read("/api/v1/my/academy/sessions/#{@list.id}/messages/#{message.id}")["academy_session_message"]
    assert m["can_retry"]
    assert_equal "Le serveur a refusé l'envoi.", m["error"]
  end

  test "the compose form: live registrations checked, no address not checkable, documents, modes and who is copied" do
    @activity.update!(facilitator_ids: [ @hub.contacts.create!(kind: "person", first_name: "Fanny", last_name: "Formatrice", email: "fanny@exemple.org").id ])
    without = register!("Sans")
    without.recordable.contact.update!(email: nil)
    register!("Attente").recordable.update!(status: "waitlist")
    doc = Recording.compose!(bucket: @activity, creator: @user, title: "plan.pdf",
                             recordable: TrainingDocument.new(name: "Plan d'accès", uploaded_by: "team", uploaded_at: Time.current))
    doc.recordable.file.attach(io: StringIO.new("%PDF"), filename: "plan.pdf", content_type: "application/pdf")

    f = read("/api/v1/my/academy/sessions/#{@list.id}/messages/new")["academy_session_message_form"]
    assert_equal [ [ @ada.id, true ], [ @bruno.id, true ], [ without.id, false ] ], f["candidates"].map { |c| c.values_at("registration_id", "checked") }
    assert_nil f["candidates"].last["email"]
    assert_equal %w[bcc visible], f["modes"].map { |m| m["value"] }
    assert_equal [ "fanny@exemple.org" ], f["facilitators"].map { |c| c["email"] }
    assert_equal [ [ doc.id, "Plan d'accès" ] ], f["documents"].map { |d| d.values_at("id", "name") }
    assert_nil f["source"]
    assert_equal "/app/academy/sessions/#{@list.id}/messages/new", read.dig("academy_session_emails", "write_url")
  end

  test "starting from an email of another session: prefilled, and only its own files travel" do
    other = Project.create!(hub: @hub, name: "Session de printemps", kind: "academy", creator: @user, access: "invite_only", training_type: @type)
    other.project_memberships.create!(user: @user)
    other.install_tool!(kind: "participant_list", name: "Participants", creator: @user)
    contact = @hub.contacts.create!(kind: "person", first_name: "Dora", last_name: "Exemple", email: "dora@exemple.org")
    dora = Recording.compose!(bucket: other, creator: @user, title: "Dora", recordable: Participant.new(contact: contact, status: "confirmed", source: "manual"))
    source = perform_enqueued_jobs do
      Academio::TrainingMessages.compose!(project: other, author: @user, attributes: { subject: "Infos de l'an passé", body: "<p>Rendez-vous à la ferme.</p>", recipients_mode: "visible" },
                                          participant_ids: [ dora.recordable_id ], cc_facilitators: false,
                                          files: [ { io: StringIO.new("%PDF"), filename: "carte.pdf", content_type: "application/pdf" } ])
    end
    foreign = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("x"), filename: "ailleurs.pdf")

    f = read("/api/v1/my/academy/sessions/#{@list.id}/messages/new")["academy_session_message_form"]
    assert_equal [ source.id ], f["reusable"].map { |r| r["id"] }
    f = read("/api/v1/my/academy/sessions/#{@list.id}/messages/new?from=#{source.id}")["academy_session_message_form"]
    assert_equal [ "Infos de l'an passé", "visible" ], f["source"].values_at("subject", "recipients_mode")
    assert_includes f.dig("source", "body_html"), "Rendez-vous à la ferme."
    assert_equal [ "carte.pdf" ], f.dig("source", "files").map { |x| x["name"] }
    assert_empty f["reusable"], "the source is not offered twice"

    blob_id = f.dig("source", "files", 0, "id")
    assert_enqueued_jobs 1, only: TrainingMessageDeliveryJob do
      post "/api/v1/participant_lists/#{@list.id}/messages", headers: ORIGIN, as: :json,
           params: { subject: "Infos pratiques", body: "<p>Rendez-vous à la ferme.</p>", participant_ids: [ @ada.id ],
                     source_message_id: source.id, carried_file_ids: [ blob_id, foreign.id ] }
    end
    assert_response :created
    message = TrainingMessage.find(JSON.parse(response.body).dig("message", "id"))
    assert_equal [ "carte.pdf" ], message.files.map { |x| x.filename.to_s }
    assert_equal source.id, message.source_message_id
    assert_equal [ "ada@exemple.org" ], message.recipients.reject(&:excluded).map(&:email)
  end

  test "a file joins only if I uploaded it for this hub: a signed_id read elsewhere is refused, nothing sent" do
    at_me = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("%PDF"), filename: "plan.pdf",
                                                   metadata: { "api_upload" => { "user_id" => @user.id, "hub_id" => @hub.id } })
    seen_elsewhere = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("secret"), filename: "facture.pdf")
    has_others = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("x"), filename: "autrui.pdf",
                                                      metadata: { "api_upload" => { "user_id" => users(:one).id, "hub_id" => @hub.id } })
    other_hub = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("x"), filename: "ailleurs.pdf",
                                                       metadata: { "api_upload" => { "user_id" => @user.id, "hub_id" => hubs(:catalunya).id } })
    body = { subject: "Infos", body: "<p>Bottes.</p>", participant_ids: [ @ada.id ] }

    [ seen_elsewhere, has_others, other_hub ].each do |blob|
      assert_no_enqueued_jobs only: TrainingMessageDeliveryJob do
        post "/api/v1/participant_lists/#{@list.id}/messages", headers: ORIGIN, as: :json, params: body.merge(files: [ at_me.signed_id, blob.signed_id ])
      end
      assert_response :unprocessable_content
      assert_equal "invalid_signed_id", JSON.parse(response.body).dig("error", "code"), blob.filename.to_s
    end
    assert_equal 0, @activity.training_messages.count

    post "/api/v1/participant_lists/#{@list.id}/messages", headers: ORIGIN, as: :json, params: body.merge(files: [ at_me.signed_id ])
    assert_response :created
    assert_equal [ "plan.pdf" ], @activity.training_messages.sole.files.map { |f| f.filename.to_s }
  end

  test "retrying twice enqueues one send; the second is told there is nothing to retry" do
    message = write!
    message.update!(status: "failed", error: "Refusé.")
    assert_enqueued_jobs 1, only: TrainingMessageDeliveryJob do
      post "/api/v1/participant_lists/#{@list.id}/messages/#{message.id}/retry", headers: ORIGIN
      assert_response :success
      post "/api/v1/participant_lists/#{@list.id}/messages/#{message.id}/retry", headers: ORIGIN
      assert_response :unprocessable_content
      assert_equal "not_failed", JSON.parse(response.body).dig("error", "code")
    end
    assert_equal [ "sending", nil ], message.reload.values_at(:status, :error)
  end

  test "the form and the send are for who writes in the session; a Bearer token sends nothing" do
    write!
    message = @activity.training_messages.last
    message.update!(status: "failed")
    cleo = register!("Cleo")
    token = ApiToken.create!(user: @user, hub: @hub, name: "script", scopes: %w[projecto])
    bearer = { "Authorization" => "Bearer #{token.raw_token}" }
    [ [ "/api/v1/participant_lists/#{@list.id}/messages", { subject: "Non", body: "<p>Non</p>" } ],
      [ "/api/v1/participant_lists/#{@list.id}/messages/#{message.id}/retry", {} ],
      [ "/api/v1/participants/#{cleo.id}/catch_up_messages", {} ] ].each do |path, params|
      post path, params: params, headers: bearer
      assert_response :forbidden
      assert_equal "screen_only", JSON.parse(response.body).dig("error", "code"), path
    end
    assert_equal 1, @activity.training_messages.count
    assert message.reload.failed?

    # Qui ne fait que lire la session n'a pas de formulaire.
    activity = @activity
    stub_singleton(Project, :accessible_to, ->(*_a, **_k) { Project.none }) do
      stub_singleton(Project, :readable_in_hub, ->(*_a, **_k) { Project.where(id: activity.id) }) do
        get "/api/v1/my/academy/sessions/#{@list.id}/messages/new"
        assert_response :forbidden
        assert_equal "read_only_project", JSON.parse(response.body).dig("error", "code")
      end
    end
  end

  test "outside the project, a message of another session, or another hub: 404" do
    other = Project.create!(hub: @hub, name: "Autre", kind: "academy", creator: @user, access: "invite_only")
    other.project_memberships.create!(user: @user)
    other_list = other.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    message = write!
    get "/api/v1/my/academy/sessions/#{other_list.id}/messages/#{message.id}"
    assert_response :not_found

    outsider = User.create!(email_address: "outsider@exemple.org", password: "secret-password-123", first_name: "Hors", last_name: "Projet")
    @hub.memberships.create!(user: outsider, role: "member")
    sign_in_as outsider
    post switch_hub_path(@hub)
    get "/api/v1/my/academy/sessions/#{@list.id}/emails"
    assert_response :not_found
    get "/api/v1/my/academy/sessions/#{@list.id}/messages/#{message.id}"
    assert_response :not_found
    get "/api/v1/my/academy/sessions/#{@list.id}/messages/new"
    assert_response :not_found

    sign_in_as users(:one)
    post switch_hub_path(@hub)

    far = Current.set(user: users(:one), hub: hubs(:catalunya)) do
      p = Project.create!(hub: hubs(:catalunya), name: "Ailleurs", kind: "academy", creator: users(:one))
      p.install_tool!(kind: "participant_list", name: "Participants", creator: users(:one)).root_recording
    end
    get "/api/v1/my/academy/sessions/#{far.id}/emails"
    assert_response :not_found
  end
end
