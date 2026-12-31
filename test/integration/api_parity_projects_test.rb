require "test_helper"

# Parité interface ↔ API — domaine « projets » (2026-10-05).
#
# « L'API doit pouvoir tout faire comme un utilisateur dans l'UI. » Chaque
# endpoint ajouté par `config/routes/api_projects.rb` est éprouvé ici DEUX fois :
# un cas nominal qui relit l'effet EN BASE (pas seulement le code HTTP), et un
# refus — la garde de l'écran, traduite en code d'erreur nommé.
class ApiParityProjectsTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @other_hub = hubs(:catalunya)
    @admin = users(:one)   # admin de wallonie
    @member = users(:two)  # simple membre de wallonie
    Membership.find_or_create_by!(user: @admin, hub: @hub).update!(role: "admin")
    Membership.find_or_create_by!(user: @member, hub: @hub).update_column(:role, "member")

    @project = Project.create!(hub: @hub, name: "Pépinière du Nord", kind: "circle", creator: @admin,
                              access: "invite_only")
    @project.project_memberships.find_or_create_by!(user: @admin)
    @project.project_memberships.find_or_create_by!(user: @member)

    @auth = token(@admin)
    @auth_member = token(@member)
  end

  # ── Les gestes d'un projet ───────────────────────────────────────────────

  test "star / unstar posent l'épingle personnelle ; un projet d'un autre hub est un 404" do
    patch "/api/v1/projects/#{@project.id}/star", headers: @auth_member
    assert_response :success
    assert @project.project_memberships.find_by(user: @member).starred

    delete "/api/v1/projects/#{@project.id}/star", headers: @auth_member
    assert_response :success
    assert_not @project.project_memberships.find_by(user: @member).starred

    elsewhere = Project.create!(hub: @other_hub, name: "Ailleurs", kind: "circle", creator: @admin)
    patch "/api/v1/projects/#{elsewhere.id}/star", headers: @auth
    assert_response :not_found
  end

  test "filing range dans un dossier du hub, jamais dans celui d'un autre hub" do
    folder = @hub.folders.create!(name: "Chantiers")
    patch "/api/v1/projects/#{@project.id}/filing", params: { folder_id: folder.id }, headers: @auth
    assert_response :success
    assert_equal folder.id, @project.reload.folder_id

    foreign = @other_hub.folders.create!(name: "Ailleurs")
    patch "/api/v1/projects/#{@project.id}/filing", params: { folder_id: foreign.id }, headers: @auth
    assert_response :not_found
    assert_equal folder.id, @project.reload.folder_id
  end

  test "filing est ouvert à tout membre qui voit le projet (pas au folder_id d'un admin) : ranger puis sortir, en JSON" do
    folder = @hub.folders.create!(name: "Chantiers")
    patch "/api/v1/projects/#{@project.id}/filing", params: { folder_id: folder.id }, as: :json, headers: @auth_member
    assert_response :success
    assert_equal folder.id, @project.reload.folder_id
    patch "/api/v1/projects/#{@project.id}/filing", params: { folder_id: "" }, as: :json, headers: @auth_member
    assert_response :success
    assert_nil @project.reload.folder_id
  end

  test "filing : un projet sur invitation dont on n'est pas membre est un 404 pour un simple membre du hub" do
    closed = Project.create!(hub: @hub, name: "Réservé", kind: "circle", creator: @admin, access: "invite_only")
    closed.project_memberships.find_or_create_by!(user: @admin)
    folder = @hub.folders.create!(name: "Chantiers")
    patch "/api/v1/projects/#{closed.id}/filing", params: { folder_id: folder.id }, headers: @auth_member
    assert_response :not_found
    assert_nil closed.reload.folder_id
  end

  test "trash est un geste d'admin, et le QG ne se jette pas" do
    post "/api/v1/projects/#{@project.id}/trash", headers: @auth_member
    assert_response :forbidden
    assert_equal "active", @project.reload.status

    post "/api/v1/projects/#{@project.id}/trash", headers: @auth
    assert_response :no_content
    assert_equal "trashed", @project.reload.status

    qg = @hub.ensure_hq!(@admin)
    post "/api/v1/projects/#{qg.id}/trash", headers: @auth
    assert_response :unprocessable_content
    assert_equal "hq_protected", code
  end

  test "template COPIE le projet en modèle ; from_template l'instancie ; un modèle inconnu est un 404" do
    assert_difference -> { Project.where(is_template: true).count }, 1 do
      post "/api/v1/projects/#{@project.id}/template", headers: @auth
    end
    assert_response :created
    template = Project.find(json.dig("project", "id"))
    assert template.is_template
    assert_not @project.reload.is_template

    post "/api/v1/projects/from_template", params: { template_id: template.id, name: "Nouveau verger" }, headers: @auth
    assert_response :created
    assert_equal "Nouveau verger", Project.find(json.dig("project", "id")).name

    post "/api/v1/projects/from_template", params: { template_id: @project.id }, headers: @auth
    assert_response :not_found
  end

  test "chat allume (crée « Général ») puis éteint le Chat du projet ; un simple membre est refusé" do
    assert_not @project.chat_enabled?
    patch "/api/v1/projects/#{@project.id}/chat", params: { enabled: true }, headers: @auth_member
    assert_response :forbidden
    assert_equal "project_admins_only", code
    assert_not @project.reload.chat_enabled?

    patch "/api/v1/projects/#{@project.id}/chat", params: { enabled: true }, headers: @auth
    assert_response :success
    assert @project.reload.chat_enabled?
    assert_equal 1, @project.rooms.size

    patch "/api/v1/projects/#{@project.id}/chat", params: { enabled: false }, headers: @auth
    assert_response :success
    assert_not @project.reload.chat_enabled?
    assert_equal 1, @project.rooms.size, "éteindre ne détruit aucun salon"

    elsewhere = Project.create!(hub: @other_hub, name: "Huerta", kind: "circle", creator: @admin, access: "invite_only")
    patch "/api/v1/projects/#{elsewhere.id}/chat", params: { enabled: true }, headers: @auth
    assert_response :not_found
  end

  # C0 (#122) : l'image est un réglage, réservé à l'« Admin du projet ».
  test "remove_icon retire l'image ; un projet invite_only dont on n'est pas est un 404" do
    @project.icon.attach(io: StringIO.new("png"), filename: "icone.png", content_type: "image/png")
    delete "/api/v1/projects/#{@project.id}/icon", headers: @auth_member
    assert_response :forbidden
    assert_equal "project_admins_only", code
    assert @project.reload.icon.attached?

    @project.project_memberships.find_by(user: @member).update!(role: "admin")
    delete "/api/v1/projects/#{@project.id}/icon", headers: @auth_member
    assert_response :success
    assert_not @project.reload.icon.attached?

    private = Project.create!(hub: @hub, name: "Privé", kind: "circle", creator: @admin, access: "invite_only")
    private.project_memberships.find_or_create_by!(user: @admin)
    delete "/api/v1/projects/#{private.id}/icon", headers: @auth_member
    assert_response :not_found
  end

  test "PATCH /projects/{id} écrit les dates et trace le renommage ; access est un geste de l'écran" do
    patch "/api/v1/projects/#{@project.id}", params: { access: "all_access" }, headers: @auth
    assert_response :forbidden
    assert_equal "screen_only", code
    assert_not_equal "all_access", @project.reload.access

    patch "/api/v1/projects/#{@project.id}", params: { name: "Pépinière du Sud",
                                                      starts_on: "2026-11-01", ends_on: "" }, headers: @auth
    assert_response :success
    @project.reload
    assert_equal Date.new(2026, 11, 1), @project.starts_on
    assert_nil @project.ends_on
    assert Event.exists?(bucket: @project, action: "project_renamed"), "le renommage laisse sa trace"

    patch "/api/v1/projects/#{@project.id}", params: { featured: true }, headers: @auth_member
    assert_response :forbidden
  end

  # C0 (#122) : la veille de Nova est un réglage du projet, ouvert à son
  # « Admin du projet » ; un « Membre » est refusé.
  test "PATCH /projects/{id} active la veille de Nova, ouverte à un admin du projet" do
    patch "/api/v1/projects/#{@project.id}", params: { nova_watch: true }, headers: @auth_member
    assert_response :forbidden
    assert_equal "project_admins_only", code
    assert_not @project.reload.nova_watch

    @project.project_memberships.find_by(user: @member).update!(role: "admin")
    patch "/api/v1/projects/#{@project.id}", params: { nova_watch: true }, headers: @auth_member
    assert_response :success
    assert @project.reload.nova_watch
    assert_equal true, JSON.parse(response.body).dig("project", "nova_watch")
  end

  # ── Personnes du projet ───────────────────────────────────────────────────

  test "invitations : l'admin invite un membre du hub ; un simple membre est refusé" do
    new = User.create!(email_address: "nouvelle-parite@exemple.be", password: "password",
                            first_name: "Nina", last_name: "Nouvelle")
    Membership.create!(user: new, hub: @hub, role: "member")

    post "/api/v1/projects/#{@project.id}/invitations", params: { user_ids: [ new.id ] }, headers: @auth
    assert_response :created
    assert @project.project_memberships.exists?(user: new)

    post "/api/v1/projects/#{@project.id}/invitations", params: { emails: [ "x@exemple.be" ] }, headers: @auth_member
    assert_response :forbidden
  end

  test "role pose le rôle HUB d'une personne du projet ; refusé à un simple membre" do
    patch "/api/v1/projects/#{@project.id}/people/#{@member.id}/role", params: { role: "admin" }, headers: @auth
    assert_response :success
    assert Membership.find_by(user: @member, hub: @hub).admin?

    Membership.find_by(user: @member, hub: @hub).update_column(:role, "member")
    patch "/api/v1/projects/#{@project.id}/people/#{@admin.id}/role", params: { role: "member" }, headers: @auth_member
    assert_response :forbidden
  end

  test "notifications coupe MES notifications ; un non-membre du projet est refusé" do
    patch "/api/v1/projects/#{@project.id}/notifications", params: { notify: false }, headers: @auth_member
    assert_response :success
    assert_not @project.project_memberships.find_by(user: @member).notify

    open = Project.create!(hub: @hub, name: "Ouvert", kind: "circle", creator: @admin, access: "all_access")
    patch "/api/v1/projects/#{open.id}/notifications", params: { notify: false }, headers: @auth_member
    assert_response :unprocessable_content
    assert_equal "not_a_member", code
  end

  test "hub_groups crée un groupe du hub (admin) ; refusé à un simple membre" do
    post "/api/v1/projects/#{@project.id}/hub_groups", params: { name: "Équipe verger" }, headers: @auth
    assert_response :created
    assert @hub.groups.exists?(name: "Équipe verger")

    post "/api/v1/projects/#{@project.id}/hub_groups", params: { name: "Autre" }, headers: @auth_member
    assert_response :forbidden
    assert_not @hub.groups.exists?(name: "Autre")
  end

  # ── Le dock d'outils ──────────────────────────────────────────────────────

  test "tools : régler, réagencer, retirer un lien externe ; un outil non vide ne se retire pas" do
    link = @project.install_tool!(kind: "external_link", creator: @admin, name: "Drive", url: "https://exemple.be")
    # C0 (#122) : régler le dock est un réglage, réservé à l'« Admin du projet » ;
    # réagencer reste ouvert à tout membre.
    patch "/api/v1/projects/#{@project.id}/tools/#{link.id}", params: { name: "Drive partagé" }, headers: @auth_member
    assert_response :forbidden
    assert_equal "project_admins_only", code
    assert_equal "Drive", link.reload.name

    @project.project_memberships.find_by(user: @member).update!(role: "admin")
    patch "/api/v1/projects/#{@project.id}/tools/#{link.id}", params: { name: "Drive partagé" }, headers: @auth_member
    assert_response :success
    assert_equal "Drive partagé", link.reload.name

    patch "/api/v1/projects/#{@project.id}/tools/reorder",
          params: { order: [ { id: link.id, column: 1, position: 3 } ] }, headers: @auth_member
    assert_response :no_content

    todos = @project.install_tool!(kind: "todoset", creator: @admin)
    list = Recording.compose!(bucket: @project, creator: @admin, parent: todos.root_recording,
                               recordable: Todolist.new, title: "Semis")
    assert list.persisted?
    delete "/api/v1/projects/#{@project.id}/tools/#{todos.id}", headers: @auth_member
    assert_response :unprocessable_content
    assert_equal "tool_not_empty", code

    delete "/api/v1/projects/#{@project.id}/tools/#{link.id}", headers: @auth_member
    assert_response :no_content
    assert_not Tool.exists?(link.id)
  end

  test "tools : une personne hors du projet (ni membre ni admin) est refusée" do
    open = Project.create!(hub: @hub, name: "Ouvert", kind: "circle", creator: @admin, access: "all_access")
    link = open.install_tool!(kind: "external_link", creator: @admin, name: "Lien", url: "https://exemple.be")
    patch "/api/v1/projects/#{open.id}/tools/#{link.id}", params: { name: "X" }, headers: @auth_member
    assert_response :forbidden
    assert_equal "Lien", link.reload.name
  end

  # ── Design : l'amont et le suivi ─────────────────────────────────────────

  test "follow_up, interview, méthodologie et sols s'écrivent par le modèle de l'écran" do
    design = create_design
    patch "/api/v1/projects/#{design.id}/follow_up", params: { design_planted_on: "2026-11-15" }, headers: @auth_member
    assert_response :success
    assert_equal Date.new(2026, 11, 15), design.reload.design_planted_on

    interview = Recording.compose!(bucket: design, creator: @admin, recordable: Interview.new, title: "Entrevue")
    patch "/api/v1/projects/#{design.id}/interview", params: { question: "motivations", value: "Nourrir" },
                                                     headers: @auth_member
    assert_response :success
    assert_equal "Nourrir", interview.recordable.reload.answer("motivations")

    post "/api/v1/projects/#{design.id}/methodology/toggle",
         params: { node_key: "observation/promenade-sensible/prise-de-contact" }, headers: @auth_member
    assert_response :success
    item = MethodologyItem.find_by!(node_key: "observation/promenade-sensible/prise-de-contact")
    assert_equal "done", item.status

    patch "/api/v1/projects/#{design.id}/methodology_items/#{item.recording.id}", params: { notes: "Fait" },
                                                                                   headers: @auth_member
    assert_response :success
    assert_equal "Fait", item.reload.notes

    ground = Recording.compose!(bucket: design, creator: @admin, title: "Sol",
                             recordable: SoilSample.new(location_label: "Haut", lab_status: "pending"))
    patch "/api/v1/projects/#{design.id}/soil_samples/#{ground.id}", params: { lab_status: "received", depth_cm: 40 },
                                                                   headers: @auth_member
    assert_response :success
    assert_equal "received", ground.recordable.reload.lab_status
    assert_equal 40, ground.recordable.depth_cm
  end

  test "design : une clé de méthodologie inconnue se nomme, et la coordinatrice non-membre lit seulement" do
    design = create_design
    post "/api/v1/projects/#{design.id}/methodology/toggle", params: { node_key: "nulle/part" }, headers: @auth_member
    assert_response :unprocessable_content
    assert_equal "node_key_unknown", code

    patch "/api/v1/projects/#{design.id}/follow_up", params: { design_planted_on: "2026-11-15" }, headers: token(coordinator)
    assert_response :forbidden
    assert_equal "coordination_read_only", code
    assert_nil design.reload.design_planted_on
  end

  test "plant_record et site_analysis : nominal et refus d'un design hors portée" do
    design = create_design
    plant = Recording.compose!(bucket: design, creator: @admin, title: "Pommier",
                                recordable: PlantRecord.new(status: "alive", health_score: 80))
    patch "/api/v1/projects/#{design.id}/plant_records/#{plant.id}", params: { status: "struggling", health_score: 150 },
                                                                       headers: @auth_member
    assert_response :success
    assert_equal "struggling", plant.recordable.reload.status
    assert_equal 100, plant.recordable.health_score, "le score est borné à 100 au modèle"

    analyse = Recording.compose!(bucket: design, creator: @admin, recordable: SiteAnalysis.new, title: "Analyse")
    patch "/api/v1/projects/#{design.id}/site_analysis", params: { water_access: true }, headers: @auth_member
    assert_response :success
    assert analyse.recordable.reload.water_access

    elsewhere = Project.create!(hub: @other_hub, name: "Catalan", kind: "design", creator: @admin, design_phase: "offer")
    patch "/api/v1/projects/#{elsewhere.id}/site_analysis", params: { water_access: true }, headers: @auth
    assert_response :not_found
  end

  test "devis : un brouillon se corrige, ses lignes aussi ; un devis envoyé est verrouillé" do
    design = create_design
    quote = Recording.compose!(bucket: design, creator: @admin, title: "Devis v1",
                               recordable: Quote.new(version: 1, status: "draft", vat_rate: "21"))
    row = Recording.compose!(bucket: design, creator: @admin, parent: quote, title: "Plants",
                               recordable: QuoteLine.new(description: "Plants", quantity: 2, unit_price_cents: 1000))

    patch "/api/v1/projects/#{design.id}/quotes/#{quote.id}", params: { client_comment: "Merci" }, headers: @auth_member
    assert_response :success
    assert_equal "Merci", quote.recordable.reload.client_comment

    patch "/api/v1/projects/#{design.id}/quote_lines/#{row.id}", params: { quantity: 5, unit_price: "12.50" },
                                                                    headers: @auth_member
    assert_response :success
    assert_equal 5, row.recordable.reload.quantity.to_i
    assert json.key?("totals")

    quote.recordable.update_columns(status: "sent")
    patch "/api/v1/projects/#{design.id}/quotes/#{quote.id}", params: { client_comment: "Trop tard" }, headers: @auth_member
    assert_response :unprocessable_content
    assert_equal "quote_locked", code
  end

  test "holder contact : la fiche du porteur se corrige depuis le projet, jamais celle d'un autre projet" do
    design = create_design
    contact = Contact.create!(hub: @hub, kind: "person", first_name: "Paul", last_name: "Porteur")
    bearer = design.project_holders.create!(contact: contact)

    patch "/api/v1/projects/#{design.id}/holders/#{bearer.id}/contact",
          params: { contact: { phone: "+32 470 00 00 00" } }, headers: @auth_member
    assert_response :success
    assert_equal "+32 470 00 00 00", contact.reload.phone

    other = create_design
    patch "/api/v1/projects/#{other.id}/holders/#{bearer.id}/contact",
          params: { contact: { phone: "0" } }, headers: @auth_member
    assert_response :not_found
  end

  test "worksite_photos : sans plan, 404 ; la coordinatrice non-membre est refusée" do
    design = create_design
    patch "/api/v1/projects/#{design.id}/worksite_photos", params: { dx_m: 1 }, headers: token(coordinator)
    assert_response :forbidden

    design.tools.where(kind: "plan").destroy_all
    patch "/api/v1/projects/#{design.id}/worksite_photos", params: { dx_m: 1 }, headers: @auth_member
    assert_response :not_found
  end

  # ── Conception : l'éditeur du plan ───────────────────────────────────────

  test "conception : annotation, calque, plant, patch et ligne s'éditent ; un coordinateur non-membre est refusé" do
    design = create_design
    note = compose(design, Annotation.new(body: "Ici, une mare ?", x: 0.5, y: 0.5))
    patch "/api/v1/conception/annotations/#{note.id}", params: { resolved: true }, headers: @auth_member
    assert_response :success
    assert note.recordable.reload.resolved

    layer = compose(design, SketchLayer.new(name: "Croquis"))
    patch "/api/v1/conception/sketch_layers/#{layer.id}", params: { name: "Croquis du 5 octobre" }, headers: @auth_member
    assert_response :success
    assert_equal "Croquis du 5 octobre", layer.recordable.reload.name

    plant = compose(design, PlantMarker.new(number: 1, x: 0.2, y: 0.2))
    patch "/api/v1/conception/plant_markers/#{plant.id}", params: { x: 0.3, number: 7 }, headers: @auth_member
    assert_response :success
    assert_equal 7, plant.recordable.reload.number

    zone = compose(design, Patch.new(name: "Verger", vertices: [ [ 0, 0 ], [ 1, 0 ], [ 1, 1 ] ]))
    patch "/api/v1/conception/patches/#{zone.id}", params: { name: "Verger nord" }, headers: @auth_member
    assert_response :success
    assert_equal "Verger nord", zone.recordable.reload.name

    cassis = compose(design, PaletteItem.new(name: "Ribes nigrum", strata: "shrub"))
    post "/api/v1/conception/patches/#{zone.id}/items", params: { palette_item_id: cassis.recordable.id }, headers: @auth_member
    assert_response :created
    row = Recording.find(json.dig("recording", "id"))
    patch "/api/v1/conception/patch_items/#{row.id}", params: { quantity: 9 }, headers: @auth_member
    assert_response :success
    assert_equal 9, row.recordable.reload.quantity

    patch "/api/v1/conception/sketch_layers/#{layer.id}", params: { name: "Non" }, headers: token(coordinator)
    assert_response :forbidden
    assert_equal "coordination_read_only", code
  end

  test "conception : la palette s'enrichit, se corrige et refuse de perdre une ligne utilisée" do
    design = create_design
    species = Plant::Species.create!(latin_name: "Corylus avellana", plant_type: "shrub", genus: Plant::Genus.find_or_create_by!(latin_name: "Corylus"))
    post "/api/v1/conception/palette_items", params: { design_id: design.id, species_id: species.id }, headers: @auth_member
    assert_response :created
    item = Recording.find(json.dig("recording", "id"))

    patch "/api/v1/conception/palette_items/#{item.id}", params: { quantity: 12 }, headers: @auth_member
    assert_response :success
    assert_equal 12, item.recordable.reload.quantity.to_i

    compose(design, PlantMarker.new(x: 0.1, y: 0.1, palette_item: item.recordable))
    delete "/api/v1/conception/palette_items/#{item.id}", headers: @auth_member
    assert_response :unprocessable_content
    assert_equal "palette_item_in_use", code

    post "/api/v1/conception/palette_items", params: { design_id: design.id }, headers: @auth_member
    assert_response :unprocessable_content
    assert_equal "species_or_variety_required", code
  end

  test "conception : une version se capture, et un design d'un autre hub est un 404" do
    design = create_design
    assert_difference -> { DesignVersion.count }, 1 do
      post "/api/v1/conception/versions", params: { design_id: design.id, name: "Avant la mare" }, headers: @auth_member
    end
    assert_response :created

    elsewhere = Project.create!(hub: @other_hub, name: "Catalan", kind: "design", creator: @admin, design_phase: "offer")
    post "/api/v1/conception/versions", params: { design_id: elsewhere.id }, headers: @auth
    assert_response :not_found
  end

  test "conceptio/settings : scope conceptio et admin du hub exigés" do
    patch "/api/v1/conceptio/settings", params: { section: "quotes" }, headers: @auth_member
    assert_response :forbidden
    assert_equal "insufficient_scope", code

    InterfaceGrant.find_or_create_by!(user: @admin, hub: @hub, interface: "conceptio")
    auth = token(@admin, scopes: %w[projecto conceptio])
    patch "/api/v1/conceptio/settings", params: { section: "nulle_part" }, headers: auth
    assert_response :unprocessable_content
    assert_equal "section_unknown", code
  end

  # ── Discussions ──────────────────────────────────────────────────────────

  test "pings : renommer, ajouter, quitter, répondre à un message" do
    third_party = hub_member("tiers-ping@exemple.be")
    conv = PingConversation.one_on_one(hub: @hub, users: [ @admin, @member ])
    first = conv.ping_messages.create!(creator: @member, body: "Salut")

    patch "/api/v1/pings/#{conv.id}/name", params: { name: "Verger" }, headers: @auth
    assert_response :success
    assert_equal "Verger", conv.reload.name

    post "/api/v1/pings/#{conv.id}/members", params: { user_id: third_party.id }, headers: @auth
    assert_response :success
    assert conv.ping_participants.exists?(user: third_party)

    post "/api/v1/pings/#{conv.id}/messages", params: { body: "Réponse", reply_to_id: first.id }, headers: @auth
    assert_response :created
    assert_equal first.id, PingMessage.find(json.dig("message", "id")).reply_to_id

    delete "/api/v1/pings/#{conv.id}/membership", headers: @auth
    assert_response :no_content
    assert_not conv.ping_participants.exists?(user: @admin)
  end

  test "pings : un non-admin n'ajoute pas quelqu'un qu'il ne peut pas pinguer" do
    unknown = hub_member("inconnu-ping@exemple.be")
    conv = PingConversation.one_on_one(hub: @hub, users: [ @admin, @member ])
    post "/api/v1/pings/#{conv.id}/members", params: { user_id: unknown.id }, headers: @auth_member
    assert_response :forbidden
    assert_equal "users_not_pingable", code
    assert_not conv.ping_participants.exists?(user: unknown)
  end

  test "messages de ping : corriger le sien, booster, retirer son boost ; pas le message d'un autre" do
    conv = PingConversation.one_on_one(hub: @hub, users: [ @admin, @member ])
    mine = conv.ping_messages.create!(creator: @member, body: "Brouillon")
    own = conv.ping_messages.create!(creator: @admin, body: "À moi")

    patch "/api/v1/pings/#{conv.id}/messages/#{mine.id}", params: { body: "Corrigé" }, headers: @auth_member
    assert_response :success
    assert_equal "Corrigé", mine.reload.body

    post "/api/v1/pings/#{conv.id}/messages/#{own.id}/boost", params: { content: "👍" }, headers: @auth_member
    assert_response :created
    boost = own.boosts.find_by!(booster: @member)

    delete "/api/v1/pings/#{conv.id}/messages/#{own.id}/boost", params: { boost_id: boost.id }, headers: @auth_member
    assert_response :success
    assert_not Boost.exists?(boost.id)

    patch "/api/v1/pings/#{conv.id}/messages/#{own.id}", params: { body: "Piraté" }, headers: @auth_member
    assert_response :forbidden
    delete "/api/v1/pings/#{conv.id}/messages/#{own.id}", headers: @auth_member
    assert_response :forbidden
    assert_equal "À moi", own.reload.body

    delete "/api/v1/pings/#{conv.id}/messages/#{mine.id}", headers: @auth_member
    assert_response :no_content
    assert_not PingMessage.exists?(mine.id)
  end

  test "salon : booster une ligne et retirer SON boost seulement" do
    channel = @project.install_tool!(kind: "campfire", creator: @admin).root_recording
    row = channel.recordable.lines.create!(creator: @admin, body: "Bonjour")

    post "/api/v1/recordings/#{channel.id}/lines/#{row.id}/boost", params: { content: "🌱" }, headers: @auth_member
    assert_response :created
    boost = row.boosts.find_by!(booster: @member)

    delete "/api/v1/recordings/#{channel.id}/lines/#{row.id}/boost", params: { boost_id: boost.id }, headers: @auth
    assert_response :forbidden
    assert Boost.exists?(boost.id)

    delete "/api/v1/recordings/#{channel.id}/lines/#{row.id}/boost", params: { boost_id: boost.id }, headers: @auth_member
    assert_response :success
    assert_not Boost.exists?(boost.id)
  end

  test "bots de salon : créer, mettre en pause, régénérer, supprimer ; un salon invisible est un 404" do
    channel = @project.install_tool!(kind: "campfire", creator: @admin).root_recording
    post "/api/v1/recordings/#{channel.id}/chatbots", params: { name: "Météo", service: "api" }, headers: @auth_member
    assert_response :created
    bot = Chatbot.find(json.dig("chatbot", "id"))
    former = json.dig("chatbot", "token")
    assert_equal bot.token, former

    patch "/api/v1/recordings/#{channel.id}/chatbots/#{bot.id}", params: { active: false }, headers: @auth_member
    assert_response :success
    assert_not bot.reload.active

    post "/api/v1/recordings/#{channel.id}/chatbots/#{bot.id}/regenerate", headers: @auth_member
    assert_response :success
    assert_not_equal former, bot.reload.token

    delete "/api/v1/recordings/#{channel.id}/chatbots/#{bot.id}", headers: @auth_member
    assert_response :no_content
    assert_not Chatbot.exists?(bot.id)

    private = Project.create!(hub: @hub, name: "Privé", kind: "circle", creator: @admin, access: "invite_only")
    private.project_memberships.find_or_create_by!(user: @admin)
    private_channel = private.install_tool!(kind: "campfire", creator: @admin).root_recording
    post "/api/v1/recordings/#{private_channel.id}/chatbots", params: { name: "X", service: "api" }, headers: @auth_member
    assert_response :not_found
  end

  # ── Calendrier et pointages ──────────────────────────────────────────────

  test "calendar/events pose l'événement dans l'Agenda du hub (calendrier unique) ; une cible hors liste se nomme" do
    @project.install_tool!(kind: "schedule", creator: @admin)
    assert_difference -> { ScheduleEntry.count }, 1 do
      post "/api/v1/calendar/events",
           params: { target_project_id: @project.id, event: { title: "Plantation", starts_at: "2026-11-20T09:00" } },
           headers: @auth_member
    end
    assert_response :created
    assert Recording.find(json.dig("recording", "id")).bucket.hq?, "composé depuis un projet, il vit dans l'Agenda du hub"

    private = Project.create!(hub: @hub, name: "Privé", kind: "circle", creator: @admin, access: "invite_only")
    post "/api/v1/calendar/events",
         params: { target_project_id: private.id, event: { title: "X", starts_at: "2026-11-20T09:00" } },
         headers: @auth_member
    assert_response :unprocessable_content
    assert_equal "no_project", code
  end

  test "timesheets : pointer ses heures, corriger SA ligne ; projet sans suivi du temps refusé" do
    @project.update!(time_tracking_enabled: true)
    post "/api/v1/timesheets", params: { project_id: @project.id, worked_on: "2026-10-01", hours: 3,
                                         description: "Taille" }, headers: @auth_member
    assert_response :created
    row = Recording.find(json.dig("recording", "id"))
    assert_equal @member.id, row.recordable.user_id

    # L'écran de correction relit SA ligne, phase comprise ; celle d'un autre est introuvable.
    row.recordable.update!(phase: "Plantation")
    get "/api/v1/timesheets/#{row.id}", headers: @auth_member
    assert_response :success
    read = json["timesheet"]
    assert_equal [ row.id, @project.id, "2026-10-01", 3.0, "billable", "Plantation", "Taille", false, true ],
                 [ read["id"], read.dig("project", "id"), read["worked_on"], read["hours"], read["nature"], read["phase"],
                   read["description"], read["kilometers_locked"], read["trashable"] ]
    get "/api/v1/timesheets/#{row.id}", headers: @auth
    assert_response :not_found

    patch "/api/v1/timesheets/#{row.id}", params: { hours: 4 }, headers: @auth_member
    assert_response :success
    assert_equal 4, row.recordable.reload.hours.to_i
    assert_equal "Taille", row.recordable.description, "un champ absent n'est pas effacé"

    patch "/api/v1/timesheets/#{row.id}", params: { hours: 9 }, headers: @auth
    assert_response :not_found

    @project.update!(time_tracking_enabled: false)
    post "/api/v1/timesheets", params: { project_id: @project.id, worked_on: "2026-10-01", hours: 1 }, headers: @auth_member
    assert_response :unprocessable_content
    assert_equal "time_tracking_disabled", code
  end

  # ── Contacto ─────────────────────────────────────────────────────────────

  test "contacto : créer avec étiquettes, corriger, supprimer ; sans grant, refusé" do
    InterfaceGrant.find_or_create_by!(user: @member, hub: @hub, interface: "contacto")
    auth = token(@member, scopes: %w[projecto contacto])

    post "/api/v1/contacto/contacts", params: { contact: { kind: "person", first_name: "Léa", last_name: "Lierre",
                                                           tag_list: "pépinière, client" } }, headers: auth
    assert_response :created
    contact = Contact.find(json["id"])
    assert_equal %w[client pépinière], contact.tags.map(&:name).sort

    patch "/api/v1/contacto/contacts/#{contact.id}", params: { contact: { phone: "0470" } }, headers: auth
    assert_response :success
    assert_equal "0470", contact.reload.phone

    delete "/api/v1/contacto/contacts/#{contact.id}", headers: auth
    assert_response :no_content
    assert_not Contact.exists?(contact.id)

    post "/api/v1/contacto/contacts", params: { contact: { last_name: "Sans grant" } }, headers: @auth_member
    assert_response :forbidden
    assert_equal "insufficient_scope", code
  end

  test "contacto : lire les fiches, en retrouver une par e-mail, et lister les doublons" do
    InterfaceGrant.find_or_create_by!(user: @member, hub: @hub, interface: "contacto")
    auth = token(@member, scopes: %w[contacto])
    former = Contact.create!(hub: @hub, kind: "person", first_name: "Lydie", last_name: "Lambot")
    stripe = Contact.create!(hub: @hub, kind: "person", first_name: "Lydie", last_name: "LAMBOT", email: "lc@example.org")
    elsewhere = Contact.create!(hub: @other_hub, kind: "person", first_name: "Lydie", last_name: "Lambot")

    get "/api/v1/contacto/contacts", params: { email: "LC@example.org" }, headers: auth
    assert_response :success
    assert_equal [ stripe.id ], json["contacts"].map { |c| c["id"] }

    get "/api/v1/contacto/contacts/#{stripe.id}", headers: auth
    assert_equal "lc@example.org", json["email"]
    get "/api/v1/contacto/contacts/#{elsewhere.id}", headers: auth
    assert_response :not_found

    get "/api/v1/contacto/contacts/duplicates", headers: auth
    assert_response :success
    group = json["groups"].find { |g| g["records"].any? { |f| f["id"] == former.id } }
    assert_equal [ former.id, stripe.id ], group["records"].map { |f| f["id"] }
    assert_equal [ "nom" ], group["reasons"]

    get "/api/v1/contacto/contacts/duplicates", headers: @auth_member
    assert_response :forbidden
  end

  test "contacto : l'accès My Semisto est un geste d'admin, et demande un e-mail" do
    InterfaceGrant.find_or_create_by!(user: @member, hub: @hub, interface: "contacto")
    InterfaceGrant.find_or_create_by!(user: @admin, hub: @hub, interface: "contacto")
    contact = Contact.create!(hub: @hub, kind: "person", first_name: "Sam", last_name: "Sans", email: nil)

    post "/api/v1/contacto/contacts/#{contact.id}/portal_access", headers: token(@member, scopes: %w[contacto])
    assert_response :forbidden

    post "/api/v1/contacto/contacts/#{contact.id}/portal_access", headers: token(@admin, scopes: %w[contacto])
    assert_response :unprocessable_content
    assert_equal "email_required", code
  end

  private

  def token(user, scopes: %w[projecto])
    { "Authorization" => "Bearer #{ApiToken.create!(user: user, hub: @hub, name: "t-#{user.id}-#{SecureRandom.hex(3)}",
                                                     scopes: scopes).raw_token}" }
  end

  def json = JSON.parse(response.body)
  def code = json.dig("error", "code")

  def hub_member(email)
    user = User.create!(email_address: email, password: "password", first_name: "Tiers", last_name: email.split("@").first)
    Membership.create!(user: user, hub: @hub, role: "member")
    user
  end

  # Un design `invite_only` dont @membre est membre ; @admin le coordonne.
  def create_design
    design = Project.create!(hub: @hub, name: "Jardin-forêt #{SecureRandom.hex(2)}", kind: "design",
                             creator: @admin, access: "invite_only", design_phase: "offer")
    design.project_memberships.find_or_create_by!(user: @member)
    design.conception_root(creator: @admin)
    design
  end

  # La coordinatrice : grant `conceptio`, membre d'AUCUN projet.
  def coordinator
    @coordinator ||= begin
      user = hub_member("coord-parite@exemple.be")
      InterfaceGrant.create!(user: user, hub: @hub, interface: "conceptio")
      user
    end
  end

  def compose(design, recordable)
    Recording.compose!(bucket: design, creator: @admin, recordable: recordable,
                       title: recordable.try(:name).presence || recordable.class.name)
  end
end
