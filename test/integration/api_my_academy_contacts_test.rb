require "test_helper"

# v2 : la fiche d'un contact vue depuis l'Academy (`/api/v1/my/academy/contacts/…`),
# pour les écrans React `/app/academy/contacts/…`. Jumeau de
# `Academio::ContactsController` (show, new, create, comment) : la même garde
# (le grant `academio` dans le hub courant), le même périmètre (annuaire,
# participant·es, formateur·rices), les mêmes champs, et rien d'un autre hub.
class ApiMyAcademyContactsTest < ActionDispatch::IntegrationTest
  MEME_ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @moi = users(:one)
    InterfaceGrant.find_or_create_by!(user: @moi, hub: @hub, interface: "academio") { |g| g.granted_by = @moi }
    sign_in_as @moi
    post switch_hub_path(@hub)

    @academy = @hub.tags.find_or_create_by!(name: "academy")
    @lea = @hub.contacts.create!(kind: "person", first_name: "Léa", last_name: "Exemple", email: "lea@exemple.org", phone: "0470 00 00 00",
                                 region: "Namur", street: "Rue des Tilleuls 1", notes: "<div>Préfère le <strong>matin</strong></div>")
    @christophe = @hub.contacts.create!(kind: "person", first_name: "Christophe", last_name: "Exemple")
    @hors = @hub.contacts.create!(kind: "person", first_name: "Hors", last_name: "Academy", email: "hors@exemple.org")

    @focus = session!("Focus forêt comestible", starts_on: 20.days.from_now.to_date)
    @ancienne = session!("Taille d'hiver", starts_on: 200.days.ago.to_date)
    @ancienne.update!(status: "archived")
  end

  def session!(nom, starts_on:, membre: true)
    projet = Project.create!(hub: @hub, name: nom, kind: "academy", creator: @moi, starts_on: starts_on, ends_on: starts_on, access: "invite_only")
    projet.project_memberships.create!(user: @moi) if membre
    projet.participant_list_root(creator: @moi)
    projet
  end

  def inscrire!(projet, contact, statut: "registered", prix: nil)
    racine = projet.training_root
    categorie = prix && Recording.compose!(bucket: projet, creator: @moi, parent: racine,
                                           recordable: ParticipantCategory.new(label: "Adulte", price_cents: prix)).recordable
    Recording.compose!(bucket: projet, creator: @moi, parent: racine,
                       recordable: Participant.new(contact: contact, participant_category: categorie, status: statut, source: "manual"),
                       title: contact.display_name)
  end

  def fiche(contact)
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

    f = fiche(@lea)
    c = f["contact"]
    assert_equal "Léa EXEMPLE", c["nom"]
    assert_equal "LE", c["initiales"]
    refute c["organisation"]
    assert_equal "lea@exemple.org", c["email"]
    assert_equal "0470 00 00 00", c["telephone"]
    assert_equal "Namur", c["region"]
    assert_equal %w[academy Botanique], c["etiquettes"]
    assert_equal "Organisations liées", c["liees"]["titre"]
    liees = c["liees"]["contacts"].index_by { |l| l["nom"] }
    assert_nil liees["Ferme Exemple"]["url"], "hors de l'Academy : pas de fiche ici"
    assert_equal "/app/academy/contacts/#{org_academy.id}", liees["Asbl Exemple"]["url"]
    assert_includes c["notes_html"], "<strong>matin</strong>"
    assert_equal "/academio/contacts/#{@lea.id}/edit", c["modifier_url"]
    assert_equal "contacts", f["onglets"].find { |o| o["cle"] == "contacts" }&.fetch("cle")
    refute_includes response.body, "Tilleuls"
    assert f["commentable"]
  end

  test "l'historique : sessions suivies (statut, payé, reste, échéancier) et animées, archivées comprises" do
    rec = inscrire!(@focus, @lea, prix: 9000)
    rec.recordable.payments.create!(amount_cents: 3000, status: "paid", kind: "deposit")
    plan = PaymentPlan.create!(participant: rec.recordable)
    plan.payment_installments.create!(label: "Acompte", due_on: Date.current - 3, amount_cents: 3_000)
    plan.payment_installments.create!(label: "Solde", due_on: Date.current + 30, amount_cents: 6_000)
    inscrire!(@ancienne, @lea, statut: "confirmed")
    inscrire!(session!("Annulée", starts_on: 5.days.from_now.to_date), @lea, statut: "cancelled")
    @ancienne.update!(facilitator_ids: [ @lea.id ])

    h = fiche(@lea)["historique"]
    assert_equal [ "Focus forêt comestible", "Taille d'hiver" ], h["suivies"].map { |s| s.dig("session", "nom") }
    focus = h["suivies"].first
    assert_equal "/app/academy/sessions/#{@focus.training_root.id}", focus.dig("session", "url")
    assert_equal "inscrit·e", focus["statut_libelle"]
    assert_equal 3000, focus["paye_cents"]
    assert_equal 6000, focus["reste_cents"]
    assert_equal [ 3000, 6000 ], focus["echeancier"].map { |e| e["montant_cents"] }
    assert_equal "Acompte", focus["echeancier"].first["libelle"]
    assert_includes focus["encaisser_url"], "collect=#{rec.id}"
    ancienne = h["suivies"].last
    assert_equal "confirmé·e", ancienne["statut_libelle"]
    assert_nil ancienne["echeancier"]
    assert_nil ancienne["encaisser_url"], "rien de dû, pas d'échéancier : pas de lien"
    assert_equal [ "Taille d'hiver" ], h["animees"].map { |s| s["nom"] }
  end

  test "le périmètre de la v1 : annuaire, participant·e ou formateur·rice ; sinon 404" do
    get "/api/v1/my/academy/contacts/#{@hors.id}"
    assert_response :not_found
    refute_includes response.body, "hors@exemple.org"

    inscrire!(@focus, @hors)
    assert_equal "Hors ACADEMY", fiche(@hors)["contact"]["nom"]

    @focus.update!(facilitator_ids: [ @christophe.id ])
    assert_equal [ "Focus forêt comestible" ], fiche(@christophe)["historique"]["animees"].map { |s| s["nom"] }
  end

  test "isolation : le contact d'un autre hub, même étiqueté academy, est un 404" do
    catalunya = hubs(:catalunya)
    jordi = catalunya.contacts.create!(kind: "person", first_name: "Jordi", last_name: "Exemple", email: "jordi@exemple.org")
    jordi.tags = [ catalunya.tags.find_or_create_by!(name: "academy") ]
    get "/api/v1/my/academy/contacts/#{jordi.id}"
    assert_response :not_found
    refute_includes response.body, "jordi"

    post "/api/v1/my/academy/contacts/#{jordi.id}/comments", params: { body: "<div>Bonjour</div>" }, as: :json, headers: MEME_ORIGINE
    assert_response :not_found
    assert_empty jordi.recording.comments
  end

  test "sans le grant academio dans ce hub, ou un jeton sans le scope : 403" do
    @lea.tags = [ @academy ]
    InterfaceGrant.where(user: @moi, hub: @hub, interface: "academio").delete_all
    get "/api/v1/my/academy/contacts/#{@lea.id}"
    assert_response :forbidden
    assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")
    refute_includes response.body, "lea@exemple.org"
    get "/api/v1/my/academy/contacts/new"
    assert_response :forbidden
    assert_no_difference -> { Contact.count } do
      post "/api/v1/my/academy/contacts", params: { contact: { first_name: "Zoé" } }, as: :json, headers: MEME_ORIGINE
    end
    assert_response :forbidden
    post "/api/v1/my/academy/contacts/#{@lea.id}/comments", params: { body: "Coucou" }, as: :json, headers: MEME_ORIGINE
    assert_response :forbidden

    InterfaceGrant.create!(user: @moi, hub: @hub, interface: "academio", granted_by: @moi)
    token = ApiToken.create!(user: @moi, hub: @hub, name: "test", scopes: %w[projecto])
    get "/api/v1/my/academy/contacts/#{@lea.id}", headers: { "Authorization" => "Bearer #{token.raw_token}" }
    assert_response :forbidden
  end

  test "commenter : le fil de la fiche, comme la v1 ; vide refusé ; même origine exigée" do
    @lea.tags = [ @academy ]
    post "/api/v1/my/academy/contacts/#{@lea.id}/comments", params: { body: "<div>Rappeler pour la session de mars</div>" }, as: :json, headers: MEME_ORIGINE
    assert_response :created
    corps = JSON.parse(response.body)
    assert_equal "Commentaire ajouté.", corps["message"]
    assert_includes corps.dig("commentaire", "body_html"), "Rappeler pour la session de mars"
    assert_equal @moi.display_name, corps.dig("commentaire", "auteur", "nom")

    f = fiche(@lea)
    assert_equal 1, f["commentaires"].size
    assert_equal "a commenté", f["activite"].first["action"]

    post "/api/v1/my/academy/contacts/#{@lea.id}/comments", params: { body: "<div> </div>" }, as: :json, headers: MEME_ORIGINE
    assert_response :unprocessable_content
    post "/api/v1/my/academy/contacts/#{@lea.id}/comments", params: { body: "Sans origine" }, as: :json
    assert_response :forbidden
    assert_equal 1, @lea.recording.comments.count

    post "/api/v1/my/academy/contacts/#{@hors.id}/comments", params: { body: "Hors" }, as: :json, headers: MEME_ORIGINE
    assert_response :not_found
  end

  test "le formulaire : étiquettes posées d'office et recherche pré-remplie, comme la v1" do
    get "/api/v1/my/academy/contacts/new", params: { role: "facilitator", q: "Marie Exemple Durand" }
    assert_response :success
    f = JSON.parse(response.body).fetch("academy_contact_form")
    assert_equal "Ajouter un·e formateur·rice", f["titre"]
    assert_equal "facilitator", f["role"]
    assert_includes f["aide"], "formateur·rice"
    assert_equal "/app/academy/annuaire/formateurs", f["retour"]["url"]
    assert_equal "academy, formateur·rice", f["valeurs"]["tag_list"]
    assert_equal [ "Marie", "Exemple Durand" ], f["valeurs"].values_at("first_name", "last_name")

    get "/api/v1/my/academy/contacts/new", params: { q: "zoe@exemple.org" }
    f = JSON.parse(response.body).fetch("academy_contact_form")
    assert_equal "Nouveau contact", f["titre"]
    assert_equal "academy", f["valeurs"]["tag_list"]
    assert_equal "zoe@exemple.org", f["valeurs"]["email"]

    get "/api/v1/my/academy/contacts/new", params: { q: "0471 11 22 33" }
    assert_equal "0471 11 22 33", JSON.parse(response.body).dig("academy_contact_form", "valeurs", "phone")
  end

  test "créer : dans le hub courant, l'étiquette academy toujours posée, les erreurs par champ" do
    assert_difference -> { @hub.contacts.count } do
      post "/api/v1/my/academy/contacts", params: { contact: { kind: "person", first_name: "Zoé", last_name: "Exemple", email: "zoe@exemple.org",
                                                               tag_list: "formateur·rice, Botanique", notes: "<div>Vue au salon</div>" } },
                                          as: :json, headers: MEME_ORIGINE
    end
    assert_response :created
    corps = JSON.parse(response.body)
    zoe = @hub.contacts.find(corps.dig("contact", "id"))
    assert_equal "/app/academy/contacts/#{zoe.id}", corps.dig("contact", "url")
    assert_equal [ "academy", "Botanique", "formateur·rice" ], zoe.tags.map(&:name).sort_by(&:downcase)
    assert_includes zoe.notes.to_s, "Vue au salon"
    assert_equal "Zoé EXEMPLE", fiche(zoe)["contact"]["nom"]

    assert_no_difference -> { Contact.count } do
      post "/api/v1/my/academy/contacts", params: { contact: { kind: "person", first_name: "Autre", email: "zoe@exemple.org" } },
                                          as: :json, headers: MEME_ORIGINE
    end
    assert_response :unprocessable_content
    erreur = JSON.parse(response.body)["error"]
    assert_equal "invalid", erreur["code"]
    assert erreur["champs"].key?("email"), erreur.inspect
  end

  test "les étiquettes du hub dans leur casse : « Academy » et « Formateur·rice » reprises, aucune en double" do
    @academy.update!(name: "Academy")
    formateur = @hub.tags.create!(name: "Formateur·rice")

    get "/api/v1/my/academy/contacts/new", params: { role: "facilitator" }
    assert_equal "Academy, Formateur·rice", JSON.parse(response.body).dig("academy_contact_form", "valeurs", "tag_list")

    assert_no_difference -> { @hub.tags.count } do
      post "/api/v1/my/academy/contacts", params: { contact: { kind: "person", first_name: "Zoé", tag_list: "academy, formateur·rice" } },
                                          as: :json, headers: MEME_ORIGINE
    end
    assert_response :created
    zoe = @hub.contacts.find(JSON.parse(response.body).dig("contact", "id"))
    assert_equal [ @academy.id, formateur.id ].sort, zoe.tags.map(&:id).sort
  end

  test "une étiquette refusée ne laisse aucun contact orphelin" do
    @academy.update!(name: "Academy")
    original = Contact.instance_method(:ranger_dans_academy!)
    Contact.define_method(:ranger_dans_academy!) { raise ActiveRecord::RecordInvalid, Tag.new.tap(&:valid?) }
    begin
      assert_no_difference -> { Contact.count } do
        post "/api/v1/my/academy/contacts", params: { contact: { kind: "person", first_name: "Orpheline", tag_list: "Botanique" } },
                                            as: :json, headers: MEME_ORIGINE
      end
    ensure
      Contact.define_method(:ranger_dans_academy!, original)
    end
    assert_response :unprocessable_content
    refute @hub.tags.exists?(name: "Botanique")
  end
end
