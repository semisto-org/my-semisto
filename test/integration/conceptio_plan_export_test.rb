require "test_helper"
require "hexapdf"

# 7b.4-V1.x T10 (ISC-535/536 + solde 509) — l'export du plan, la 3D légère et
# l'activité de la fiche. Ce que ce banc tient : le PDF se TÉLÉCHARGE vraiment
# et se rouvre, la 3D ne s'invente pas de relief, et la fiche montre l'activité
# de la spine au lieu d'un second flux à maintenir.
class ConceptioPlanExportTest < ActionDispatch::IntegrationTest
  # Le specimen porte une espèce MESURÉE : depuis la décision 14 (2026-08-12),
  # l'onglet Temporel ne s'ouvre que pour un jardin dont une plante au moins a
  # ses années renseignées — sinon la vue simulerait sur des défauts de strate.
  def compose_specimen
    species = Plant::Species.create!(latin_name: "Malus domestica", common_names_fr: "Pommier",
                                     plant_type: "tree", maturity_years: 12, production_start_year: 5)
    palette = @design.install_tool!(kind: "palette", creator: @user).root_recording
    item = Recording.compose!(bucket: @design, creator: @user, parent: palette, title: "Pommier",
                              recordable: PaletteItem.new(name: "Malus domestica", common_name: "Pommier",
                                                          strata: "canopy", quantity: 4, status: "validated",
                                                          plant_species: species)).recordable
    patch = @concept_recording.children.active.where(recordable_type: "Patch").first
    Recording.compose!(bucket: @design, creator: @user, parent: patch, title: "Pommier",
                       recordable: PatchItem.new(palette_item_id: item.id, quantity: 4))
  end

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @user, hub: @hub).update!(role: "admin")
    InterfaceGrant.find_or_create_by!(user: @user, hub: @hub, interface: "conceptio")
    @design = Project.create!(hub: @hub, name: "Verger imprimé", kind: "design", creator: @user, access: "all_access")
    @concept_recording = @design.install_tool!(kind: "plan", creator: @user).root_recording
    @concept = @concept_recording.recordable
    @concept.update!(width_m: 40, height_m: 25)
    Recording.compose!(bucket: @design, creator: @user, parent: @concept_recording, title: "Verger",
                       recordable: Patch.new(name: "Verger", color: "#5b5781", state: "validated",
                                             vertices: [ [ 0.1, 0.1 ], [ 0.6, 0.1 ], [ 0.6, 0.6 ] ]))
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  test "le plan se télécharge en PDF et se rouvre" do
    get project_plan_pdf_path(@design)
    assert_response :success
    assert_equal "application/pdf", response.media_type
    assert_match(/attachment/, response.headers["Content-Disposition"])
    assert_match(/verger-imprime-plan\.pdf/, response.headers["Content-Disposition"])

    doc = HexaPDF::Document.new(io: StringIO.new(response.body))
    assert_equal 1, doc.pages.count
    contenu = doc.pages.first.contents.to_s
    assert_match "Verger", contenu, "le nom du projet est au cartouche"
  end

  # Le PDF est le document qu'on emmène planter : il doit porter les PLANTS, et
  # les plants posés par l'outil de placement sont enfants de leur patch, pas de
  # la scène. L'action ne ramassait que les enfants de la scène — un jardin
  # composé dans l'outil s'imprimait donc en parcelles vides.
  test "les plants placés dans un patch sont dessinés sur le plan imprimé" do
    patch = @concept_recording.children.active.where(recordable_type: "Patch").first
    item = compose_specimen.recordable.palette_item
    3.times do |i|
      Recording.compose!(bucket: @design, creator: @user, parent: patch, title: nil,
                         recordable: PlantMarker.new(number: i + 1, x: 0.2 + i * 0.1, y: 0.25,
                                                     palette_item: item, species_name: item.name))
    end

    get project_plan_pdf_path(@design)
    assert_response :success
    doc = HexaPDF::Document.new(io: StringIO.new(response.body))
    contenu = doc.pages.first.contents.to_s
    # Chaque plant est un disque rempli : sans marqueur, aucun `re`/courbe de
    # cercle ne suit la couleur de plantation. On compte les remplissages.
    assert_operator contenu.scan(/\bf\b/).size, :>=, 3,
      "trois plants placés, trois disques remplis sur le plan"
  end

  # Sur papier on ne survole pas : un point anonyme ne dit ni quel plant c'est,
  # ni quoi y planter. Le numéro est l'identité du plant, la légende la résout.
  test "le plan imprimé porte le NUMÉRO de chaque plant et la liste des espèces" do
    patch = @concept_recording.children.active.where(recordable_type: "Patch").first
    item = compose_specimen.recordable.palette_item
    3.times do |i|
      Recording.compose!(bucket: @design, creator: @user, parent: patch, title: nil,
                         recordable: PlantMarker.new(number: 41 + i, x: 0.2 + i * 0.1, y: 0.25,
                                                     palette_item: item, species_name: item.name))
    end

    get project_plan_pdf_path(@design)
    contenu = HexaPDF::Document.new(io: StringIO.new(response.body)).pages.first.contents.to_s
    [ "41", "42", "43" ].each { |n| assert_match n, contenu, "le plant n° #{n} porte son numéro" }
    assert_match "Plantation", contenu, "le cartouche porte la liste de plantation"
    # Les parenthèses sont échappées dans un flux PDF.
    assert_match(/Pommier \\\(3\\\)/, contenu, "l'espèce et son compte")
  end

  # Un plan ne refuse pas de s'imprimer pour un signe de ponctuation. Les fontes
  # Type1 standard n'ont ni espace insécable, ni point médian, ni flèche — or un
  # clavier français pose l'insécable tout seul avant « : » ou « ! ».
  test "un texte à l'espace insécable ne fait pas échouer l'impression" do
    @design.update!(name: "Coteau : sud → phase 1")
    @concept_recording.children.active.where(recordable_type: "Patch").first
                      .recordable.update!(name: "Verger · haut")

    get project_plan_pdf_path(@design)
    assert_response :success
    assert_equal "application/pdf", response.media_type
    contenu = HexaPDF::Document.new(io: StringIO.new(response.body)).pages.first.contents.to_s
    assert_match "Coteau", contenu
    assert_match "sud", contenu
  end

  test "sans scène calée, l'export refuse et le DIT" do
    @concept.update!(width_m: nil, height_m: nil)
    get project_plan_pdf_path(@design)

    assert_redirected_to project_conception_editor_path(@design)
    assert_equal I18n.t("conceptio.plan_pdf.uncalibrated"), flash[:alert]
  end

  test "le plan d'un design d'un autre hub ne s'exporte pas" do
    autre_user = users(:two)
    autre_hub = hubs(:catalunya)
    Membership.find_or_create_by!(user: autre_user, hub: autre_hub).update!(role: "admin")
    InterfaceGrant.find_or_create_by!(user: autre_user, hub: autre_hub, interface: "conceptio")

    sign_in_as autre_user
    post switch_hub_path(autre_hub)
    get project_plan_pdf_path(@design)
    assert_response :not_found
  end

  # ── ISC-536 — la 3D légère ────────────────────────────────────────────────
  test "sans relief chargé, la 3D le dit au lieu de rendre un cadre vide" do
    compose_specimen
    get project_conception_editor_path(@design, tab: "temporal")
    assert_response :success
    assert_select "[data-testid=relief-missing]"
    assert_select "[data-testid=relief-svg]", 0
  end

  test "avec un relief en cache, la 3D est servie — et la source est nommée" do
    compose_specimen
    @concept.update!(geo: { "anchor" => { "x" => 186_500, "y" => 113_000 },
                            "grid" => Array.new(9) { |r| Array.new(16) { |c| 150.0 + r * 0.4 + c * 0.2 } } })

    get project_conception_editor_path(@design, tab: "temporal")
    assert_select "[data-testid=relief-svg]"
    assert_select "[data-testid=relief-source]", text: /Géoportail wallon/
    assert_select "[data-testid=relief-missing]", 0
  end

  test "le relief part dans le payload tel que le cache l'a stocké" do
    grid = Array.new(9) { |r| Array.new(16) { |c| 150.0 + r + c } }
    @concept.update!(geo: { "grid" => grid })
    scene = TemporalScene.new(concept: @concept.reload, patch_recordings: [], items_by_patch: {}, horizon: 15)

    assert_equal grid, scene.to_payload[:relief], "la 3D extrude le cache LiDAR, elle ne le recalcule pas"
  end

  # ── ISC-509 (solde) — l'activité sur la page de l'outil ───────────────────
  test "la page de l'outil montre l'activité de la spine" do
    board = @design.install_tool!(kind: "message_board", creator: @user).root_recording
    message = Recording.compose!(bucket: @design, creator: @user, parent: board, recordable: Message.new,
                                 title: "Compte-rendu de visite")
    # `compose!` ne journalise pas : les Events naissent des gestes d'interface.
    Event.create!(action: "created", bucket_id: @design.id, actor: @user, target: message)

    get conception_tool_path(@design, creator: @user)
    assert_response :success
    assert_select "[data-testid=design-activity]"
    assert_select "[data-testid=design-activity-feed]"
    assert_match "Compte-rendu de visite", response.body
  end

  test "un design sans activité le dit sans mentir" do
    get conception_tool_path(@design, creator: @user)
    assert_select "[data-testid=design-activity]", text: /Rien ne s'est encore passé/
  end
end
