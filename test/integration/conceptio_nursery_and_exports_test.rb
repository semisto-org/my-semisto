require "test_helper"
require "zip"

# 7b.4-V1 T4b (ISC-491/492) — le drawer « Ajouter depuis la pépinière »
# (recherche catalogue, ajout avec défauts raisonnés, jamais « Nursery » dans
# l'UI) et les exports tableur (xlsx re-parsé : nombres EN nombres ; csv ;
# liste de plantation par patch).
class ConceptioNurseryAndExportsTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @user, hub: @hub).update!(role: "admin")
    InterfaceGrant.find_or_create_by!(user: @user, hub: @hub, interface: "conceptio")
    @design = Project.create!(hub: @hub, name: "Jardin-forêt Dupont", kind: "design", creator: @user, access: "all_access")
    @scene = Recording.compose!(bucket: @design, creator: @user,
                                recordable: Concept.new(width_m: 10, height_m: 10), title: "Concept")
    Tool.create!(project: @design, kind: "plan", root_recording: @scene, position: 99)

    @species = Plant::Species.create!(latin_name: "Malus domestica", common_names_fr: "Pommier commun",
                                      plant_type: "tree", edible_rating: 5)
    @variety = Plant::Variety.create!(latin_name: "Reinette grise", species: @species)

    sign_in_as @user
    post switch_hub_path(@hub)
  end

  test "the nursery drawer searches the catalogue and lists species and varieties" do
    get conception_nursery_path(design_id: @design.id, q: "malus")
    assert_response :success
    assert_select "turbo-frame#nursery-results"
    assert_select "[data-testid=nursery-result]", minimum: 2
    assert_select "[data-testid=nursery-add-species-#{@species.id}]"
    assert_select "[data-testid=nursery-add-variety-#{@variety.id}]"
    assert_select "span", text: "Malus domestica 'Reinette grise'"

    get conception_nursery_path(design_id: @design.id, q: "m")
    assert_select "p", text: "Tape au moins 2 caractères pour chercher le catalogue."
  end

  test "adding a variety composes a reasoned palette item under the palette tool" do
    assert_nil @design.tools.find_by(kind: "palette")
    assert_difference -> { PaletteItem.count }, 1 do
      post conception_nursery_path, params: { design_id: @design.id, variety_id: @variety.id }
    end
    item = PaletteItem.last
    assert_equal "Malus domestica 'Reinette grise'", item.name # jamais le cultivar nu
    assert_equal "Pommier commun", item.common_name
    assert_equal "canopy", item.strata # plant_type tree → canopée
    assert item.proposed?
    assert_equal @variety.id, item.variety_id
    palette_root = @design.reload.tools.find_by(kind: "palette").root_recording
    assert_equal palette_root.id, item.recording.parent_id, "l'item rejoint l'outil palette du projet"
    # #1323 (ISC-1361) — la ligne ajoutée se désigne à l'arrivée (`new_id`).
    assert_redirected_to project_conception_editor_path(@design, tab: "palette", new_id: item.recording.id)
  end

  test "l'ajout depuis le tiroir revient à la même vue, au même filtre, sur la ligne ajoutée" do
    post conception_nursery_path, params: { design_id: @design.id, species_id: @species.id,
                                            view: "supply", back_q: "malus", strata: [ "canopy" ] }
    item = PaletteItem.last
    assert_redirected_to project_conception_editor_path(@design, tab: "palette", view: "supply", q: "malus",
                                                        strata: [ "canopy" ], new_id: item.recording.id)
    follow_redirect!
    assert_select "[data-testid=palette-row-new]"
  end

  test "adding the same variety twice is refused politely" do
    post conception_nursery_path, params: { design_id: @design.id, variety_id: @variety.id }
    assert_no_difference -> { PaletteItem.count } do
      post conception_nursery_path, params: { design_id: @design.id, variety_id: @variety.id }
    end
    assert_equal "Ce specimen est déjà dans la palette.", flash[:notice]
  end

  test "adding a bare species works too" do
    assert_difference -> { PaletteItem.count }, 1 do
      post conception_nursery_path, params: { design_id: @design.id, species_id: @species.id }
    end
    item = PaletteItem.last
    assert_equal "Malus domestica", item.name
    assert_nil item.variety_id
    assert_equal "canopy", item.strata

    # ET IL EST RATTACHÉ. Une espèce choisie DANS le catalogue en ressortait en
    # texte libre : `catalogued?` faux et toute la fiche botanique à « — »
    # (rusticité, exposition, besoin en eau, racines, fonctions), alors que ces
    # champs vivent précisément sur `plant_species`. Le designer payait la fiche
    # entière pour avoir choisi l'espèce plutôt qu'un de ses cultivars.
    assert_equal @species.id, item.species_id
    assert item.catalogued?, "une espèce du catalogue est rattachée au catalogue"
    assert_equal @species, item.species, "la lecture botanique doit résoudre l'espèce"
    assert_equal 5, item.species.edible_rating
  end

  test "la même espèce ne rentre pas deux fois" do
    post conception_nursery_path, params: { design_id: @design.id, species_id: @species.id }
    # La garde de doublon ne portait que sur la variété : la même espèce pouvait
    # entrer autant de fois qu'on cliquait.
    assert_no_difference -> { PaletteItem.count } do
      post conception_nursery_path, params: { design_id: @design.id, species_id: @species.id }
    end
    assert_equal "Ce specimen est déjà dans la palette.", flash[:notice]
  end

  test "la tâche de rattachement relie par nom latin STRICT, et rejouée ne fait rien" do
    orphelin = Recording.compose!(bucket: @design, creator: @user,
                                  recordable: PaletteItem.new(name: "Malus domestica", strata: "canopy"),
                                  title: "Pommier").recordable
    libre = Recording.compose!(bucket: @design, creator: @user,
                               recordable: PaletteItem.new(name: "Plante du jardin de mémé", strata: "herbaceous"),
                               title: "Mémé").recordable

    # Les tâches ne sont pas chargées dans l'environnement de test : on les charge
    # une fois, sinon `invoke` lève « Don't know how to build task ».
    Rails.application.load_tasks unless Rake::Task.task_defined?("conceptio:link_palette_species")
    ENV["APPLY"] = "1"
    Rake::Task["conceptio:link_palette_species"].reenable
    capture_io { Rake::Task["conceptio:link_palette_species"].invoke }

    assert_equal @species.id, orphelin.reload.species_id
    assert_nil libre.reload.species_id,
      "un specimen hors catalogue reste hors catalogue — un lien inventé ferait lire la fiche d'une AUTRE plante"

    # Rejouée : plus rien à faire, et rien de cassé.
    Rake::Task["conceptio:link_palette_species"].reenable
    assert_no_changes -> { orphelin.reload.species_id } do
      capture_io { Rake::Task["conceptio:link_palette_species"].invoke }
    end
  ensure
    ENV.delete("APPLY")
  end

  # ── Décision 11 — la fusion des doublons de palette ──────────────────────
  #
  # La garde anti-doublon du tiroir est arrivée APRÈS l'import legacy : 26 paires
  # de production portent le même nom dans le même projet. Ce banc tient ce que
  # la fusion promet (une ligne, quantités additionnées, aucun orphelin) ET ses
  # deux refus — parce qu'une fusion abusive efface une décision de designer.
  def compose_item(nom, **attrs)
    Recording.compose!(bucket: @design, creator: @user, title: nom,
                       recordable: PaletteItem.new(name: nom, strata: "shrub", **attrs))
  end

  def run_merge(apply: true)
    Rails.application.load_tasks unless Rake::Task.task_defined?("conceptio:merge_palette_duplicates")
    ENV["APPLY"] = apply ? "1" : nil
    Rake::Task["conceptio:merge_palette_duplicates"].reenable
    capture_io { Rake::Task["conceptio:merge_palette_duplicates"].invoke }
  ensure
    ENV.delete("APPLY")
  end

  test "deux lignes du même nom fusionnent en une, quantités additionnées, sans orphelin" do
    garde = compose_item("Betula pendula", quantity: 12, supplier: "Pépinière du Bocage")
    # Casse différente : c'est la même plante (cf. décision 10), et le doublon
    # porte une information que le survivant n'a pas — elle doit être reprise.
    doublon = compose_item("betula pendula", quantity: 30, conditioning: "Godet 9 cm")
    patch = Recording.compose!(bucket: @design, creator: @user, parent: @scene, title: "Haie",
                               recordable: Patch.new(name: "Haie", vertices: [ [ 0, 0 ], [ 1, 0 ], [ 1, 1 ] ]))
    ligne = Recording.compose!(bucket: @design, creator: @user, parent: patch, title: nil,
                               recordable: PatchItem.new(palette_item: doublon.recordable, quantity: 30))

    run_merge

    assert_equal 1, @design.recordings.active.where(recordable_type: "PaletteItem").count
    assert_equal 42, garde.recordable.reload.quantity, "12 + 30"
    assert_equal "Pépinière du Bocage", garde.recordable.supplier, "la saisie du survivant n'est jamais écrasée"
    assert_equal "Godet 9 cm", garde.recordable.conditioning, "le champ vide se remplit depuis le doublon"
    assert_equal garde.recordable_id, ligne.recordable.reload.palette_item_id,
      "la ligne de composition suit le survivant — sinon le plan pointe une plante à la corbeille"
    assert_equal "trashed", doublon.reload.status, "le doublon part à la corbeille, pas à la destruction"

    # Rejouée : plus rien à fusionner.
    assert_no_changes -> { garde.recordable.reload.quantity } do
      run_merge
    end
  end

  test "le survivant est la ligne rattachée au catalogue, même si elle est plus récente" do
    libre = compose_item("Ribes nigrum", quantity: 5)
    catalogue = compose_item("Ribes nigrum", quantity: 7, plant_species: @species)

    run_merge

    assert_equal "active", catalogue.reload.status, "la ligne rattachée survit"
    assert_equal "trashed", libre.reload.status
    assert_equal 12, catalogue.recordable.reload.quantity
  end

  test "deux strates différentes ne sont pas un doublon — la fusion refuse et le dit" do
    a = compose_item("Rubus idaeus", quantity: 3)
    b = Recording.compose!(bucket: @design, creator: @user, title: "Rubus idaeus",
                           recordable: PaletteItem.new(name: "Rubus idaeus", strata: "herbaceous", quantity: 4))

    sortie, = run_merge

    assert_equal "active", a.reload.status
    assert_equal "active", b.reload.status
    assert_match(/strates différentes/, sortie)
  end

  test "une ligne écartée et l'autre retenue : la fusion refuse (quelqu'un a tranché)" do
    a = compose_item("Prunus spinosa", quantity: 3, status: "validated")
    b = compose_item("Prunus spinosa", quantity: 4, status: "discarded")

    sortie, = run_merge

    assert_equal "active", a.reload.status
    assert_equal "active", b.reload.status
    assert_match(/écartée/, sortie)
  end

  # ── La restitution des cultivars perdus à l'import ───────────────────────
  #
  # Le rapport de fusion a révélé six « Rubus idaeus » identiques sur Daverdisse
  # qui étaient, dans l'ancienne app, cinq cultivars nommés. Ce banc tient les
  # deux voies de restitution — le lien au catalogue quand il existe, le nom
  # latin complet sinon — et l'idempotence.
  def legacy_ref!(item, legacy_id)
    LegacyRef.create!(legacy_table: "design_project_palette_items", legacy_id: legacy_id.to_s,
                      new_type: "PaletteItem", new_id: item.id)
  end

  def run_restore
    Rails.application.load_tasks unless Rake::Task.task_defined?("conceptio:restore_palette_varieties")
    ENV["APPLY"] = "1"
    Rake::Task["conceptio:restore_palette_varieties"].reenable
    capture_io { Rake::Task["conceptio:restore_palette_varieties"].invoke }
  ensure
    ENV.delete("APPLY")
  end

  test "un cultivar du catalogue est RATTACHÉ, pas recopié en texte" do
    espece = Plant::Species.create!(latin_name: "Rubus idaeus", common_names_fr: "Framboisier")
    variete = Plant::Variety.create!(latin_name: "Rubus idaeus 'Fallgold'", species: espece)
    item = Recording.compose!(bucket: @design, creator: @user, title: "Framboisier",
                              recordable: PaletteItem.new(name: "Rubus idaeus", strata: "shrub",
                                                          plant_species: espece)).recordable
    legacy_ref!(item, 479) # → Fallgold

    run_restore

    assert_equal variete.id, item.reload.variety_id, "le lien vaut mieux que le texte : il ouvre la fiche"
  end

  test "un cultivar absent du catalogue s'écrit dans le nom latin complet" do
    espece = Plant::Species.create!(latin_name: "Rubus idaeus", common_names_fr: "Framboisier")
    item = Recording.compose!(bucket: @design, creator: @user, title: "Framboisier",
                              recordable: PaletteItem.new(name: "Rubus idaeus", strata: "shrub",
                                                          plant_species: espece)).recordable
    legacy_ref!(item, 499) # → Glen Dee, pas au catalogue

    run_restore

    assert_equal "Rubus idaeus 'Glen Dee'", item.reload.name
    assert_equal espece.id, item.species_id, "le specimen garde son espèce"

    # Rejouée : le specimen porte déjà son cultivar, on n'y touche plus.
    assert_no_changes -> { item.reload.name } do
      run_restore
    end
  end

  test "no Conceptio surface ever says « Nursery » (D14)" do
    # Epic #1014, Phase 4 : les vues de l'éditeur ont déménagé en
    # `app/views/projects/conception_editors/`. Sans elles ici, le balayage
    # cesserait de couvrir exactement l'écran où le drawer « pépinière » vit.
    surfaces = Dir[Rails.root.join("app/views/conceptio/**/*.erb")] +
               Dir[Rails.root.join("app/views/projects/conception_editors/**/*.erb")]
    offenders = surfaces.select { |f| File.read(f).match?(/Nursery/) }
    assert_empty offenders, "libellé « pépinière » partout (D14)"
    conceptio_block = File.read(Rails.root.join("config/locales/views.fr.yml"))[/^  conceptio:.*?(?=^  \w)/m].to_s
    assert_no_match(/Nursery/, conceptio_block)
  end

  def compose_palette_line(quantity: 45)
    item = Recording.compose!(bucket: @design, creator: @user,
                              recordable: PaletteItem.new(name: "Ribes nigrum", common_name: "Cassissier",
                                                          strata: "shrub", target_density: 0.5, unit_price_cents: 1850),
                              title: "Cassissier")
    patch = Recording.compose!(bucket: @design, creator: @user, parent: @scene,
                               recordable: Patch.new(name: "Verger", vertices: [ [ 0, 0 ], [ 1, 0 ], [ 1, 1 ], [ 0, 1 ] ]),
                               title: "Verger")
    Recording.compose!(bucket: @design, creator: @user, parent: patch,
                       recordable: PatchItem.new(palette_item: item.recordable, quantity:), title: nil)
    item
  end

  test "the xlsx export carries typed numbers — re-parsed from the sheet (ISC-492)" do
    compose_palette_line
    get project_palette_export_path(@design, format: :xlsx, view: "supply")
    assert_response :success
    assert_equal "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet", response.media_type

    sheet = nil
    Zip::File.open_buffer(StringIO.new(response.body)) do |zip|
      sheet = zip.read("xl/worksheets/sheet1.xml")
    end
    doc = Nokogiri::XML(sheet)
    doc.remove_namespaces!
    # Rangée 2, colonne du prix (Fournisseur=B… : name A, supplier B, availability C, unit_price D).
    price_cell = doc.at_xpath("//row[2]/c[4]")
    assert_includes [ nil, "n" ], price_cell["t"], "le prix est une cellule NUMÉRIQUE, pas une chaîne (anti-critère NaN)"
    assert_equal "18.5", price_cell.at_xpath("v").text
  end

  test "the csv export follows the current view, filters applied, plain numbers" do
    # 12 prévus, 45 composés : deux nombres DIFFÉRENTS côte à côte — une valeur
    # partagée laisserait passer une colonne qui recopie sa voisine (issue #1058).
    compose_palette_line.recordable.update!(quantity: 12)
    Recording.compose!(bucket: @design, creator: @user,
                       recordable: PaletteItem.new(name: "Symphytum officinale", common_name: "Consoude", strata: "herbaceous"),
                       title: "Consoude")

    get project_palette_export_path(@design, format: :csv, view: "quantities", q: "cassissier")
    assert_response :success
    rows = CSV.parse(response.body)
    assert_equal [ "Nom commun", "Strate", "Densité cible (/m²)", "Espacement (cm)", "Surface assignée (m²)",
                   "Prévu (plants)", "Quantité (plants)" ], rows.first
    assert_equal 2, rows.size, "le filtre q s'applique à l'export"
    assert_equal [ "Cassissier", "Arbustive", "0.5", "141", "100.0", "12", "45" ], rows.last
  end

  # Le tableur qu'on ouvre chez le client doit pouvoir SOMMER la colonne : un
  # « 12 » en chaîne est l'anti-critère de l'ISC-492 (le `NaN` du prototype).
  # `value_for` retombe sur `item.public_send(key)` pour `quantity` — c'est ce
  # repli qu'on mesure ici, sur la table typée que les deux formats sérialisent.
  test "la table de l'exporteur porte le prévu en entier, AVANT le composé (issue #1058)" do
    compose_palette_line.recordable.update!(quantity: 12)
    lignes = @design.recordings.active.where(recordable_type: "PaletteItem").to_a
    exporteur = PaletteExporter.new(view: "quantities", rows: lignes,
                                    assigned: PlantedQuantities.for(@design.reload))

    assert_equal "Prévu (plants)", exporteur.headers[5]
    assert_equal "Quantité (plants)", exporteur.headers[6]
    valeurs = exporteur.table.first
    assert_instance_of Integer, valeurs[5]
    assert_equal 12, valeurs[5]
    assert_equal 45, valeurs[6], "le composé reste le composé — le prévu ne s'y ajoute pas"
  end

  test "the planting list exports one row per composition line" do
    compose_palette_line(quantity: 45)
    get project_planting_export_path(@design, format: :csv)
    rows = CSV.parse(response.body)
    # #1324 — « Houppier attendu (m) » suit les numéros : les deux colonnes
    # décrivent les plants POSÉS, et les deux restent vides tant qu'on n'a rien posé.
    assert_equal [ "Patch", "État", "Nom commun", "Nom latin", "Strate", "Quantité (plants)",
                   "Numéros au plan", "Houppier attendu (m)", "Densité (/m²)", "Surface patch (m²)" ], rows.first
    # Rien de placé : la colonne reste vide plutôt que d'inventer des numéros.
    assert_equal [ "Verger", "Esquisse", "Cassissier", "Ribes nigrum", "Arbustive", "45", nil, nil, "0.45", "100.0" ], rows.last
  end

  # Le plan imprimé numérote chaque plant (ISC-564). Sans la même colonne ici,
  # les deux documents qu'on emmène ensemble au chantier ne se recoupent pas.
  test "la liste de plantation porte les numéros des plants placés" do
    item = compose_palette_line(quantity: 45).recordable
    patch = @scene.children.active.where(recordable_type: "Patch").first
    # Deux séries : 3 à 7 d'un tenant, puis 12 et 14 isolés — on doit lire les
    # trous, c'est ce qu'on cherche en comparant le papier au terrain.
    [ 3, 4, 5, 6, 7, 12, 14 ].each do |n|
      Recording.compose!(bucket: @design, creator: @user, parent: patch, title: nil,
                         recordable: PlantMarker.new(number: n, x: 0.2, y: 0.2 + n / 100.0, palette_item: item))
    end

    get project_planting_export_path(@design, format: :csv)
    ligne_csv = CSV.parse(response.body).last
    assert_equal "3–7, 12, 14", ligne_csv[6]
  end

  # #1059 (ISC-949/950) — CE TEST A CHANGÉ DE SENS, ET C'EST LE SUJET DE L'ISSUE.
  #
  # Il disait « exports of an out-of-reach design are 404 » pour un porteur du
  # grant non-membre. Depuis le 2026-09-03, ce chantier n'est plus hors de portée :
  # le grant `conceptio` est le droit de coordination de l'équipe design, et il
  # ouvre EN LECTURE les chantiers du hub. Ce qui reste fermé est l'ÉCRITURE.
  #
  # La ligne de partage passe donc entre `get` (l'export, une lecture) et `post`
  # (l'ajout depuis la pépinière, une écriture) — et c'est exactement la ligne
  # qu'ISC-950 demande de tenir.
  test "un chantier coordonné s'exporte mais ne se garnit pas" do
    Membership.find_or_create_by!(user: @user, hub: @hub).update_column(:role, "member")
    autre = Project.create!(hub: @hub, name: "Fermé", kind: "design", creator: users(:two), access: "invite_only")

    get project_palette_export_path(autre, format: :csv)
    assert_response :success, "la coordination lit — l'export est une lecture (ISC-949)"

    assert_no_difference -> { PaletteItem.count } do
      post conception_nursery_path, params: { design_id: autre.id, species_id: @species.id }
    end
    assert_not response.successful?, "la coordination n'écrit pas (ISC-950)"
    assert_equal I18n.t("conceptio.editor.roles.coordination_read_only"), flash[:alert]
  end

  test "sans grant, le même chantier reste introuvable — 404, jamais un refus" do
    etranger = User.create!(email_address: "etranger.export@terranova.test", password: "password", full_name: "Éric Étranger")
    Membership.create!(user: etranger, hub: @hub, role: "member")
    autre = Project.create!(hub: @hub, name: "Fermé", kind: "design", creator: users(:two), access: "invite_only")

    sign_in_as etranger
    post switch_hub_path(@hub)
    get project_palette_export_path(autre, format: :csv)
    assert_response :not_found
  end

  # ══ #1323 (ISC-1357→1362) — CRÉER LA FICHE QUI MANQUE, SANS QUITTER L'ÉCRAN ══
  #
  # Le tiroir ne trouvait rien et s'arrêtait là : « aucun résultat », point.
  # C'est pourtant le moment exact où le designer a l'information en main.

  test "le bouton du tiroir dit ce qu'il fait — le catalogue, pas la pépinière" do
    get project_conception_editor_path(@design, tab: "palette")
    assert_response :success
    assert_select "[data-testid=add-from-nursery]", text: "Ajouter une espèce ou variété"
  end

  test "une recherche SANS résultat ouvre la porte, et elle reprend la saisie" do
    get conception_nursery_path(design_id: @design.id, q: "Diospyros kaki")
    assert_response :success
    assert_select "[data-testid=nursery-create]", text: /Aucune fiche pour « Diospyros kaki »/
    assert_select "[data-testid=nursery-create-species]", text: "Créer l'espèce « Diospyros kaki »"
    assert_select "[data-testid=nursery-create-variety]", text: "Créer la variété « Diospyros kaki »"
  end

  # « Un résultat proche mais pas le bon » est le MÊME mur : l'espèce est là, le
  # cultivar manque. La porte reste donc ouverte même quand la recherche trouve.
  test "avec des résultats, la porte reste ouverte — et la variété part de l'espèce trouvée" do
    get conception_nursery_path(design_id: @design.id, q: "Malus domestica")
    assert_response :success
    assert_select "[data-testid=nursery-result]", minimum: 1
    assert_select "[data-testid=nursery-create-species]", text: "Créer une espèce"
    lien = css_select("[data-testid=nursery-create-variety]").first["href"]
    assert_includes lien, "species_id=#{@species.id}", "l'espèce trouvée pré-remplit la création de variété"
  end

  test "le formulaire d'espèce arrive dans la frame, pré-rempli de la saisie" do
    get new_conception_catalogue_path(design_id: @design.id, kind: "species", q: "Diospyros kaki", view: "supply")
    assert_response :success
    assert_select "turbo-frame#catalogue-modal"
    assert_select "dialog[data-testid=catalogue-modal]"
    assert_select "[data-testid=catalogue-latin-name][value='Diospyros kaki']"
    # Le genre se déduit du binôme — « Diospyros kaki » → « Diospyros ».
    assert_select "[data-testid=catalogue-genus][value='Diospyros']", count: 1
    assert_select "[data-testid=catalogue-submit]"
  end

  test "créer une espèce la met au catalogue, l'ajoute à la palette, et le dit" do
    assert_difference [ -> { Plant::Species.count }, -> { PaletteItem.count },
                        -> { Event.where(action: "planto.created").count } ], 1 do
      post conception_catalogue_path, params: {
        design_id: @design.id, kind: "species", view: "quantities", back_q: "kaki",
        species: { latin_name: "Diospyros kaki", common_names_fr: "Plaqueminier", plant_type: "tree", genus_name: "Diospyros" }
      }
    end

    espece = Plant::Species.find_by!(latin_name: "Diospyros kaki")
    assert_equal "Diospyros", espece.genus.latin_name, "le genre absent est créé, pas refusé"
    item = PaletteItem.last
    assert_equal espece.id, item.species_id
    assert_equal "Diospyros kaki", item.name
    assert_equal "Plaqueminier", item.common_name
    assert_equal "canopy", item.strata, "la strate se déduit du port (tree → canopée)"
    assert_equal item.display_name, item.recording.title, "le titre du recording porte le display_name"

    evenement = Event.where(action: "planto.created").order(:id).last
    assert_equal espece, evenement.target
    assert_equal @user.id, evenement.actor_id, "la trace porte l'acteur — c'est ce qui remplace le grant"
    assert_equal "palette", evenement.details["from"]
    assert_equal @design.id, evenement.details["design_id"]

    assert_redirected_to project_conception_editor_path(@design, tab: "palette", view: "quantities",
                                                        q: "kaki", new_id: item.recording.id)
    follow_redirect!
    # Le flash nomme le specimen comme le fait tout le reste de l'app : son
    # `display_name` (nom commun d'abord), celui-là même que porte le recording.
    assert_equal "« Plaqueminier » est créé et ajouté à la palette.", flash[:notice]
    assert_select "[data-testid=palette-row-new]"
    assert_select "[data-testid=palette-new-complete]"
  end

  test "un nom latin déjà pris ne fait pas de doublon — 422, et la fiche existante proposée" do
    assert_no_difference -> { Plant::Species.count } do
      post conception_catalogue_path, params: {
        design_id: @design.id, kind: "species",
        species: { latin_name: "malus DOMESTICA", plant_type: "tree" }
      }
    end
    assert_response :unprocessable_content
    assert_match "catalogue-duplicate", response.body
    assert_match "Malus domestica", response.body
    assert_match "L&#39;ajouter à la palette ?", response.body

    # Et le bouton proposé fait EXACTEMENT le geste du tiroir.
    assert_difference -> { PaletteItem.count }, 1 do
      post conception_nursery_path, params: { design_id: @design.id, species_id: @species.id }
    end
  end

  test "créer une variété la rattache à l'espèce trouvée et l'ajoute à la palette" do
    assert_difference [ -> { Plant::Variety.count }, -> { PaletteItem.count } ], 1 do
      post conception_catalogue_path, params: {
        design_id: @design.id, kind: "variety",
        variety: { species_id: @species.id, latin_name: "Robijn", common_names_fr: "Pomme Robijn" }
      }
    end
    variete = Plant::Variety.find_by!(latin_name: "Robijn")
    assert_equal @species.id, variete.species_id
    item = PaletteItem.last
    assert_equal variete.id, item.variety_id
    assert_equal @species.id, item.species_id
    assert_equal "Malus domestica 'Robijn'", item.name, "jamais le cultivar nu"
    trace = Event.where(action: "planto.created").order(:id).last
    assert_equal variete, trace.target, "la trace vise la VARIÉTÉ créée"
    assert_equal "palette", trace.details["from"]
  end

  test "le même cultivar sur la même espèce est refusé — 422, avec l'ajout proposé" do
    assert_no_difference -> { Plant::Variety.count } do
      post conception_catalogue_path, params: {
        design_id: @design.id, kind: "variety",
        variety: { species_id: @species.id, latin_name: "reinette GRISE" }
      }
    end
    assert_response :unprocessable_content
    assert_match "catalogue-duplicate", response.body
    assert_match "Reinette grise", response.body
  end

  test "sans espèce en main, la modale variété cherche d'abord — et sait enchaîner" do
    get new_conception_catalogue_path(design_id: @design.id, kind: "variety", q: "Robijn", sq: "malus")
    assert_response :success
    # La frappe ne recharge que les candidates : le champ de recherche garde le focus.
    assert_select "turbo-frame#catalogue-species-results [data-testid=catalogue-species-pick-#{@species.id}]"
    assert_select "form[data-turbo-frame=catalogue-species-results] [data-testid=catalogue-species-search]"
    assert_select "[data-testid=catalogue-variety-form]", count: 0
    lien = css_select("[data-testid=catalogue-species-missing]").first["href"]
    assert_includes lien, "then=variety"
    assert_includes lien, "cultivar=Robijn"
  end

  # ISC-1360 — LA CHAÎNE : l'espèce n'existait pas non plus. On la crée d'abord,
  # et la modale REVIENT au cultivar, l'espèce déjà en main — sans avoir ajouté
  # l'espèce seule à la palette : c'est la variété qui y entrera, avec elle.
  test "créer l'espèce depuis le détour d'une variété revient au cultivar, espèce en main" do
    get new_conception_catalogue_path(design_id: @design.id, kind: "species", q: "Diospyros kaki",
                                      then: "variety", cultivar: "Fuyu")
    assert_response :success
    assert_select "[data-testid=catalogue-then-variety]", text: /Fuyu/
    assert_select "[data-testid=catalogue-species-form] input[name=then][value=variety]", count: 1
    assert_select "[data-testid=catalogue-species-form] input[name=cultivar][value=Fuyu]", count: 1

    assert_difference [ -> { Plant::Species.count }, -> { Event.where(action: "planto.created").count } ], 1 do
      assert_no_difference -> { PaletteItem.count } do
        post conception_catalogue_path, params: {
          design_id: @design.id, kind: "species", then: "variety", cultivar: "Fuyu", view: "supply",
          species: { latin_name: "Diospyros kaki", plant_type: "tree", genus_name: "Diospyros" }
        }
      end
    end
    assert_response :success
    assert_equal Mime[:turbo_stream], response.media_type
    espece = Plant::Species.find_by!(latin_name: "Diospyros kaki")
    assert_select "[data-testid=catalogue-chained]", text: /Diospyros kaki/
    assert_select "[data-testid=catalogue-parent-species]", text: "Diospyros kaki"
    assert_select "[data-testid=catalogue-cultivar][value=Fuyu]", count: 1
    assert_select "[data-testid=catalogue-variety-form] input[name='variety[species_id]'][value='#{espece.id}']", count: 1

    # Et le cultivar entre, rattaché à l'espèce qu'on vient de créer.
    assert_difference [ -> { Plant::Variety.count }, -> { PaletteItem.count } ], 1 do
      post conception_catalogue_path, params: {
        design_id: @design.id, kind: "variety", view: "supply",
        variety: { species_id: espece.id, latin_name: "Fuyu" }
      }
    end
    item = PaletteItem.last
    assert_equal espece.id, item.species_id
    assert_equal "Diospyros kaki 'Fuyu'", item.name
    assert_redirected_to project_conception_editor_path(@design, tab: "palette", view: "supply", new_id: item.recording.id)
  end

  # ISC-1362 — la garde est le RÔLE ÉDITEUR DU DESIGN, pas le grant `planto` :
  # l'utilisateur de ce banc n'a AUCUN grant `planto` et crée sans encombre
  # (tests ci-dessus). Ce qui reste fermé, c'est l'écriture sur un chantier
  # qu'on ne fait que coordonner.
  test "un coordinateur non membre ne voit pas la porte et ne la force pas" do
    Membership.find_or_create_by!(user: @user, hub: @hub).update_column(:role, "member")
    autre = Project.create!(hub: @hub, name: "Fermé", kind: "design", creator: users(:two), access: "invite_only")

    get conception_nursery_path(design_id: autre.id, q: "Diospyros kaki")
    assert_response :success
    assert_select "[data-testid=nursery-create]", count: 0

    assert_no_difference [ -> { Plant::Species.count }, -> { PaletteItem.count } ] do
      post conception_catalogue_path, params: {
        design_id: autre.id, kind: "species", species: { latin_name: "Diospyros kaki", plant_type: "tree" }
      }
    end
    assert_not response.successful?
    assert_equal I18n.t("conceptio.editor.roles.coordination_read_only"), flash[:alert]
  end

  test "sans grant, la modale d'un chantier hors de portée reste introuvable" do
    etranger = User.create!(email_address: "etranger.catalogue@terranova.test", password: "password", full_name: "Éric Étranger")
    Membership.create!(user: etranger, hub: @hub, role: "member")
    autre = Project.create!(hub: @hub, name: "Fermé", kind: "design", creator: users(:two), access: "invite_only")

    sign_in_as etranger
    post switch_hub_path(@hub)
    get new_conception_catalogue_path(design_id: autre.id, kind: "species", q: "Diospyros kaki")
    assert_response :not_found
  end
end
