require "test_helper"

# 7b.4-V1 T4 (ISC-489/490 + cohérence 497) — l'onglet Palette de l'éditeur :
# 5 vues, colonnes botaniques LUES de Planto (jamais copiées), recherche et
# filtres par strate, édition inline, agrégats verrouillés dérivés du Concept.
class ConceptioPaletteTabTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @user, hub: @hub).update!(role: "admin")
    InterfaceGrant.find_or_create_by!(user: @user, hub: @hub, interface: "conceptio")
    @design = Project.create!(hub: @hub, name: "Jardin-forêt Dupont", kind: "design", creator: @user, access: "all_access")
    @scene = Recording.compose!(bucket: @design, creator: @user,
                                recordable: Concept.new(width_m: 10, height_m: 10), title: "Concept")
    Tool.create!(project: @design, kind: "plan", root_recording: @scene, position: 99)

    @species = Plant::Species.create!(latin_name: "Ribes testum", common_names_fr: "Cassissier test",
                                      hardiness: "zone-4", exposures: [ "sun", "partial-shade" ],
                                      edible_rating: 4, is_native_belgium: true,
                                      watering_need: "3", root_system: "taproot",
                                      eco_services_provided: [ "mellifere", "nitrogen" ])
    @variety = Plant::Variety.create!(latin_name: "Ribes testum 'Noir'", species: @species)
    @cassis = Recording.compose!(bucket: @design, creator: @user,
                                 recordable: PaletteItem.new(name: "Ribes testum 'Noir'", common_name: "Cassissier",
                                                             strata: "shrub", variety: @variety, target_density: 0.5,
                                                             supplier: "Pépinière du Bocage", unit_price_cents: 1850),
                                 title: "Cassissier")
    @consoude = Recording.compose!(bucket: @design, creator: @user,
                                   recordable: PaletteItem.new(name: "Symphytum officinale", common_name: "Consoude", strata: "herbaceous"),
                                   title: "Consoude")

    sign_in_as @user
    post switch_hub_path(@hub)
  end

  def palette_path(**params)
    project_conception_editor_path(@design, tab: "palette", **params)
  end

  test "the selection view reads botany from Planto and offers status per specimen" do
    get palette_path
    assert_response :success
    assert_select "[data-testid=palette-tab]"
    assert_select "h1", text: "Palette végétale"
    assert_select "[data-testid=palette-row-#{@cassis.id}]" do
      assert_select "[data-testid=cell-common-name-#{@cassis.id}][value=Cassissier]"
      assert_select "span", text: "Zone 4"
      assert_select "span", text: "Soleil · Mi-ombre"
      assert_select "[title='Mellifère']", text: "Me"
      assert_select "[title=\"Fixateur d'azote\"]", text: "N₂"
      # Les deux colonnes de Julie : besoin en eau et système racinaire.
      assert_select "span", text: "3/5"
      assert_select "span", text: "Pivotante"
      assert_select "[data-testid=cell-status-#{@cassis.id}]"
    end
    # Hors catalogue : les cellules botaniques restent muettes, jamais inventées.
    assert_select "[data-testid=palette-row-#{@consoude.id}]" do
      assert_select "span.text-loam-300", text: "—", minimum: 1
    end
  end

  test "botanical cells follow the Planto record when it changes (ISC-489)" do
    get palette_path
    assert_select "[data-testid=palette-row-#{@cassis.id}] span", text: "Zone 4"

    # Et la température libre se lit dans la même unité que le slug.
    @species.update!(hardiness: "-18°C")
    get palette_path
    assert_select "[data-testid=palette-row-#{@cassis.id}] span", text: "Zone 6"
    assert_select "[data-testid=palette-row-#{@cassis.id}] span", text: "Zone 4", count: 0
  end

  test "search and strata chips filter the rows, state lives in the URL" do
    get palette_path(q: "consoude")
    assert_select "[data-testid=palette-row-#{@consoude.id}]"
    assert_select "[data-testid=palette-row-#{@cassis.id}]", count: 0

    get palette_path(strata: [ "shrub" ])
    assert_select "[data-testid=palette-row-#{@cassis.id}]"
    assert_select "[data-testid=palette-row-#{@consoude.id}]", count: 0
  end

  test "the supply view edits trade fields inline, price in euros" do
    get palette_path(view: "supply")
    # Les colonnes métier portent des phrases : ce sont des `textarea` qui
    # enroulent leur texte, leur valeur est leur contenu — un `input` la coupait
    # net (cf. ISC-559).
    assert_select "textarea[data-testid=cell-supplier-#{@cassis.id}]", text: "Pépinière du Bocage"
    assert_select "[data-testid=cell-price-#{@cassis.id}][value='18.5']"

    patch conception_palette_item_path(@cassis), params: { palette_item: { supplier: "Forestière Ardenne", unit_price_euros: "21,000.50".delete(",") } }, as: :json
    assert_response :ok
    assert_equal "Forestière Ardenne", @cassis.recordable.reload.supplier
    assert_equal 2_100_050, @cassis.recordable.unit_price_cents
  end

  # Un specimen ajouté d'un clic de trop au tiroir pépinière restait pour
  # toujours : dans les cinq vues, les compteurs de strate, les exports et le
  # rail du canvas. « Écarté » ne corrige pas une saisie — il dit qu'on a
  # renoncé à une plante qu'on avait envisagée.
  test "un specimen se retire de la palette, sauf s'il est déjà engagé" do
    get palette_path
    assert_select "[data-testid=remove-palette-item-#{@consoude.id}]", 1

    assert_difference -> { Recording.active.where(recordable_type: "PaletteItem").count }, -1 do
      delete conception_palette_item_path(@consoude)
    end
    assert_equal "trashed", @consoude.reload.status
    get palette_path
    assert_select "[data-testid=palette-row-#{@consoude.id}]", 0

    # Engagé dans le plan : on refuse, et on DIT où il l'est.
    patch_rec = Recording.compose!(bucket: @design, creator: @user, parent: @scene,
                                   recordable: Patch.new(name: "Verger", vertices: [ [ 0, 0 ], [ 1, 0 ], [ 1, 1 ] ]),
                                   title: "Verger")
    Recording.compose!(bucket: @design, creator: @user, parent: patch_rec, title: nil,
                       recordable: PatchItem.new(palette_item: @cassis.recordable, quantity: 4))
    Recording.compose!(bucket: @design, creator: @user, parent: patch_rec, title: nil,
                       recordable: PlantMarker.new(number: 1, x: 0.2, y: 0.2, palette_item: @cassis.recordable))

    assert_no_difference -> { Recording.active.where(recordable_type: "PaletteItem").count } do
      delete conception_palette_item_path(@cassis)
    end
    assert_equal "active", @cassis.reload.status
    assert_match(/composé dans 1 patch/, flash[:alert])
    assert_match(/1 plant placé/, flash[:alert])
  end

  # Réponse 12 — la vue Maintenance lit Planto au lieu de faire retaper, et
  # l'export porte la valeur qui vaut.
  test "la vue Maintenance montre ce que Planto sait, et l'export l'emporte" do
    espece = Plant::Species.create!(latin_name: "Ribes nigrum agri", plant_type: "shrub",
                                    pruning_months: [ 11, 12, 1 ])
    variete = Plant::Variety.create!(species: espece, latin_name: "Noir de Bourgogne", productivity: "élevée")
    @cassis.recordable.update!(plant_species: espece, variety: variete, pruning: nil, productivity: nil)

    get palette_path(view: "maintenance")
    assert_select "[data-testid=trait-pruning-#{@cassis.id}]", text: /Fiche espèce :\s*taille en novembre, décembre, janvier/
    assert_select "[data-testid=trait-productivity-#{@cassis.id}]", text: /Fiche variété :\s*élevée/

    get project_palette_export_path(@design, view: "maintenance", format: :csv)
    assert_response :success
    ligne = response.body.lines.find { |l| l.include?("Cassissier") }
    assert_includes ligne, "taille en novembre, décembre, janvier"
    assert_includes ligne, "élevée"

    # Écrit à la main, c'est la saisie qui part à l'export — et le catalogue
    # reste affiché pour qu'on voie ce qu'on a écarté.
    @cassis.recordable.update!(pruning: "1/3 des vieux bois chaque hiver")
    get project_palette_export_path(@design, view: "maintenance", format: :csv)
    ligne = response.body.lines.find { |l| l.include?("Cassissier") }
    assert_includes ligne, "1/3 des vieux bois chaque hiver"
    assert_not_includes ligne, "taille en novembre"

    get palette_path(view: "maintenance")
    assert_select "[data-testid=trait-pruning-#{@cassis.id}]", text: /taille en novembre, décembre, janvier/
  end

  test "the quantities view derives assigned area and quantity from compositions (D5, coherence ISC-497)" do
    patch_rec = Recording.compose!(bucket: @design, creator: @user, parent: @scene,
                                   recordable: Patch.new(name: "Verger", vertices: [ [ 0, 0 ], [ 1, 0 ], [ 1, 1 ], [ 0, 1 ] ]),
                                   title: "Verger") # 100 m²
    Recording.compose!(bucket: @design, creator: @user, parent: patch_rec,
                       recordable: PatchItem.new(palette_item: @cassis.recordable, quantity: 45), title: nil)

    get palette_path(view: "quantities")
    assert_select "[data-testid=assigned-area-#{@cassis.id}]", text: /100/
    assert_select "[data-testid=assigned-quantity-#{@cassis.id}]", text: /45/
    assert_select "[data-testid=assigned-quantity-#{@consoude.id}]", text: /0/
    assert_select "[data-testid=cell-density-#{@cassis.id}][value='0.5']"
    assert_select "[data-spacing-for='#{@cassis.id}']", text: "141 cm" # 100/√0,5
    assert_select "[data-testid=quantities-note]", text: /calculées automatiquement/
    # Mêmes nombres que l'onglet Patches (une donnée · trois vues).
    get project_conception_editor_path(@design, tab: "patches")
    assert_select "[data-testid=kpi-plants] .text-2xl", text: "45"
    assert_select "[data-testid=kpi-area] .text-2xl", text: "100"
  end

  # ── Le PRÉVU, à côté du composé (issue #1058) ────────────────────────────
  #
  # La palette de Beauvechain porte 479 plants COMMANDÉS — la colonne « Nombre
  # prévu » de la feuille de conception, reprise le 2026-09-02 — et aucune vue
  # ne les montrait : le designer lisait 138 espèces et zéro plant, alors que
  # `palette_items.quantity` portait la valeur juste. Le prévu est l'intention
  # d'avant le plan ; le composé est ce qui est posé dessus. DEUX nombres.
  test "la vue Quantités montre le prévu à côté du composé, sans les mêler" do
    @cassis.recordable.update!(quantity: 3)
    @consoude.recordable.update!(quantity: 5)

    get palette_path(view: "quantities")
    assert_select "th", text: "Prévu (plants)"
    assert_select "[data-testid=cell-quantity-#{@cassis.id}][value='3']"
    assert_select "[data-testid=cell-quantity-#{@consoude.id}][value='5']"
    # Rien n'est composé sur le plan : le composé reste à 0 sur les DEUX lignes.
    # C'est ce qui prouve que les colonnes ne parlent pas de la même chose — la
    # distinction se lit sur les testids, jamais sur un nombre qui coïnciderait.
    assert_select "[data-testid=assigned-quantity-#{@cassis.id}]", text: /0/
    assert_select "[data-testid=assigned-quantity-#{@consoude.id}]", text: /0/
    # Et l'entête annonce le total PRÉVU (3 + 5), pas le total composé (0).
    assert_select "[data-testid=palette-planned-total]", text: "8 plants prévus"
  end

  test "le prévu suit les lignes affichées, et se tait quand personne n'a rien prévu" do
    @cassis.recordable.update!(quantity: 3)
    @consoude.recordable.update!(quantity: 5)

    # Filtré sur les arbustes : l'entête parle de ce qu'on a sous les yeux.
    get palette_path(view: "quantities", strata: [ "shrub" ])
    assert_select "[data-testid=palette-planned-total]", text: "3 plants prévus"

    # `quantity` est `null: false` : « rien de prévu » s'écrit 0, jamais nil.
    @cassis.recordable.update!(quantity: 0)
    @consoude.recordable.update!(quantity: 0)
    get palette_path(view: "quantities")
    assert_select "[data-testid=palette-planned-total]", count: 0
  end

  test "la cellule Prévu s'enregistre ; vidée, elle revient au défaut du modèle" do
    patch conception_palette_item_path(@cassis), params: { palette_item: { quantity: "4" } }, as: :json
    assert_response :ok
    assert_equal 4, @cassis.recordable.reload.quantity

    # Vidée au clavier, la cellule arrive en chaîne vide. Sans reprise, l'écriture
    # partirait en violation NOT NULL — une 500, pas un 422. Elle revient au
    # défaut de la colonne (1), qui est aussi ce que dit le schéma.
    patch conception_palette_item_path(@cassis), params: { palette_item: { quantity: "" } }, as: :json
    assert_response :ok
    assert_equal 1, @cassis.recordable.reload.quantity
  end

  test "un lecteur n'écrit pas le prévu" do
    patch conception_role_path, params: { design_id: @design.id, role: "reader" }
    patch conception_palette_item_path(@cassis), params: { palette_item: { quantity: "42" } }, as: :json
    assert_response :forbidden
    assert_equal 1, @cassis.recordable.reload.quantity
  end

  test "worksite and maintenance views expose their trade columns" do
    get palette_path(view: "worksite")
    assert_select "th", text: "Période plantation"
    assert_select "[data-testid=cell-planting-period-#{@cassis.id}]"

    # Décision 13 (2026-08-12) : la colonne « Ordre WASPA » est retirée. Elle
    # affichait « 4 · Plantation » sur chaque ligne de chaque palette — un
    # specimen appartient toujours au calque Plantation, la colonne n'apprenait
    # rien et mangeait de la largeur.
    assert_select "th", text: "Ordre WASPA", count: 0
    assert_select "td", text: /4 · Plants/, count: 0

    get palette_path(view: "maintenance")
    assert_select "th", text: "Arrosage 1re année"
    assert_select "[data-testid=cell-first-year-watering-#{@cassis.id}]"
  end

  test "editing strata from the palette re-sorts and feeds the density referential" do
    patch conception_palette_item_path(@consoude), params: { palette_item: { strata: "ground_cover", target_density: "6" } }, as: :json
    assert_response :ok
    assert_equal "ground_cover", @consoude.recordable.reload.strata
    assert_equal 6.0, @consoude.recordable.target_density.to_f
  end

  # #1059 (ISC-950) — CE TEST A CHANGÉ DE VERDICT, PAS D'INTENTION : le specimen
  # d'un chantier coordonné est VISIBLE, il n'est pas ÉDITABLE. La cellule
  # autosave répond 403 silencieux — la forme d'`ensure_editor!` pour un appel
  # machine, inchangée depuis ISC-503.
  test "a palette item from another design cannot be edited" do
    Membership.find_or_create_by!(user: @user, hub: @hub).update_column(:role, "member")
    autre = Project.create!(hub: @hub, name: "Fermé", kind: "design", creator: users(:two), access: "invite_only")
    autre.project_memberships.find_or_create_by!(user: users(:two))
    # #1170 — le décor est écrit par son membre.
    etranger = ecrire_en_tant_que(users(:two)) do
      Recording.compose!(bucket: autre, creator: users(:two),
                         recordable: PaletteItem.new(name: "Caché", strata: "shrub"), title: "Caché")
    end

    patch conception_palette_item_path(etranger), params: { palette_item: { supplier: "Piraté" } }, as: :json
    assert_response :forbidden
    assert_nil etranger.recordable.reload.supplier
  end

  # #1089 (ISC-970→972) A RENDU CE REFUS UNIFORME, et c'est une bonne nouvelle.
  #
  # Quand #1059 a écrit cette probe, elle devait constater un écart : sur les
  # gestes du canvas — montés à plat, hors du bloc `designs` — le refus de GRANT
  # (302 vers `/`) tombait AVANT le scoping projet, là où les écrans par design
  # rendaient 404. Deux formes pour le même refus, selon la route.
  #
  # #1089 avait neutralisé le grant sur ces contrôleurs (`Conceptio::ProjectGoverned`) ;
  # la Phase 4 de l'epic #1014 (ISC-848) a retiré la cause plutôt que le symptôme —
  # ils sont sortis de la lentille (`Conception::BaseController`, sous `/conception/…`)
  # et le module a disparu avec. Le grant ne garde plus la porte, c'est le PROJET qui répond. La probe revient
  # donc à la seule réponse qui vaille — **404, ni membre ni porteur du grant,
  # partout**. C'est la question 1 de la règle écrite en tête de
  # `ConceptionEditorRole`.
  test "a palette item from another design is a 404 without membership nor grant" do
    intrus = User.create!(email_address: "etranger.palette@terranova.test", password: "password", full_name: "Éric Étranger")
    Membership.create!(user: intrus, hub: @hub, role: "member")
    autre = Project.create!(hub: @hub, name: "Fermé", kind: "design", creator: users(:two), access: "invite_only")
    cache = Recording.compose!(bucket: autre, creator: users(:two),
                               recordable: PaletteItem.new(name: "Caché", strata: "shrub"), title: "Caché")

    sign_in_as intrus
    post switch_hub_path(@hub)
    patch conception_palette_item_path(cache), params: { palette_item: { supplier: "Piraté" } }, as: :json
    assert_response :not_found
    assert_nil cache.recordable.reload.supplier
  end

  test "the HTML fallback returns to the palette tab with its state" do
    patch conception_palette_item_path(@cassis), params: { palette_item: { supplier: "X" }, view: "supply", q: "cass" }
    assert_redirected_to project_conception_editor_path(@design, tab: "palette", view: "supply", q: "cass")
  end

  # ── Décision 14 — la vue Temporelle attend la donnée ─────────────────────
  #
  # Michael a tranché le 2026-08-12 : « retire la vue tant qu'il n'y a pas de
  # données ». Au moment de la décision, 0 des 1113 espèces du catalogue de
  # production portait son délai de maturité : la vue simulait donc l'avenir sur
  # les défauts de strate de `PlantGrowth`. La porte est posée sur la DONNÉE —
  # ce banc tient les deux sens, sinon la vue ne reviendrait jamais.
  test "l'onglet Temporel n'est pas offert quand aucune plante n'a ses années" do
    assert_nil @species.maturity_years
    get project_conception_editor_path(@design)
    assert_response :success
    assert_select "[data-testid=tab-temporal]", 0

    # Et l'URL directe retombe sur le Concept, comme un onglet inconnu.
    get project_conception_editor_path(@design, tab: "temporal")
    assert_response :success
    assert_select "[data-testid=temporal-cover]", 0
    assert_select "[data-testid=temporal-milestones]", 0
    assert_select "[data-testid=tab-concept]"
  end

  test "l'onglet Temporel réapparaît de lui-même dès qu'une espèce porte ses années" do
    @species.update!(maturity_years: 8)

    get project_conception_editor_path(@design)
    assert_select "[data-testid=tab-temporal]"

    get project_conception_editor_path(@design, tab: "temporal")
    assert_response :success
    # `temporal-empty` n'appartient QU'À la vue temporelle : sa présence prouve
    # que l'onglet est servi, là où l'absence de donnée le faisait retomber sur
    # le Concept. (Le message d'attente, lui, parle de la scène sans patch.)
    assert_select "[data-testid=temporal-empty]"
  end

  test "un specimen ÉCARTÉ ne rouvre pas la vue" do
    # Le rail ne compte que les specimens retenus : une plante écartée ne se
    # plantera pas, ses années ne disent donc rien de l'avenir du jardin.
    @species.update!(maturity_years: 8)
    @cassis.recordable.update!(status: "discarded")

    get project_conception_editor_path(@design)
    assert_select "[data-testid=tab-temporal]", 0
  end
end
