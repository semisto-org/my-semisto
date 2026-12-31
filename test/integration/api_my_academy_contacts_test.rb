require "test_helper"

# v2 : la fiche d'un contact vue depuis l'Academy (`/api/v1/my/academy/contacts/…`),
# pour les écrans React `/app/academy/contacts/…`. Jumeau de
# `Academio::ContactsController` (show, new, create, edit, update, comment) : la même garde
# (le grant `academio` dans le hub courant), le même périmètre (annuaire,
# participant·es, formateur·rices), les mêmes champs, et rien d'un autre hub.
class ApiMyAcademyContactsTest < ActionDispatch::IntegrationTest
  SAME_ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @me = users(:one)
    InterfaceGrant.find_or_create_by!(user: @me, hub: @hub, interface: "academio") { |g| g.granted_by = @me }
    sign_in_as @me
    post switch_hub_path(@hub)

    @academy = @hub.tags.find_or_create_by!(name: "academy")
    @lea = @hub.contacts.create!(kind: "person", first_name: "Léa", last_name: "Exemple", email: "lea@exemple.org", phone: "0470 00 00 00",
                                 region: "Namur", street: "Rue des Tilleuls 1", notes: "<div>Préfère le <strong>matin</strong></div>")
    @christophe = @hub.contacts.create!(kind: "person", first_name: "Christophe", last_name: "Exemple")
    @outside = @hub.contacts.create!(kind: "person", first_name: "Hors", last_name: "Academy", email: "hors@exemple.org")

    @focus = session!("Focus forêt comestible", starts_on: 20.days.from_now.to_date)
    @former = session!("Taille d'hiver", starts_on: 200.days.ago.to_date)
    @former.update!(status: "archived")
  end

  def session!(name, starts_on:, member: true)
    project = Project.create!(hub: @hub, name: name, kind: "academy", creator: @me, starts_on: starts_on, ends_on: starts_on, access: "invite_only")
    project.project_memberships.create!(user: @me) if member
    project.participant_list_root(creator: @me)
    project
  end

  # Une session que seules ses SÉANCES datent : la fiche n'a ni `starts_on` ni `ends_on`
  # (le formulaire ne les remplit plus). Les dates viennent du calendrier du projet.
  def session_by_class_sessions!(name, du, to, member: true)
    project = Project.create!(hub: @hub, name: name, kind: "academy", academy_status: "planned", registration_mode: "closed",
                             creator: @me, access: "invite_only")
    project.project_memberships.create!(user: @me) if member
    project.participant_list_root(creator: @me)
    calendar = project.install_tool!(kind: "schedule", name: "Calendrier", creator: @me).root_recording
    Recording.compose!(bucket: project, creator: @me, parent: calendar,
                       recordable: ScheduleEntry.new(starts_at: du.in_time_zone.change(hour: 9), ends_at: to.in_time_zone.change(hour: 17)),
                       title: "Séance")
    project
  end

  def register!(project, contact, status: "registered", price: nil)
    root = project.training_root
    category = price && Recording.compose!(bucket: project, creator: @me, parent: root,
                                           recordable: ParticipantCategory.new(label: "Adulte", price_cents: price)).recordable
    Recording.compose!(bucket: project, creator: @me, parent: root,
                       recordable: Participant.new(contact: contact, participant_category: category, status: status, source: "manual"),
                       title: contact.display_name)
  end

  def record_sheet(contact)
    get "/api/v1/my/academy/contacts/#{contact.id}"
    assert_response :success
    JSON.parse(response.body).fetch("academy_contact")
  end

  test "la fiche : identité et coordonnées de la v1, sans l'adresse de facturation" do
    @lea.tags = [ @academy, @hub.tags.find_or_create_by!(name: "Botanique") ]
    org = @hub.contacts.create!(kind: "organisation", organisation_name: "Ferme Exemple")
    org_academy = @hub.contacts.create!(kind: "organisation", organisation_name: "Asbl Exemple")
    org_academy.tags = [ @academy ]
    @lea.linked_organisations = [ org, org_academy ]

    f = record_sheet(@lea)
    c = f["contact"]
    assert_equal "Léa EXEMPLE", c["name"]
    assert_equal "LE", c["initials"]
    refute c["organisation"]
    assert_equal "lea@exemple.org", c["email"]
    assert_equal "0470 00 00 00", c["phone"]
    assert_equal "Namur", c["region"]
    assert_equal %w[academy Botanique], c["labels"]
    assert_equal "Organisations liées", c["linked"]["title"]
    linked = c["linked"]["contacts"].index_by { |l| l["name"] }
    assert_nil linked["Ferme Exemple"]["url"], "hors de l'Academy : pas de fiche ici"
    assert_equal "/app/academy/contacts/#{org_academy.id}", linked["Asbl Exemple"]["url"]
    assert_includes c["notes_html"], "<strong>matin</strong>"
    assert_equal "/app/academy/contacts/#{@lea.id}/edit", c["edit_url"]
    assert_equal "contacts", f["tabs"].find { |o| o["key"] == "contacts" }&.fetch("key")
    refute_includes response.body, "Tilleuls"
    assert f["commentable"]
  end

  test "l'historique : sessions suivies (statut, payé, reste, échéancier) et animées, archivées comprises" do
    rec = register!(@focus, @lea, price: 9000)
    rec.recordable.payments.create!(amount_cents: 3000, status: "paid", kind: "deposit")
    plan = PaymentPlan.create!(participant: rec.recordable)
    plan.payment_installments.create!(label: "Acompte", due_on: Date.current - 3, amount_cents: 3_000)
    plan.payment_installments.create!(label: "Solde", due_on: Date.current + 30, amount_cents: 6_000)
    register!(@former, @lea, status: "confirmed")
    register!(session!("Annulée", starts_on: 5.days.from_now.to_date), @lea, status: "cancelled")
    @former.update!(facilitator_ids: [ @lea.id ])

    h = record_sheet(@lea)["history"]
    assert_equal [ "Focus forêt comestible", "Taille d'hiver" ], h["followed"].map { |s| s.dig("session", "name") }
    focus = h["followed"].first
    assert_equal "/app/academy/sessions/#{@focus.training_root.id}/overview", focus.dig("session", "url")
    assert_equal "inscrit·e", focus["status_label"]
    assert_equal 3000, focus["paid_cents"]
    assert_equal 6000, focus["remainder_cents"]
    assert_equal [ 3000, 6000 ], focus["schedule"].map { |e| e["amount_cents"] }
    assert_equal "Acompte", focus["schedule"].first["label"]
    assert_includes focus["collect_url"], "collect=#{rec.id}"
    former = h["followed"].last
    assert_equal "confirmé·e", former["status_label"]
    assert_nil former["schedule"]
    assert_nil former["collect_url"], "rien de dû, pas d'échéancier : pas de lien"
    assert_equal [ "Taille d'hiver" ], h["led"].map { |s| s["name"] }
  end

  test "l'historique d'une session datée seulement par ses séances : leurs dates, suivies comme animées" do
    du = Date.current + 90
    to = du + 4
    class_sessions = session_by_class_sessions!("Focus par séances", du, to)
    class_sessions.update!(facilitator_ids: [ @christophe.id ])
    register!(class_sessions, @lea)

    followed = record_sheet(@lea)["history"]["followed"].sole
    assert_equal [ du.iso8601, to.iso8601 ], followed.values_at("from", "until")
    led = record_sheet(@christophe)["history"]["led"].sole
    assert_equal [ du.iso8601, to.iso8601 ], led.values_at("from", "until")
  end

  test "le périmètre de la v1 : annuaire, participant·e ou formateur·rice ; sinon 404" do
    get "/api/v1/my/academy/contacts/#{@outside.id}"
    assert_response :not_found
    refute_includes response.body, "hors@exemple.org"

    register!(@focus, @outside)
    assert_equal "Hors ACADEMY", record_sheet(@outside)["contact"]["name"]

    @focus.update!(facilitator_ids: [ @christophe.id ])
    assert_equal [ "Focus forêt comestible" ], record_sheet(@christophe)["history"]["led"].map { |s| s["name"] }
  end

  test "isolation : le contact d'un autre hub, même étiqueté academy, est un 404" do
    catalunya = hubs(:catalunya)
    jordi = catalunya.contacts.create!(kind: "person", first_name: "Jordi", last_name: "Exemple", email: "jordi@exemple.org")
    jordi.tags = [ catalunya.tags.find_or_create_by!(name: "academy") ]
    get "/api/v1/my/academy/contacts/#{jordi.id}"
    assert_response :not_found
    refute_includes response.body, "jordi"

    post "/api/v1/my/academy/contacts/#{jordi.id}/comments", params: { body: "<div>Bonjour</div>" }, as: :json, headers: SAME_ORIGIN
    assert_response :not_found
    assert_empty jordi.recording.comments
  end

  test "sans le grant academio dans ce hub, ou un jeton sans le scope : 403" do
    @lea.tags = [ @academy ]
    InterfaceGrant.where(user: @me, hub: @hub, interface: "academio").delete_all
    get "/api/v1/my/academy/contacts/#{@lea.id}"
    assert_response :forbidden
    assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")
    refute_includes response.body, "lea@exemple.org"
    get "/api/v1/my/academy/contacts/new"
    assert_response :forbidden
    assert_no_difference -> { Contact.count } do
      post "/api/v1/my/academy/contacts", params: { contact: { first_name: "Zoé" } }, as: :json, headers: SAME_ORIGIN
    end
    assert_response :forbidden
    post "/api/v1/my/academy/contacts/#{@lea.id}/comments", params: { body: "Coucou" }, as: :json, headers: SAME_ORIGIN
    assert_response :forbidden

    InterfaceGrant.create!(user: @me, hub: @hub, interface: "academio", granted_by: @me)
    token = ApiToken.create!(user: @me, hub: @hub, name: "test", scopes: %w[projecto])
    get "/api/v1/my/academy/contacts/#{@lea.id}", headers: { "Authorization" => "Bearer #{token.raw_token}" }
    assert_response :forbidden
  end

  test "commenter : le fil de la fiche, comme la v1 ; vide refusé ; même origine exigée" do
    @lea.tags = [ @academy ]
    post "/api/v1/my/academy/contacts/#{@lea.id}/comments", params: { body: "<div>Rappeler pour la session de mars</div>" }, as: :json, headers: SAME_ORIGIN
    assert_response :created
    body = JSON.parse(response.body)
    assert_equal "Commentaire ajouté.", body["message"]
    assert_includes body.dig("comment", "body_html"), "Rappeler pour la session de mars"
    assert_equal @me.display_name, body.dig("comment", "author", "name")

    f = record_sheet(@lea)
    assert_equal 1, f["comments"].size
    assert_equal "a commenté", f["activity"].first["action"]

    post "/api/v1/my/academy/contacts/#{@lea.id}/comments", params: { body: "<div> </div>" }, as: :json, headers: SAME_ORIGIN
    assert_response :unprocessable_content
    post "/api/v1/my/academy/contacts/#{@lea.id}/comments", params: { body: "Sans origine" }, as: :json
    assert_response :forbidden
    assert_equal 1, @lea.recording.comments.count

    post "/api/v1/my/academy/contacts/#{@outside.id}/comments", params: { body: "Hors" }, as: :json, headers: SAME_ORIGIN
    assert_response :not_found
  end

  test "le formulaire : étiquettes posées d'office et recherche pré-remplie, comme la v1" do
    get "/api/v1/my/academy/contacts/new", params: { role: "facilitator", q: "Marie Exemple Durand" }
    assert_response :success
    f = JSON.parse(response.body).fetch("academy_contact_form")
    assert_equal "Ajouter un·e formateur·rice", f["title"]
    assert_equal "facilitator", f["role"]
    assert_includes f["help"], "formateur·rice"
    assert_equal "/app/academy/directory/trainers", f["return_to"]["url"]
    assert_equal "academy, formateur·rice", f["field_values"]["tag_list"]
    assert_equal [ "Marie", "Exemple Durand" ], f["field_values"].values_at("first_name", "last_name")

    get "/api/v1/my/academy/contacts/new", params: { q: "zoe@exemple.org" }
    f = JSON.parse(response.body).fetch("academy_contact_form")
    assert_equal "Nouveau contact", f["title"]
    assert_equal "academy", f["field_values"]["tag_list"]
    assert_equal "zoe@exemple.org", f["field_values"]["email"]

    get "/api/v1/my/academy/contacts/new", params: { q: "0471 11 22 33" }
    assert_equal "0471 11 22 33", JSON.parse(response.body).dig("academy_contact_form", "field_values", "phone")
  end

  test "créer : dans le hub courant, l'étiquette academy toujours posée, les erreurs par champ" do
    assert_difference -> { @hub.contacts.count } do
      post "/api/v1/my/academy/contacts", params: { contact: { kind: "person", first_name: "Zoé", last_name: "Exemple", email: "zoe@exemple.org",
                                                               tag_list: "formateur·rice, Botanique", notes: "<div>Vue au salon</div>" } },
                                          as: :json, headers: SAME_ORIGIN
    end
    assert_response :created
    body = JSON.parse(response.body)
    zoe = @hub.contacts.find(body.dig("contact", "id"))
    assert_equal "/app/academy/contacts/#{zoe.id}", body.dig("contact", "url")
    assert_equal [ "academy", "Botanique", "formateur·rice" ], zoe.tags.map(&:name).sort_by(&:downcase)
    assert_includes zoe.notes.to_s, "Vue au salon"
    assert_equal "Zoé EXEMPLE", record_sheet(zoe)["contact"]["name"]

    assert_no_difference -> { Contact.count } do
      post "/api/v1/my/academy/contacts", params: { contact: { kind: "person", first_name: "Autre", email: "zoe@exemple.org" } },
                                          as: :json, headers: SAME_ORIGIN
    end
    assert_response :unprocessable_content
    error = JSON.parse(response.body)["error"]
    assert_equal "invalid", error["code"]
    assert error["fields"].key?("email"), error.inspect
  end

  test "les étiquettes du hub dans leur casse : « Academy » et « Formateur·rice » reprises, aucune en double" do
    @academy.update!(name: "Academy")
    trainer = @hub.tags.create!(name: "Formateur·rice")

    get "/api/v1/my/academy/contacts/new", params: { role: "facilitator" }
    assert_equal "Academy, Formateur·rice", JSON.parse(response.body).dig("academy_contact_form", "field_values", "tag_list")

    assert_no_difference -> { @hub.tags.count } do
      post "/api/v1/my/academy/contacts", params: { contact: { kind: "person", first_name: "Zoé", tag_list: "academy, formateur·rice" } },
                                          as: :json, headers: SAME_ORIGIN
    end
    assert_response :created
    zoe = @hub.contacts.find(JSON.parse(response.body).dig("contact", "id"))
    assert_equal [ @academy.id, trainer.id ].sort, zoe.tags.map(&:id).sort
  end

  test "une étiquette refusée ne laisse aucun contact orphelin" do
    @academy.update!(name: "Academy")
    original = Contact.instance_method(:file_in_academy!)
    Contact.define_method(:file_in_academy!) { raise ActiveRecord::RecordInvalid, Tag.new.tap(&:valid?) }
    begin
      assert_no_difference -> { Contact.count } do
        post "/api/v1/my/academy/contacts", params: { contact: { kind: "person", first_name: "Orpheline", tag_list: "Botanique" } },
                                            as: :json, headers: SAME_ORIGIN
      end
    ensure
      Contact.define_method(:file_in_academy!, original)
    end
    assert_response :unprocessable_content
    refute @hub.tags.exists?(name: "Botanique")
  end

  # ── Modifier (écran v1 /academio/contacts/:id/edit) ───────────────────────

  def edit!(contact, attrs)
    patch "/api/v1/my/academy/contacts/#{contact.id}", params: { contact: attrs }, as: :json, headers: SAME_ORIGIN
  end

  # Durcissement (revue de #54) : le formulaire renvoie le LinkedIn tel quel.
  # Une ligne ancienne en texte libre ne bloque pas le reste ; une saisie
  # neuve qui n'est pas une adresse web est refusée.
  test "modifier : un LinkedIn ancien renvoyé tel quel ne bloque pas, un neuf javascript: est refusé" do
    @lea.tags = [ @academy ]
    Contact.where(id: @lea.id).update_all([ "linkedin_url = ?", "voir son profil" ])
    edit!(@lea, { region: "Namur", linkedin_url: "voir son profil" })
    assert_response :success
    assert_equal [ "Namur", "voir son profil" ], @lea.reload.values_at(:region, :linkedin_url)

    edit!(@lea, { region: "Liège", linkedin_url: "javascript:alert(1)" })
    assert_response :unprocessable_content
    assert_equal "Namur", @lea.reload.region
  end

  test "le formulaire de modification : tous les champs, les étiquettes, les organisations liables et liées, les notes" do
    @lea.tags = [ @academy, @hub.tags.find_or_create_by!(name: "Botanique") ]
    closed = @hub.contacts.create!(kind: "organisation", organisation_name: "Ferme Exemple")
    @hub.contacts.create!(kind: "organisation", organisation_name: "Asbl Exemple")
    hubs(:catalunya).contacts.create!(kind: "organisation", organisation_name: "Cooperativa Exemple")
    @lea.linked_organisations = [ closed ]

    get "/api/v1/my/academy/contacts/#{@lea.id}/edit"
    assert_response :success
    f = JSON.parse(response.body).fetch("academy_contact_form")
    assert_equal "Modifier le contact", f["title"]
    assert_equal({ "label" => "Léa EXEMPLE", "url" => "/app/academy/contacts/#{@lea.id}" }, f["return_to"])
    assert_equal @lea.id, f["contact_id"]
    v = f["field_values"]
    assert_equal [ "person", "Léa", "Exemple", "lea@exemple.org", "Namur", "Rue des Tilleuls 1" ],
                 v.values_at("kind", "first_name", "last_name", "email", "region", "street")
    assert_equal "academy, Botanique", v["tag_list"]
    assert_equal false, v["send_internship_invitation"]
    assert_includes f["notes_html"], "<strong>matin</strong>"
    assert_equal [ "Asbl Exemple", "Ferme Exemple" ], f["organisations"].map { |o| o["name"] }, "le hub seulement, par nom"
    assert_equal [ closed.id ], f["linked_organisations"]
    assert_not f.key?("edition_v1"), "plus de renvoi vers l'édition v1"

    # La fiche y mène désormais.
    assert_equal "/app/academy/contacts/#{@lea.id}/edit", record_sheet(@lea).dig("contact", "edit_url")
  end

  test "modifier : les champs, les étiquettes (academy gardée), les organisations liées et créées, dans le hub" do
    @lea.tags = [ @academy ]
    closed = @hub.contacts.create!(kind: "organisation", organisation_name: "Ferme Exemple")
    asbl = @hub.contacts.create!(kind: "organisation", organisation_name: "Asbl Exemple")
    elsewhere = hubs(:catalunya).contacts.create!(kind: "organisation", organisation_name: "Cooperativa Exemple")
    @lea.linked_organisations = [ closed ]

    edit!(@lea, { kind: "person", first_name: "Léa", last_name: "Exemple", phone: "0471 11 11 11", city: "Namur",
                      tag_list: "botanique", organisation_ids: [ asbl.id, elsewhere.id ], new_organisation_names: "Coop Exemple",
                      notes: "<div>Plutôt <em>l'après-midi</em></div>" })
    assert_response :success
    body = JSON.parse(response.body)
    assert_equal "Contact mis à jour.", body["message"]
    assert_equal "/app/academy/contacts/#{@lea.id}", body.dig("contact", "url")

    @lea.reload
    assert_equal "0471 11 11 11", @lea.phone
    assert_equal "Namur", @lea.city
    assert_includes @lea.notes.body.to_html, "après-midi"
    assert_equal %w[academy botanique], @lea.tags.map(&:name).sort, "retirer « academy » du champ ne sort pas le contact de l'annuaire"
    assert_equal [ "Asbl Exemple", "Coop Exemple" ], @lea.linked_organisations.map(&:organisation_name).sort,
                 "l'organisation d'un autre hub n'est pas liée"
    assert @hub.contacts.exists?(organisation_name: "Coop Exemple")
    refute hubs(:catalunya).contacts.exists?(organisation_name: "Coop Exemple")

    # Une liste vide délie tout, comme le champ caché de la v1.
    edit!(@lea, { kind: "person", organisation_ids: [] })
    assert_response :success
    assert_empty @lea.reload.linked_organisations
  end

  test "modifier : sans « notes », les notes restent ; les erreurs par champ, rien d'enregistré" do
    @lea.tags = [ @academy ]
    @hub.contacts.create!(kind: "person", first_name: "Autre", email: "deja@exemple.org")
    edit!(@lea, { kind: "person", first_name: "Lé", email: "deja@exemple.org" })
    assert_response :unprocessable_content
    error = JSON.parse(response.body)["error"]
    assert_equal "invalid", error["code"]
    assert error.dig("fields", "email").present?
    assert_equal "Léa", @lea.reload.first_name

    edit!(@lea, { kind: "person", first_name: "Léonie" })
    assert_response :success
    assert_equal "Léonie", @lea.reload.first_name
    assert_includes @lea.notes.body.to_html, "<strong>matin</strong>"
  end

  test "modifier : tout ou rien, une étiquette refusée ne laisse ni champ ni étiquette à moitié posés" do
    @lea.tags = [ @academy ]
    original = Contact.instance_method(:file_in_academy!)
    Contact.define_method(:file_in_academy!) { raise ActiveRecord::RecordInvalid, Tag.new.tap(&:valid?) }
    begin
      edit!(@lea, { kind: "person", first_name: "Léonie", tag_list: "Botanique" })
    ensure
      Contact.define_method(:file_in_academy!, original)
    end
    assert_response :unprocessable_content
    assert_equal "Léa", @lea.reload.first_name
    assert_equal [ "academy" ], @lea.tags.map(&:name)
    refute @hub.tags.exists?(name: "Botanique")
  end

  test "modifier : le périmètre de la fiche, l'isolation des hubs, la garde academio" do
    get "/api/v1/my/academy/contacts/#{@outside.id}/edit"
    assert_response :not_found
    refute_includes response.body, "hors@exemple.org"
    edit!(@outside, { first_name: "Pris" })
    assert_response :not_found
    assert_equal "Hors", @outside.reload.first_name

    jordi = hubs(:catalunya).contacts.create!(kind: "person", first_name: "Jordi", last_name: "Exemple")
    jordi.tags = [ hubs(:catalunya).tags.find_or_create_by!(name: "academy") ]
    get "/api/v1/my/academy/contacts/#{jordi.id}/edit"
    assert_response :not_found
    edit!(jordi, { first_name: "Pris" })
    assert_response :not_found
    assert_equal "Jordi", jordi.reload.first_name

    @lea.tags = [ @academy ]
    InterfaceGrant.where(user: @me, hub: @hub, interface: "academio").delete_all
    get "/api/v1/my/academy/contacts/#{@lea.id}/edit"
    assert_response :forbidden
    refute_includes response.body, "lea@exemple.org"
    edit!(@lea, { first_name: "Pris" })
    assert_response :forbidden
    assert_equal "Léa", @lea.reload.first_name

    # Un jeton sans le scope academio, même avec le grant.
    InterfaceGrant.create!(user: @me, hub: @hub, interface: "academio", granted_by: @me)
    token = ApiToken.create!(user: @me, hub: @hub, name: "test", scopes: %w[projecto])
    get "/api/v1/my/academy/contacts/#{@lea.id}/edit", headers: { "Authorization" => "Bearer #{token.raw_token}" }
    assert_response :forbidden
  end
end
