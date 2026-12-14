require "test_helper"

# v2, Semisto Experience dans l'Espace Membre (GET /api/v1/my/experience,
# /my/experience/:id, POST /my/experience/:id/email), jumeau de
# `MySemisto::ExperienceController` (dont `MySemistoExperienceTest` garde la
# vue). Ce que ce banc gèle : mes activités retenues et mes propositions, les
# NOMS de mes inscrit·es (jamais leurs coordonnées), la rentabilité puis le
# décompte, les avis anonymes, l'e-mail groupé et ses refus. Personnes fictives.
class ApiMyExperienceTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  setup do
    travel_to Time.zone.local(2026, 10, 8, 10)
    MySemisto::CarpoolingParticipants::Cadence.backend = ActiveSupport::Cache::MemoryStore.new
    @user = users(:one)
    @member = @user.member
    @hub = hubs(:wallonie)
    type = @hub.training_types.create!(name: "Semisto Experience", experience: true)
    @slot = @hub.experience_slots.create!(training_type: type, date: Date.new(2027, 3, 13), start_time: "09:30", end_time: "15:30")
    contact = @hub.contacts.create!(kind: "person", first_name: "Julien", last_name: "Greffeur", email: @member.email)
    @trainer = ExperienceTrainer.for_contact!(hub: @hub, contact: contact)
    @agreement = @hub.experience_agreements.create!(body: "Art.")
    @proposal = propose(@slot, "Greffer ses fruitiers")
    @activity = @proposal.select!(by: @user)
    sign_in_as @user
  end

  teardown do
    MySemisto::CarpoolingParticipants::Cadence.backend = nil
    travel_back
  end

  def body = JSON.parse(response.body)

  def propose(slot, title, trainer: @trainer)
    proposal = @hub.experience_proposals.new(experience_slot: slot, experience_trainer: trainer, title: title, summary: "Une journée.",
                                             min_participants: 3, max_participants: 12, price_euros: "60",
                                             billing_name: "Julien", billing_number: "BE01")
    proposal.accept_agreement!(@agreement)
    proposal.save!
    proposal
  end

  def enroll(first_name, email, status: "registered")
    list = @activity.participant_list_root(creator: @user)
    contact = @hub.contacts.create!(kind: "person", first_name: first_name, last_name: "Inscrite", email: email, phone: "+32470000000")
    Recording.compose!(bucket: @activity, creator: @user, parent: list,
                       recordable: Participant.new(contact: contact, status: status), title: contact.display_name)
  end

  test "l'espace : mes activités retenues, mes propositions en examen, mon lien de proposition" do
    other_slot = @hub.experience_slots.create!(training_type: @slot.training_type, date: Date.new(2027, 4, 10), start_time: "09:30", end_time: "15:30")
    pending = propose(other_slot, "Tailler en été")
    pending.update_columns(status: "submitted")

    get "/api/v1/my/experience"
    assert_response :success
    e = body["experience"]
    assert_equal [ "upcoming" ], e["sections"].map { _1["key"] }
    carte = e["sections"][0]["sessions"].sole
    assert_equal [ @activity.id, "Greffer ses fruitiers", "/app/member/experience/#{@activity.id}" ], carte.values_at("id", "name", "href")
    assert_equal "Samedi 13 mars 2027, 09:30 – 15:30", carte["date"]
    assert_match(/0 inscrit · minimum 3, maximum 12/, carte["registered"])
    assert_nil carte["cancelled"]
    assert_equal [ "Tailler en été" ], e["pending"].map { _1["title"] }
    assert_nil e["empty"]
    assert_equal "http://example.com/experience/#{@trainer.token}", e["propose"].sole["href"]
  end

  test "la session : les noms des inscrit·es, jamais leurs coordonnées, la jauge et la rentabilité" do
    enroll("Lou", "lou@exemple.org")
    enroll("Max", "max@exemple.org", status: "cancelled")
    get "/api/v1/my/experience/#{@activity.id}"
    assert_response :success
    s = body["experience_session"]
    assert_equal 1, s.dig("registrants", "people").size
    assert_match(/Lou/, s.dig("registrants", "people", 0, "name"))
    assert_match "/app/member/experience/#{@activity.id}/messages/", s.dig("registrants", "people", 0, "href")
    assert_no_match "lou@exemple.org", response.body
    assert_no_match "+32470000000", response.body
    assert_match(/Encore 2 inscriptions/, s.dig("registrants", "below_min"))
    assert_equal "/app/member/trainer/#{@activity.id}", s.dig("documents", "href")
    assert_equal %w[now min max], s.dig("profitability", "rows").map { _1["key"] }
    assert_nil s["statement"]
    assert_nil s["feedbacks"]
    assert s.dig("email", "can_send")
    assert_equal "Envoyer à 1 inscrit", s.dig("email", "send_label")
  end

  test "le jour venu, le décompte remplace la rentabilité" do
    travel_to Time.zone.local(2027, 3, 13, 18)
    get "/api/v1/my/experience/#{@activity.id}"
    s = body["experience_session"]
    assert_nil s["profitability"]
    assert_equal "Mon décompte", s.dig("statement", "title")
    assert_match(/Aucune répartition/, s.dig("statement", "no_rule"))

    @hub.experience_share_rules.create!(effective_from: Date.new(2027, 1, 1), trainer_percent: 50, pole_percent: 30, project_percent: 20)
    get "/api/v1/my/experience/#{@activity.id}"
    st = body.dig("experience_session", "statement")
    assert_nil st["no_rule"]
    assert_equal %w[revenue reimbursed net trainer pole project invoice], st["figures"].map { _1["key"] }
    assert_equal "Part du ou de la formateur·rice (50 %)", st["figures"][3]["label"]
    assert_equal "invoice", st.dig("invoice", "key")
    assert_equal "Au nom de Julien, BE01.", st.dig("invoice", "lines", 0)
  end

  test "l'e-mail groupé part à chaque inscrit·e par son relais, avec copie ; l'historique le montre" do
    enroll("Lou", "lou@exemple.org")
    enroll("Zoé", "zoe@exemple.org", status: "confirmed")
    enroll("Wait", "wait@exemple.org", status: "waitlist")

    assert_enqueued_emails 3 do
      post "/api/v1/my/experience/#{@activity.id}/email", headers: { "Origin" => "http://www.example.com" }, as: :json,
           params: { subject: "Infos pratiques", body: "Prévoyez des bottes." }
    end
    assert_response :created
    assert_equal "Email envoyé aux 2 inscrits, avec copie à formations@semisto.org.", body["notice"]
    assert_equal [ "Infos pratiques" ], body.dig("experience_session", "email", "history").map { _1["subject"] }
    assert_equal 2, @activity.experience_broadcasts.last.recipients_count

    # L'objet est un en-tête : les retours à la ligne ne passent pas.
    post "/api/v1/my/experience/#{@activity.id}/email", headers: { "Origin" => "http://www.example.com" }, as: :json,
         params: { subject: "Infos\r\nBcc: autre@exemple.org\n  pratiques", body: "Bottes." }
    assert_response :created
    assert_equal "Infos Bcc: autre@exemple.org pratiques", @activity.experience_broadcasts.order(:id).last.subject
  end

  test "sans inscrit·e rien ne part ; sans objet, refusé avec le champ ; un jeton ne peut pas écrire" do
    origin = { "Origin" => "http://www.example.com" }
    assert_no_enqueued_emails do
      post "/api/v1/my/experience/#{@activity.id}/email", headers: origin, as: :json, params: { subject: "Bonjour", body: "Test" }
    end
    assert_response :unprocessable_content
    assert_equal "nobody", body.dig("error", "code")

    enroll("Lou", "lou@exemple.org")
    assert_no_enqueued_emails do
      post "/api/v1/my/experience/#{@activity.id}/email", headers: origin, as: :json, params: { subject: "", body: "Test" }
    end
    assert_response :unprocessable_content
    assert_equal "invalid_email", body.dig("error", "code")
    assert_includes body.dig("error", "fields"), "subject"

    token = ApiToken.create!(user: @user, hub: @hub, name: "outil", scopes: %w[projecto])
    get "/api/v1/my/experience/#{@activity.id}", headers: { "Authorization" => "Bearer #{token.raw_token}" }
    assert_response :success
    post "/api/v1/my/experience/#{@activity.id}/email", headers: { "Authorization" => "Bearer #{token.raw_token}" }, as: :json,
         params: { subject: "x", body: "y" }
    assert_response :forbidden
    assert_equal "screen_only", body.dig("error", "code")
  end

  test "la cadence de la v1 : 10 e-mails par heure" do
    enroll("Lou", "lou@exemple.org")
    10.times do
      post "/api/v1/my/experience/#{@activity.id}/email", headers: { "Origin" => "http://www.example.com" }, as: :json, params: { subject: "S", body: "B" }
      assert_response :created
    end
    post "/api/v1/my/experience/#{@activity.id}/email", headers: { "Origin" => "http://www.example.com" }, as: :json, params: { subject: "S", body: "B" }
    assert_response :too_many_requests
    assert_equal "Trop d'emails envoyés en une heure : réessaie plus tard.", body.dig("error", "message")
  end

  test "le fil relais : les messages dans les deux sens, sans aucune adresse ; écrire part par le relais" do
    enroll("Lou", "lou@exemple.org")
    get "/api/v1/my/experience/#{@activity.id}"
    relay_id = body.dig("experience_session", "registrants", "people", 0, "relay_id")
    relay = ExperienceRelay.find(relay_id)
    relay.experience_messages.create!(hub: @hub, direction: "to_trainer", subject: "Question", body: "Faut-il des gants ?", attachments_count: 1)

    get "/api/v1/my/experience/#{@activity.id}/messages/#{relay_id}"
    assert_response :success
    c = body["experience_conversation"]
    assert_match(/Lou/, c["title"])
    assert_equal "/app/member/experience/#{@activity.id}", c.dig("back", "href")
    m = c["messages"].sole
    assert_equal [ "to_trainer", "Question", "Faut-il des gants ?" ], m.values_at("direction", "subject", "body")
    assert_match(/Lou/, m["author"])
    assert_equal "1 pièce jointe transmise par email", m["attachments"]
    assert_nil c.dig("form", "no_email")
    assert_no_match "lou@exemple.org", response.body
    assert_no_match relay.address, response.body

    assert_enqueued_emails 1 do
      post "/api/v1/my/experience/#{@activity.id}/messages/#{relay_id}", headers: { "Origin" => "http://www.example.com" }, as: :json,
           params: { subject: "", body: "Oui, des gants." }
    end
    assert_response :created
    assert_match(/Message envoyé à Lou/, body["notice"])
    assert_equal [ "to_trainer", "to_participant" ], body.dig("experience_conversation", "messages").map { _1["direction"] }
    assert_equal "Toi", body.dig("experience_conversation", "messages", 1, "author")

    post "/api/v1/my/experience/#{@activity.id}/messages/#{relay_id}", headers: { "Origin" => "http://www.example.com" }, as: :json,
         params: { subject: "Gants\r\nBcc: autre@exemple.org", body: "Bis." }
    assert_equal "Gants Bcc: autre@exemple.org", relay.experience_messages.order(:id).last.subject

    post "/api/v1/my/experience/#{@activity.id}/messages/#{relay_id}", headers: { "Origin" => "http://www.example.com" }, as: :json, params: { body: " " }
    assert_response :unprocessable_content
    assert_equal "invalid_message", body.dig("error", "code")
    assert_includes body.dig("error", "fields"), "body"
  end

  test "le fil : un inscrit sans e-mail, un relais d'une autre activité, un jeton" do
    sans = enroll("Sam", nil)
    get "/api/v1/my/experience/#{@activity.id}"
    relay_id = body.dig("experience_session", "registrants", "people", 0, "relay_id")
    get "/api/v1/my/experience/#{@activity.id}/messages/#{relay_id}"
    assert_match(/pas d'adresse email/, body.dig("experience_conversation", "form", "no_email"))
    assert_no_enqueued_emails do
      post "/api/v1/my/experience/#{@activity.id}/messages/#{relay_id}", headers: { "Origin" => "http://www.example.com" }, as: :json, params: { body: "Bonjour" }
    end
    assert_equal "no_email", body.dig("error", "code")

    get "/api/v1/my/experience/#{@activity.id}/messages/#{relay_id + 1000}"
    assert_response :not_found
    token = ApiToken.create!(user: @user, hub: @hub, name: "outil", scopes: %w[projecto])
    post "/api/v1/my/experience/#{@activity.id}/messages/#{relay_id}", headers: { "Authorization" => "Bearer #{token.raw_token}" }, as: :json, params: { body: "x" }
    assert_equal "screen_only", body.dig("error", "code")

    # Un inscrit qui se désiste ferme son fil.
    sans.recordable.update!(status: "cancelled")
    get "/api/v1/my/experience/#{@activity.id}/messages/#{relay_id}"
    assert_response :not_found
  end

  test "les présences : une colonne par séance, ouverte le jour venu ; enregistrer réécrit les séances ouvertes seulement" do
    lou = enroll("Lou", "lou@exemple.org").recordable
    zoe = enroll("Zoé", "zoe@exemple.org").recordable
    entry = Recording.active.find_by!(recordable_type: "ScheduleEntry", bucket_id: @activity.id).recordable
    url = "/api/v1/my/experience/#{@activity.id}/attendance"
    origin = { "Origin" => "http://www.example.com" }

    get url
    assert_response :success
    a = body["experience_attendance"]
    assert_equal "/app/member/experience/#{@activity.id}", a.dig("back", "href")
    assert_equal [ [ entry.id, false ] ], a["entries"].map { _1.values_at("id", "open") }
    assert_equal [ "Lou Inscrite", "Zoé Inscrite" ], a["participants"].map { _1["name"] }
    assert_match(/à partir du jour/, a["not_yet"])
    assert_nil a["count"]
    assert_no_match "lou@exemple.org", response.body
    # Avant le jour, rien ne s'écrit.
    put url, headers: origin, as: :json, params: { present: [ "#{entry.id}-#{lou.id}" ] }
    assert_response :success
    assert_not Attendance.exists?(schedule_entry: entry)

    travel_to entry.starts_at + 1.hour
    put url, headers: origin, as: :json, params: { present: [ "#{entry.id}-#{lou.id}", "#{entry.id + 99}-#{zoe.id}" ] }
    assert_response :success
    assert_equal "Présences enregistrées.", body["notice"]
    a = body["experience_attendance"]
    assert a.dig("entries", 0, "open")
    assert_nil a["not_yet"]
    assert_equal [ [ entry.id ], [] ], a["participants"].map { _1["present"] }
    assert_equal "1 présence cochée sur 2.", a["count"]
    assert Attendance.find_by(schedule_entry: entry, participant: lou).present
    assert_not Attendance.find_by(schedule_entry: entry, participant: zoe).present

    put url, headers: origin, as: :json, params: { present: [ "#{entry.id}-#{lou.id}", "#{entry.id}-#{zoe.id}" ] }
    assert_equal "2 présences cochées sur 2.", body.dig("experience_attendance", "count")
    put url, headers: origin, as: :json, params: { present: [] }
    assert_equal [ [], [] ], body.dig("experience_attendance", "participants").map { _1["present"] }
  end

  test "en prise d'identité, les présences se lisent mais ne se cochent pas au nom du formateur" do
    lou = enroll("Lou", "lou@exemple.org").recordable
    entry = Recording.active.find_by!(recordable_type: "ScheduleEntry", bucket_id: @activity.id).recordable
    travel_to entry.starts_at + 1.hour
    admin = User.create!(email_address: "admin.exemple@exemple.org", password: "password")
    admin.update!(superadmin: true)
    Membership.create!(user: admin, hub: @hub, role: "member")
    sign_in_as admin
    post switch_hub_path(@hub)
    post network_impersonations_path, params: { user_id: @user.id, hub_id: @hub.id }

    get "/api/v1/my/experience/#{@activity.id}/attendance"
    assert_response :success
    put "/api/v1/my/experience/#{@activity.id}/attendance", headers: { "Origin" => "http://www.example.com" }, as: :json,
        params: { present: [ "#{entry.id}-#{lou.id}" ] }
    assert_response :forbidden
    assert_equal [ "impersonation_refused", I18n.t("my_semisto.experience.impersonation_refused") ], body["error"].values_at("code", "message")
    assert_not Attendance.exists?(schedule_entry: entry)
  end

  # Réservé comme le fait l'écran : pour MOI, dans mon hub courant (`POST /direct_uploads` sans X-Hub-Id).
  def televerser(nom = "ticket.pdf", octets = "%PDF-1.4 fictif", type = "application/pdf")
    get "/api/v1/me"
    hub = Hub.find(body.dig("me", "current_hub", "id"))
    blob = ApiDirectUpload.reserve!(user: @user, hub: hub, filename: nom, byte_size: octets.bytesize,
                                    checksum: OpenSSL::Digest::MD5.base64digest(octets), content_type: type)
    blob.upload(StringIO.new(octets))
    blob.signed_id
  end

  test "les frais : un frais prévu, un frais non prévu qui prévient la coordination, et les refus nommés" do
    @proposal.planned_costs = [ { label: "Porte-greffes", amount_euros: "40" } ]
    @proposal.save!(validate: false)
    url = "/api/v1/my/experience/#{@activity.id}/expenses"
    origin = { "Origin" => "http://www.example.com" }

    get url
    assert_response :success
    f = body["experience_expenses"]
    assert_equal "/app/member/experience/#{@activity.id}", f.dig("back", "href")
    assert_equal [], f["items"]
    assert_equal [ "0", "unplanned" ], f.dig("form", "options").map { _1["value"] }
    assert_match(/Porte-greffes/, f.dig("form", "options", 0, "label"))
    assert_equal "2027-03-13", f.dig("form", "date_default")

    assert_no_enqueued_emails do
      post url, headers: origin, as: :json, params: { planned_cost: "0", name: "", supplier: "Pépinière X", invoice_date: "2026-10-05",
                                                      amount: "38,50", document: televerser }
    end
    assert_response :created
    assert_match(/Frais encodé/, body["notice"])
    expense = Expense.last
    assert_equal [ "Porte-greffes", 3850, "processing", "reimbursement" ], [ expense.name, expense.total_incl_vat_cents, expense.status, expense.payment_type ]
    assert_equal @trainer.contact, expense.beneficiary_contact
    assert expense.documents.attached?
    item = body.dig("experience_expenses", "items").sole
    assert_equal [ "Porte-greffes", nil, true ], item.values_at("name", "unplanned", "can_destroy")
    assert_match(/Pépinière X · 5 octobre 2026 · en traitement/, item["meta"])

    assert_enqueued_emails 1 do
      post url, headers: origin, as: :json, params: { planned_cost: "unplanned", name: "Ficelle", amount: "6", document: televerser("ficelle.jpg", "\xFF\xD8\xFF\xE0\x00\x10JFIF".b, "image/jpeg") }
    end
    assert Expense.last.experience_unplanned?
    assert_equal "non prévu", body.dig("experience_expenses", "items", 1, "unplanned")

    assert_no_difference -> { Expense.count } do
      post url, headers: origin, as: :json, params: { planned_cost: "", amount: "" }
    end
    assert_response :unprocessable_content
    assert_equal [ "invalid_expense", %w[planned_cost amount document] ], [ body.dig("error", "code"), body.dig("error", "fields") ]
    # Un justificatif qui n'est ni une image ni un PDF, ou déjà attaché ailleurs : refusé.
    post url, headers: origin, as: :json, params: { planned_cost: "0", amount: "5", document: televerser("note.txt", "texte", "text/plain") }
    assert_equal %w[document], body.dig("error", "fields")
    # Un HTML déclaré image/png n'en est pas une : on relit les octets, pas le type annoncé.
    post url, headers: origin, as: :json, params: { planned_cost: "0", amount: "5", document: televerser("faux.png", "<html><script>alert(1)</script></html>", "image/png") }
    assert_equal %w[document], body.dig("error", "fields")
    post url, headers: origin, as: :json, params: { planned_cost: "0", amount: "5", document: expense.documents.first.blob.signed_id }
    assert_equal %w[document], body.dig("error", "fields")
    # Les garde-fous d'un geste d'argent : un montant hors de proportion, une date hors de propos.
    assert_no_difference -> { Expense.count } do
      post url, headers: origin, as: :json, params: { planned_cost: "0", amount: "100 000,01", document: televerser }
      assert_equal [ "invalid_expense", %w[amount] ], [ body.dig("error", "code"), body.dig("error", "fields") ]
      assert_match(/100 000 €/, body.dig("error", "message"))
      [ "1999-12-31", (Date.current + 366).iso8601, "2026-02-30", "demain" ].each do |date|
        post url, headers: origin, as: :json, params: { planned_cost: "0", amount: "5", invoice_date: date, document: televerser }
        assert_equal %w[invoice_date], body.dig("error", "fields"), date
      end
    end
    post url, headers: origin, as: :json, params: { planned_cost: "0", amount: "100 000", invoice_date: (Date.current + 300).iso8601, document: televerser }
    assert_response :created

    # Un geste d'argent est un geste de l'écran : un jeton reçoit 403 screen_only, à l'encodage comme au retrait.
    token = ApiToken.create!(user: @user, hub: @hub, name: "outil", scopes: %w[projecto])
    bearer = { "Authorization" => "Bearer #{token.raw_token}" }
    assert_no_difference -> { Expense.count } do
      post url, headers: bearer, as: :json, params: { planned_cost: "0", amount: "5", document: televerser }
      assert_response :forbidden
      assert_equal "screen_only", body.dig("error", "code")
      delete "#{url}/#{expense.id}", headers: bearer
      assert_response :forbidden
      assert_equal "screen_only", body.dig("error", "code")
    end
  end

  # Une session peut vivre dans un hub dont le formateur n'est pas membre (il y est
  # invité par son contact, tous hubs) : le justificatif se réserve dans MON hub
  # courant (le seul que `/direct_uploads` et `X-Hub-Id` m'ouvrent) et s'attache
  # au frais, qui naît dans le hub de la session.
  test "les frais d'une session dans un autre hub, dont je ne suis pas membre" do
    autre = Hub.create!(name: "Les 4 Sources", slug: "quatre-sources")
    autre.structures.create!(name: "Les 4 Sources ASBL", default: true)
    assert_not @user.memberships.exists?(hub: autre)
    type = autre.training_types.create!(name: "Semisto Experience", experience: true)
    slot = autre.experience_slots.create!(training_type: type, date: Date.new(2027, 4, 10), start_time: "09:30", end_time: "15:30")
    contact = autre.contacts.create!(kind: "person", first_name: "Julien", last_name: "Greffeur", email: @member.email)
    trainer = ExperienceTrainer.for_contact!(hub: autre, contact: contact)
    agreement = autre.experience_agreements.create!(body: "Art.")
    proposal = autre.experience_proposals.new(experience_slot: slot, experience_trainer: trainer, title: "Les haies", summary: "Une journée.",
                                              min_participants: 3, max_participants: 12, price_euros: "60", billing_name: "Julien", billing_number: "BE01",
                                              planned_costs: [ { label: "Plants", amount_euros: "30" } ])
    proposal.accept_agreement!(agreement)
    proposal.save!
    activity = proposal.select!(by: @user)
    url = "/api/v1/my/experience/#{activity.id}/expenses"
    origin = { "Origin" => "http://www.example.com" }

    # Ce hub ne m'est pas ouvert par X-Hub-Id : l'écran n'y réserve rien.
    post "/api/v1/direct_uploads", headers: origin.merge("X-Hub-Id" => autre.id.to_s), as: :json,
         params: { filename: "t.pdf", byte_size: 4, checksum: OpenSSL::Digest::MD5.base64digest("%PDF"), content_type: "application/pdf" }
    assert_equal "hub_required", body.dig("error", "code")

    post url, headers: origin, as: :json, params: { planned_cost: "0", amount: "12", document: televerser }
    assert_response :created, response.body
    expense = Expense.last
    assert_equal [ autre, activity, "Plants" ], [ expense.hub, expense.project, expense.name ]
    assert expense.documents.attached?
  end

  test "retirer un frais : tant qu'il est en traitement ; un frais traité est verrouillé ; en prise d'identité, refusé" do
    @proposal.planned_costs = [ { label: "Porte-greffes", amount_euros: "40" } ]
    @proposal.save!(validate: false)
    url = "/api/v1/my/experience/#{@activity.id}/expenses"
    origin = { "Origin" => "http://www.example.com" }
    post url, headers: origin, as: :json, params: { planned_cost: "0", amount: "10", document: televerser }
    first = Expense.last
    post url, headers: origin, as: :json, params: { planned_cost: "0", amount: "12", document: televerser }
    second = Expense.last

    delete "#{url}/#{first.id}", headers: origin
    assert_response :success
    assert_equal "Frais retiré.", body["notice"]
    assert_not Expense.exists?(first.id)
    assert_equal [ second.id ], body.dig("experience_expenses", "items").map { _1["id"] }

    second.update!(status: "paid")
    delete "#{url}/#{second.id}", headers: origin
    assert_response :unprocessable_content
    assert_equal "locked", body.dig("error", "code")
    assert_equal false, (get(url) && body.dig("experience_expenses", "items", 0, "can_destroy"))

    # Un frais qui n'est pas le mien pour cette activité : introuvable.
    other = Expense.build_experience(proposal: @proposal, attributes: { name: "Autre", supplier: "", amount_excl_vat_euros: "3" }, unplanned: true)
    other.experience_trainer = nil
    other.save!(validate: false)
    delete "#{url}/#{other.id}", headers: origin
    assert_response :not_found

    second.update!(status: "processing")
    admin = User.create!(email_address: "admin.exemple@exemple.org", password: "password")
    admin.update!(superadmin: true)
    Membership.create!(user: admin, hub: @hub, role: "member")
    sign_in_as admin
    post switch_hub_path(@hub)
    post network_impersonations_path, params: { user_id: @user.id, hub_id: @hub.id }
    delete "#{url}/#{second.id}", headers: origin
    assert_equal "impersonation_refused", body.dig("error", "code")
    post url, headers: origin, as: :json, params: { planned_cost: "0", amount: "1", document: "x" }
    assert_equal "impersonation_refused", body.dig("error", "code")
    assert Expense.exists?(second.id)
  end

  test "pas formateur : 404 not_a_trainer ; la session d'un autre formateur : 404" do
    other_contact = @hub.contacts.create!(kind: "person", first_name: "Anne", email: "anne@exemple.org")
    other_trainer = ExperienceTrainer.for_contact!(hub: @hub, contact: other_contact)
    other_slot = @hub.experience_slots.create!(training_type: @slot.training_type, date: Date.new(2027, 5, 8), start_time: "09:30", end_time: "15:30")
    other = propose(other_slot, "Les haies", trainer: other_trainer).select!(by: @user)
    get "/api/v1/my/experience/#{other.id}"
    assert_response :not_found
    post "/api/v1/my/experience/#{other.id}/email", headers: { "Origin" => "http://www.example.com" }, as: :json, params: { subject: "x", body: "y" }
    assert_response :not_found
    put "/api/v1/my/experience/#{other.id}/attendance", headers: { "Origin" => "http://www.example.com" }, as: :json, params: { present: [] }
    assert_response :not_found

    @trainer.contact.update_columns(email: "autre@exemple.org", member_id: nil)
    get "/api/v1/my/experience"
    assert_response :not_found
    assert_equal "not_a_trainer", body.dig("error", "code")
  end
end
