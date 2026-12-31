require "test_helper"

# Base de données botanique du portail membre — couverture serveur : accès,
# facettes (y compris les écritures hétérogènes du catalogue réel), fiches,
# palettes partageables et commentaires.
class MySemistoDatabaseTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @member = Member.create!(email: "concepteur@example.com", name: "Alice Vermeulen", locale: "fr")
    @member.member_enrollments.create!(hub: @hub)
    @other_one = Member.create!(email: "bruno@example.com", name: "Bruno Lenoir", locale: "fr")
    @other_one.member_enrollments.create!(hub: @hub)

    @genus = Plant::Genus.create!(latin_name: "Amelanchier", common_name: "Amélanchier")
    @amelanchier = Plant::Species.create!(
      genus: @genus, latin_name: "Amelanchier alnifolia", common_names_fr: "Amélanchier à feuilles d'aulne",
      plant_type: "shrub", height_min_cm: 100, height_max_cm: 500,
      exposures: %w[sun partial-shade], soil_moisture: "moist", hardiness: "zone-5",
      edible_parts: [ "fruit" ], edible_rating: 5, harvest_months: %w[jun jul],
      flowering_months: %w[apr may], eco_services_provided: [ "mellifere" ],
      is_drageonnant: true
    )
    # Écritures « sales » : celles des vagues d'import successives du vrai catalogue.
    @sureau = Plant::Species.create!(
      latin_name: "Sambucus nigra", common_names_fr: "Sureau noir", plant_type: "Arbuste",
      exposures: [ "S", "MO" ], edible_parts: [ "Fleurs", "fruit" ], harvest_months: [ "Sep", 9 ],
      hardiness: "-25°C", soil_moisture: "moist", height_max_cm: 600
    )
    @chene = Plant::Species.create!(
      latin_name: "Quercus robur", common_names_fr: "Chêne pédonculé", plant_type: "tree",
      exposures: [ "sun" ], hardiness: "zone-4", height_max_cm: 3500
    )
    @variety = Plant::Variety.create!(species: @amelanchier, latin_name: "Amelanchier alnifolia 'Smoky'",
                                      taste_rating: 5, maturity: "Mi-juillet")
    Rails.cache.clear # le vocabulaire mémoïse les écritures vues en base
  end

  def sign_in_portal(member = @member)
    get my_semisto_verify_path(token: MySemisto::Token.login_link(member))
  end

  # --- Accès ---------------------------------------------------------------

  test "the database requires a portal session" do
    get my_semisto_database_path
    assert_redirected_to "/my/login"
  end

  test "a signed-in member browses the database as a table" do
    sign_in_portal
    get my_semisto_database_path
    assert_response :success
    assert_select "h1", text: I18n.t("my_semisto.database.title")
    # Le tableau est le mode par défaut : un designer compare des colonnes.
    assert_select "[data-testid=db-table]"
    assert_select "[data-testid=db-species-row]", 3
  end

  test "the filter drawer opens by itself when filters are at work" do
    sign_in_portal
    get my_semisto_database_path
    assert_select "[data-testid=db-filters]:not(.is-open)"

    get my_semisto_database_path(plant_type: [ "shrub" ])
    # Un filtre actif sans panneau visible serait une liste amputée sans explication.
    assert_select "[data-testid=db-filters].is-open"
  end

  test "only the results frame reloads when filtering" do
    sign_in_portal
    # Requête de frame : la réponse ne porte QUE l'inventaire, pas la page.
    get my_semisto_database_path(plant_type: [ "shrub" ]),
        headers: { "Turbo-Frame" => MySemisto::DatabaseController::RESULTS_FRAME }
    assert_response :success
    assert_select "turbo-frame##{MySemisto::DatabaseController::RESULTS_FRAME}"
    assert_select "[data-testid=db-species-row]", 2
    # Ni en-tête, ni tiroir, ni champ de recherche : rien d'autre ne bouge.
    assert_select "h1", 0
    assert_select "[data-testid=db-filters]", 0
  end

  test "a species opens in a modal from the table, and keeps its own page" do
    sign_in_portal
    get my_semisto_database_species_path(@amelanchier),
        headers: { "Turbo-Frame" => MySemisto::DatabaseController::MODAL_FRAME }
    assert_response :success
    assert_select "[data-testid=db-modal]"
    assert_select "dialog[class~=my-record-wide]"

    # La navigation directe sert toujours la page complète, qui se partage.
    get my_semisto_database_species_path(@amelanchier)
    assert_select "[data-testid=db-modal]", 0
    assert_select "h2", text: "Amelanchier alnifolia"
  end

  test "a thumbs up refreshes only its own block" do
    sign_in_portal
    post my_semisto_plant_thumbs_path,
         params: { target_type: "Plant::Species", target_id: @amelanchier.id },
         headers: { "Accept" => "text/vnd.turbo-stream.html" }
    assert_response :success
    assert_match "turbo-stream", response.media_type
    # La cible du remplacement est le bloc du pouce, pas la fiche.
    assert_match %r{action="replace"}, response.body
    assert_match %r{target="[^"]*thumbs[^"]*"}, response.body
  end

  test "table columns are chosen by the member and kept on their profile" do
    sign_in_portal
    get my_semisto_database_path
    # Par défaut : la strate, la taille, la lumière, le sol, le froid, le
    # comestible, la récolte et l'estime des pairs.
    assert_select "[data-testid=db-table] thead th", text: I18n.t("my_semisto.database.columns.thumbs")
    assert_select "[data-testid=db-table] thead th", text: I18n.t("my_semisto.database.facets.foliage_type"), count: 0

    patch my_semisto_database_columns_path, params: { columns: %w[plant_type foliage_type] }
    assert_equal %w[plant_type foliage_type], @member.reload.plant_table_columns

    get my_semisto_database_path
    assert_select "[data-testid=db-table] thead th", text: I18n.t("my_semisto.database.facets.foliage_type")
    # Le choix suit le membre, pas le navigateur : il est en base.
    assert_select "[data-testid=db-table] thead th", text: I18n.t("my_semisto.database.columns.zone"), count: 0
  end

  test "an unknown column key cannot break the table" do
    sign_in_portal
    patch my_semisto_database_columns_path, params: { columns: %w[plant_type dragons] }
    assert_equal %w[plant_type], @member.reload.plant_table_columns
    get my_semisto_database_path
    assert_response :success
  end

  test "the table shows a comment bubble and a thumbs count" do
    Plant::Comment.create!(target: @amelanchier, member: @other_one, rich_body: "Excellente en lisière.")
    Plant::Thumb.create!(target: @amelanchier, member: @other_one)

    sign_in_portal
    get my_semisto_database_path
    assert_select "[data-testid=db-comment-badge]", text: /1/
    assert_select "[data-testid=db-row-thumbs]", text: /1/
  end

  test "harvest months read as a season, not as mute squares" do
    sign_in_portal
    get my_semisto_database_path
    # « Juin → Juil » plutôt que douze cases sans repère.
    assert_select "[data-testid=db-months-cell]", text: /Juin → Juil/
  end

  test "searching a variety name surfaces its species" do
    sign_in_portal
    # Un concepteur connaît souvent le cultivar avant le nom d'espèce.
    get my_semisto_database_path(q: "smoky")
    assert_select "[data-testid=db-species-row]", 1
    assert_match "Amelanchier alnifolia", response.body
  end

  test "a sheet says when Nova last audited it" do
    @amelanchier.update!(audited_at: Time.zone.parse("2026-05-14 03:18"), audited_by: "Nova")
    sign_in_portal
    get my_semisto_database_species_path(@amelanchier)
    assert_select "[data-testid=db-audit]", text: /Nova/
    assert_select "[data-testid=db-audit]", text: /14 mai 2026/
  end

  test "a variety shows its summary under its name" do
    @variety.update!(description: "Fruit sucré, très parfumé, mûrissant tôt en juillet.")
    sign_in_portal
    get my_semisto_database_species_path(@amelanchier)
    assert_select "[data-testid=db-variety-summary]", text: /Fruit sucré/
  end

  test "sorting and the view switch are gone" do
    sign_in_portal
    get my_semisto_database_path
    # Sur un référentiel botanique, le nom latin EST l'index : aucun autre tri ne
    # s'est révélé utile, et un tableau unique vaut mieux qu'un choix de vue.
    assert_select "[data-testid=db-sort]", 0
    assert_select "[data-testid=db-view-cards]", 0
    assert_select "[data-testid=db-species-card]", 0
  end

  test "a thumbs up is given, counted and shown with its faces" do
    sign_in_portal
    post my_semisto_plant_thumbs_path, params: { target_type: "Plant::Species", target_id: @amelanchier.id }
    assert_equal [ @member ], @amelanchier.reload.thumbed_by.to_a

    get my_semisto_database_species_path(@amelanchier)
    assert_select "[data-testid=db-thumb-count]", text: "1"
    assert_select "[data-testid=db-thumb-avatar]", 1

    # Le même geste retire : c'est une bascule, pas un compteur qui monte.
    post my_semisto_plant_thumbs_path, params: { target_type: "Plant::Species", target_id: @amelanchier.id }
    assert_equal 0, @amelanchier.reload.thumbs.count
  end

  test "a thumbs up never counts twice for the same member" do
    Plant::Thumb.create!(target: @amelanchier, member: @other_one)
    assert_raises(ActiveRecord::RecordInvalid) { Plant::Thumb.create!(target: @amelanchier, member: @other_one) }
  end

  test "thumbs only attach to botanical sheets" do
    sign_in_portal
    post my_semisto_plant_thumbs_path, params: { target_type: "Member", target_id: @other_one.id }
    assert_response :not_found
    assert_equal 0, Plant::Thumb.count
  end

  test "search ignores accents in both directions" do
    Plant::Species.create!(latin_name: "Olea europaea", common_names_fr: "Octave de Grèce", plant_type: "tree")
    sign_in_portal

    get my_semisto_database_path(q: "grece")
    assert_select "[data-testid=db-species-row]", 1
    get my_semisto_database_path(q: "grèce")
    assert_select "[data-testid=db-species-row]", 1
    # Et l'inverse : chercher avec accent trouve ce qui est écrit sans.
    Plant::Species.create!(latin_name: "Prunus cerasus", common_names_fr: "Cerisier acide", plant_type: "tree")
    get my_semisto_database_path(q: "acidé")
    assert_select "[data-testid=db-species-row]", 1
  end

  # --- Facettes ------------------------------------------------------------

  test "the plant type facet reaches the French spelling too" do
    sign_in_portal
    get my_semisto_database_path(plant_type: [ "shrub" ])
    assert_response :success
    # « Arbuste » est stocké tel quel sur le sureau : le filtre canonique le trouve.
    assert_select "[data-testid=db-species-row]", 2
    assert_match "Sambucus nigra", response.body
    assert_no_match(/Quercus robur/, response.body)
  end

  test "the exposure facet reaches legacy codes" do
    sign_in_portal
    get my_semisto_database_path(exposures: [ "partial-shade" ])
    # « MO » (mi-ombre) sur le sureau, « partial-shade » sur l'amélanchier.
    assert_select "[data-testid=db-species-row]", 2
  end

  test "a month written three ways counts once" do
    sign_in_portal
    get my_semisto_database_path(harvest_months: [ "sep" ])
    assert_select "[data-testid=db-species-row]", 1
    assert_match "Sambucus nigra", response.body
  end

  test "hardiness accepts zones and temperatures" do
    sign_in_portal
    # -25 °C = zone 5 ; zone-4 est plus rustique donc inclus.
    get my_semisto_database_path(zone: 5)
    assert_select "[data-testid=db-species-row]", 3

    get my_semisto_database_path(zone: 4)
    assert_select "[data-testid=db-species-row]", 1
    assert_match "Quercus robur", response.body
  end

  test "height and edible flags narrow the list" do
    sign_in_portal
    get my_semisto_database_path(height_max: 6)
    assert_select "[data-testid=db-species-row]", 2 # le chêne fait 35 m

    # Comestible = noté OU parties comestibles renseignées. L'amélanchier porte
    # une note, le sureau des parties sans note — les deux sont documentés
    # comestibles, et le filtre d'origine masquait le second.
    get my_semisto_database_path(edible_only: "1")
    assert_select "[data-testid=db-species-row]", 2
    assert_match "Sambucus nigra", response.body
  end

  test "an invented facet value does not silently filter everything" do
    sign_in_portal
    get my_semisto_database_path(plant_type: [ "dragon" ])
    # La valeur hors vocabulaire est ignorée : on ne renvoie pas une liste vide
    # qui ferait croire à un catalogue pauvre.
    assert_select "[data-testid=db-species-row]", 3
  end

  # --- Fiches --------------------------------------------------------------

  test "the species sheet shows what a designer needs" do
    sign_in_portal
    get my_semisto_database_species_path(@amelanchier)
    assert_response :success
    assert_select "h2", text: "Amelanchier alnifolia"
    assert_select "[data-testid=db-calendar]"
    assert_select "[data-testid=db-calendar-row]", 2 # floraison + récolte
    assert_select "[data-testid=db-warning]", text: I18n.t("my_semisto.database.warnings.suckering")
    assert_match "Amelanchier alnifolia &#39;Smoky&#39;", response.body
    # Les champs vides ne produisent pas de lignes creuses.
    assert_no_match(/—\s*<\/p>/, response.body)
  end

  # Durcissement : une référence dont l'adresse n'est pas http(s) s'écrit en
  # texte, sans href (ni `javascript:`, ni un href vide).
  test "a reference whose address is not http(s) is plain text" do
    Plant::Reference.create!(target: @amelanchier, reference_type: "website", source: "Ailleurs",
                             title: "Lien piégé", url: "javascript:alert(document.cookie)")
    sign_in_portal
    get my_semisto_database_species_path(@amelanchier)
    assert_response :success
    assert_select "span[data-testid=db-reference]", text: /Lien piégé/
    assert_select "a[data-testid=db-reference]", 0
    assert_select "a[href^='javascript']", 0
    assert_select "span[data-testid=db-reference] span.underline", 0, "un texte sans lien ne se souligne pas"
  end

  test "the sheet shows photos, links and other common names" do
    Plant::Photo.create!(target: @amelanchier, url: "https://example.org/fleur.jpg", role: "flower",
                         caption: "En fleur", license: "CC BY-SA 4.0", attribution_author: "Jane Doe")
    Plant::Photo.create!(target: @amelanchier, url: "https://example.org/port.jpg", role: "habit")
    # Le type importé est générique : c'est la SOURCE qui doit faire remonter PFAF.
    Plant::Reference.create!(target: @amelanchier, reference_type: "website", source: "PFAF (Plants for a Future)",
                             title: "Amelanchier alnifolia — PFAF (Plants for a Future)", url: "https://pfaf.org/x")
    Plant::Reference.create!(target: @amelanchier, reference_type: "wikipedia", source: "Wikipédia (FR)",
                             title: "Amelanchier alnifolia", url: "https://fr.wikipedia.org/x")
    Plant::CommonName.create!(target: @amelanchier, name: "Saskatoon", language: "en")

    sign_in_portal
    get my_semisto_database_species_path(@amelanchier)
    assert_response :success
    assert_select "[data-testid=db-photo]", 2
    assert_select "[data-testid=db-reference]", 2
    assert_select "[data-testid=db-common-name]", text: /Saskatoon/

    # PFAF passe devant Wikipédia — c'est la source qu'on ouvre pour une comestibilité.
    links = css_select("[data-testid=db-reference]").map(&:text)
    assert_match(/PFAF/, links.first)
    # Le titre ne répète pas la source qu'il porte déjà.
    assert_no_match(/PFAF.*PFAF/, links.first)
  end

  test "the variety sheet links back to its species" do
    sign_in_portal
    get my_semisto_database_variety_path(@variety)
    assert_response :success
    assert_select "h2", text: "Amelanchier alnifolia 'Smoky'"
    assert_match "Mi-juillet", response.body
    assert_select "a[href=?]", my_semisto_database_species_path(@amelanchier)
  end

  # --- Palettes ------------------------------------------------------------

  test "a member creates a palette and adds species to it" do
    sign_in_portal
    post my_semisto_palettes_path, params: { plant_palette: { name: "Lisière nord" } }
    palette = @member.plant_palettes.sole
    assert_redirected_to "/my/database/palettes/#{palette.id}"

    post my_semisto_palette_entries_path(palette), params: { species_id: @amelanchier.id }
    assert_equal [ @amelanchier ], palette.reload.species.to_a
    # Idempotent : deux clics n'empilent pas deux lignes.
    post my_semisto_palette_entries_path(palette), params: { species_id: @amelanchier.id }
    assert_equal 1, palette.entries.count
  end

  test "a palette of another member is not reachable" do
    palette = @other_one.plant_palettes.create!(name: "Privée")
    sign_in_portal
    # 404 et non 403 : l'existence même de la palette ne se révèle pas.
    get my_semisto_palette_path(palette)
    assert_response :not_found
  end

  test "sharing gives the recipient full permissions but not deletion" do
    palette = @member.plant_palettes.create!(name: "Lisière nord")
    palette.add_species(@amelanchier, added_by: @member)

    sign_in_portal
    post my_semisto_palette_shares_path(palette), params: { emails: @other_one.email }
    assert_equal [ @other_one ], palette.reload.collaborators.to_a

    # Le destinataire la voit, la complète et la renomme.
    sign_in_portal(@other_one)
    get my_semisto_palettes_path
    assert_match "Lisière nord", response.body

    post my_semisto_palette_entries_path(palette), params: { species_id: @sureau.id }
    assert_equal 2, palette.reload.entries.count

    patch my_semisto_palette_path(palette), params: { plant_palette: { name: "Lisière nord v2" } }
    assert_equal "Lisière nord v2", palette.reload.name

    # Mais il ne peut pas la supprimer : le travail commun ne part pas avec lui.
    delete my_semisto_palette_path(palette)
    assert_response :forbidden
    assert Plant::Palette.exists?(palette.id)
  end

  test "sharing with the owner is refused" do
    palette = @member.plant_palettes.create!(name: "Lisière nord")
    sign_in_portal
    post my_semisto_palette_shares_path(palette), params: { emails: @member.email }
    assert_equal 0, palette.shares.count
  end

  test "sharing takes several addresses at once and reports the unknown ones" do
    palette = @member.plant_palettes.create!(name: "Lisière nord")
    third = Member.create!(email: "chloe@example.com", name: "Chloé Martin", locale: "fr")
    third.member_enrollments.create!(hub: @hub)

    sign_in_portal
    post my_semisto_palette_shares_path(palette),
         params: { emails: "#{@other_one.email}, inconnu@example.com\n#{third.email.upcase}" }

    assert_equal [ @other_one, third ].map(&:id).sort, palette.reload.collaborators.map(&:id).sort
    # Ce qui n'a pas marché est dit : un partage perdu se découvre sinon des
    # semaines plus tard, quand la palette manque à l'autre.
    assert_match "inconnu@example.com", flash[:notice].to_s
  end

  test "a member without portal access cannot receive a palette" do
    palette = @member.plant_palettes.create!(name: "Lisière nord")
    # Aucune adhésion : le portail lui est fermé, lui « partager » une palette
    # qu'il ne pourra jamais ouvrir serait un faux succès.
    without_access = Member.create!(email: "dehors@example.com", name: "Dora Dehors", locale: "fr")

    sign_in_portal
    post my_semisto_palette_shares_path(palette), params: { emails: without_access.email }
    assert_equal 0, palette.shares.count
    assert_match without_access.email, flash[:alert].to_s
  end

  test "the share form never exposes the member list" do
    palette = @member.plant_palettes.create!(name: "Lisière nord")
    sign_in_portal
    get my_semisto_palette_path(palette)
    assert_response :success
    assert_select "[data-testid=palette-share-emails]"
    # Aucun sélecteur de membres : partager ne doit pas dérouler l'annuaire.
    assert_select "select[name=member_id]", 0
    assert_no_match(/#{@other_one.name}/, response.body)
  end

  test "the palette reports its strata breakdown" do
    palette = @member.plant_palettes.create!(name: "Lisière nord")
    [ @amelanchier, @sureau, @chene ].each { |sp| palette.add_species(sp, added_by: @member) }
    assert_equal({ "shrub" => 2, "tree" => 1 }, palette.strata_breakdown)
  end

  # --- Commentaires --------------------------------------------------------

  test "a member comments a species and removes only their own" do
    sign_in_portal
    post my_semisto_plant_comments_path,
         params: { target_type: "Plant::Species", target_id: @amelanchier.id,
                   rich_body: "<div>Drageonne beaucoup.</div>" }
    comment = Plant::Comment.sole
    assert_equal @member, comment.member

    other_comment = Plant::Comment.create!(target: @amelanchier, member: @other_one, rich_body: "Oiseaux gourmands.")
    delete my_semisto_plant_comment_path(other_comment)
    assert_response :forbidden
    assert Plant::Comment.exists?(other_comment.id)

    delete my_semisto_plant_comment_path(comment)
    assert_not Plant::Comment.exists?(comment.id)
  end

  # #730 — le composer de commentaire du portail est Lexxy : le layout
  # my_semisto doit charger la feuille du gem (il ne l'avait jamais reçue) et
  # la fiche doit rendre l'éditeur partagé, plus un Trix nu.
  test "the portal sheet renders the Lexxy editor and its stylesheet" do
    sign_in_portal
    get my_semisto_database_species_path(@amelanchier)
    assert_response :success
    assert_select "head link[href*=?]", "lexxy", minimum: 1
    assert_select "lexxy-editor", minimum: 1
    assert_select "lexxy-toolbar", minimum: 1
    assert_select "trix-editor", 0
  end

  test "comments only attach to botanical sheets" do
    sign_in_portal
    # Un type hors liste close ne doit jamais être constantisé.
    post my_semisto_plant_comments_path,
         params: { target_type: "Member", target_id: @other_one.id, rich_body: "tentative" }
    assert_response :not_found
    assert_equal 0, Plant::Comment.count
  end

  # --- Savoir et ignorance (ISC-352→354) -----------------------------------

  test "a sheet that was never documented says so instead of asserting defaults" do
    shell = Plant::Species.create!(latin_name: "Lonicera implexa", common_names_fr: "Chèvrefeuille des Baléares")
    sign_in_portal

    get my_semisto_database_species_path(shell)
    assert_response :success
    # Les critères restent visibles — le lecteur doit savoir qu'ils existent et
    # qu'on ne les connaît pas — mais aucun ne prétend « Frais » ou « Caduc ».
    assert_select "[data-testid=db-unknown]", minimum: 5
    assert_match "Fiche à documenter", response.body
    assert_no_match(/Autofertile/, response.body)
    # En français `count: 0` prend la forme singulière : la clé doit interpoler
    # le nombre, sinon la fiche annonce « 1 critère » alors qu'elle n'en a aucun.
    assert_match "0 critère de conception sur 12", response.body
  end

  test "a documented sheet keeps stating what it knows" do
    sign_in_portal

    get my_semisto_database_species_path(@amelanchier)
    assert_response :success
    assert_match "Fiche", response.body
    assert_no_match(/Fiche à documenter/, response.body)
    assert_select "[data-testid=db-completeness]"
  end

  test "the register marks an unknown cell rather than leaving it blank" do
    Plant::Species.create!(latin_name: "Lonicera implexa")
    sign_in_portal

    get my_semisto_database_path
    assert_response :success
    assert_select "span.my-sheet-unknown", minimum: 1
  end

  test "each filter announces the fiches it cannot reach" do
    Plant::Species.create!(latin_name: "Lonicera implexa")
    sign_in_portal

    get my_semisto_database_path(filters: 1)
    assert_response :success
    assert_select "[data-testid=db-unknown-note]", minimum: 3
    assert_match "sans information sur ce critère", response.body
  end

  test "the documented-only flag hides the empty shells" do
    Plant::Species.create!(latin_name: "Lonicera implexa", common_names_fr: "Chèvrefeuille des Baléares")
    sign_in_portal

    get my_semisto_database_path(documented_only: "1")
    assert_response :success
    assert_no_match(/Lonicera implexa/, response.body)
    assert_match "Amelanchier alnifolia", response.body
  end

  test "the edible filter keeps species documented edible without a rating" do
    # Le sureau porte des parties comestibles mais aucune note : le filtre
    # d'origine, adossé à la seule note, masquait 386 fiches documentées.
    assert_nil @sureau.edible_rating
    sign_in_portal

    get my_semisto_database_path(edible_only: "1")
    assert_response :success
    assert_match "Sambucus nigra", response.body
  end

  # --- La vigilance là où l'on décide (ISC-355) ----------------------------

  test "a listed invasive is flagged in the register and at the top of the palette" do
    invasive = Plant::Species.create!(latin_name: "Elaeagnus umbellata", common_names_fr: "Chalef d'automne",
                                      is_invasive: true, height_max_cm: 500)
    sign_in_portal

    get my_semisto_database_path
    assert_select "[data-testid=db-row-warning]", minimum: 1

    palette = @member.plant_palettes.create!(name: "Jardin-forêt du Bois Joli")
    palette.add_species(invasive, added_by: @member)
    get my_semisto_palette_path(palette)
    assert_response :success
    assert_select "[data-testid=palette-vigilance]"
    assert_match "Elaeagnus umbellata", response.body
  end

  # --- La palette devient un objet de conception (ISC-356→360) -------------

  test "a palette reads as a design: calendar, functions, footprint" do
    palette = @member.plant_palettes.create!(name: "Jardin-forêt du Bois Joli")
    palette.add_species(@amelanchier, added_by: @member).update!(quantity: 2)
    @amelanchier.update!(spread_max_cm: 400)
    sign_in_portal

    get my_semisto_palette_path(palette)
    assert_response :success
    assert_select "[data-testid=palette-calendar]"
    assert_select "[data-testid=palette-functions]"
    assert_select "[data-testid=palette-footprint]"
    # Les creux sont NOMMÉS : c'est là qu'une palette se complète.
    assert_select "[data-testid=palette-gaps]"
    assert_match "Janvier", response.body
    # Et ce qu'aucune espèce ne rend est dit aussi.
    assert_select "[data-testid=palette-missing-functions]"
    assert_match "25,1 m²", response.body
  end

  test "quantity and the designer's note are kept on an entry" do
    palette = @member.plant_palettes.create!(name: "Bois Joli")
    entry = palette.add_species(@amelanchier, added_by: @member)
    sign_in_portal

    patch my_semisto_palette_entry_path(palette, entry),
          params: { plant_palette_entry: { quantity: 3, note: "Bord nord, à 4 m du pommier" } }
    entry.reload
    assert_equal 3, entry.quantity
    assert_equal "Bord nord, à 4 m du pommier", entry.note

    get my_semisto_palette_path(palette)
    assert_match "Bord nord, à 4 m du pommier", response.body
  end

  test "a cultivar goes into the palette, and its species comes along" do
    palette = @member.plant_palettes.create!(name: "Verger")
    sign_in_portal

    post my_semisto_palette_entries_path(palette), params: { variety_id: @variety.id }
    entry = palette.entries.sole
    assert_equal @variety, entry.variety
    assert_equal @amelanchier, entry.species

    get my_semisto_palette_path(palette)
    # L'apostrophe du cultivar est échappée dans le HTML — on cherche le nom, pas
    # la ponctuation.
    assert_match "Smoky", response.body
    assert_match "Cultivar de Amelanchier alnifolia", response.body
  end

  test "a self-sterile species alone in the palette is flagged" do
    apple_tree = Plant::Species.create!(latin_name: "Malus domestica", fertility: "self-sterile", height_max_cm: 600)
    palette = @member.plant_palettes.create!(name: "Verger")
    palette.add_species(apple_tree, added_by: @member)
    sign_in_portal

    get my_semisto_palette_path(palette)
    assert_select "[data-testid=palette-pollination]"
    assert_match "Autostérile", response.body
  end

  test "the palette hands the available plants to the nursery cart" do
    site = Nursery::Site.create!(hub: @hub, name: "Pépinière-école")
    batch = Nursery::StockBatch.create!(site: site, species: @amelanchier, quantity: 10,
                                        available_quantity: 10, price_cents: 1200)
    palette = @member.plant_palettes.create!(name: "Bois Joli")
    entry = palette.add_species(@amelanchier, added_by: @member)
    entry.update!(quantity: 3)
    # Le chêne n'a pas de lot : il ne doit rien promettre.
    palette.add_species(@chene, added_by: @member)
    sign_in_portal

    get my_semisto_palette_path(palette)
    assert_select "[data-testid=palette-to-cart]"
    assert_select "[data-testid=palette-in-stock]", 1

    post my_semisto_palette_cart_path(palette)
    cart = Nursery::Cart.for(@member)
    item = cart.cart_items.sole
    assert_equal batch, item.stock_batch
    assert_equal 3, item.quantity
  end

  test "a palette with nothing in stock offers no cart button" do
    palette = @member.plant_palettes.create!(name: "Bois Joli")
    palette.add_species(@chene, added_by: @member)
    sign_in_portal

    get my_semisto_palette_path(palette)
    assert_select "[data-testid=palette-to-cart]", count: 0

    post my_semisto_palette_cart_path(palette)
    assert_equal 0, Nursery::Cart.for(@member).cart_items.count
  end

  # --- Observé chez nous (ISC-361) -----------------------------------------

  test "the field record puts our own plantings on the sheet" do
    Plant::Specimen.create!(species: @amelanchier, planted_on: Date.new(2021, 3, 14), quantity: 3,
                            status: "Planté", location_name: "Les 4 Sources")
    Plant::Specimen.create!(species: @amelanchier, planted_on: Date.new(2019, 11, 2),
                            status: "Planté", location_name: "Aux Griants-Bioul", health_status: "Sain")
    sign_in_portal

    get my_semisto_database_species_path(@amelanchier)
    assert_response :success
    assert_select "[data-testid=db-field-record]"
    assert_match "4 plants mis en terre", response.body
    assert_match "2 lieux", response.body
    assert_match "depuis 2019", response.body
    assert_match "Les 4 Sources", response.body
  end

  test "a species nobody planted says nothing about the field" do
    sign_in_portal

    get my_semisto_database_species_path(@chene)
    assert_response :success
    assert_select "[data-testid=db-field-record]", count: 0
  end

  test "a palette without warnings shows no vigilance block" do
    palette = @member.plant_palettes.create!(name: "Petits fruits")
    palette.add_species(@chene, added_by: @member)
    sign_in_portal

    get my_semisto_palette_path(palette)
    assert_response :success
    assert_select "[data-testid=palette-vigilance]", count: 0
  end
end
