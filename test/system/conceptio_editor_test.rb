require "application_system_test_case"

# 7b.4-V1 T2 (ISC-488/495) — l'éditeur « Conception » dans un vrai navigateur :
# le shell monte, la sélection d'un patch charge le panneau (frame Turbo), et
# le canvas porte les objets. Le TRACÉ au clic n'est pas piloté ici — les clics
# synthétiques SVG sont exactement le genre d'événements que Selenium perd
# (doctrine du banc) ; il est prouvé par l'intégration + la passe visuelle.
class ConceptioEditorTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.create!(user: @user, interface: "conceptio", hub: @hub)

    @design = Project.create!(hub: @hub, name: "Jardin-forêt système", kind: "design", creator: @user)
    @design.project_memberships.create!(user: @user)
    @concept = @design.install_tool!(kind: "plan", name: "Plan", creator: @user).root_recording
    @patch = Recording.compose!(bucket: @design, creator: @user, parent: @concept,
                                recordable: Patch.new(name: "Verger nourricier",
                                                      vertices: [ [ 0.2, 0.2 ], [ 0.6, 0.2 ], [ 0.6, 0.6 ], [ 0.2, 0.6 ] ]),
                                title: "Verger nourricier")
  end

  test "the editor mounts with its shell, layers, tools and the patch on canvas" do
    sign_in_as @user
    visit project_conception_editor_path(@design)

    assert_selector "[data-testid=editor-project]", text: "Jardin-forêt système"
    assert_selector "[data-testid=canvas-tools]"
    assert_selector "[data-testid=waspa-layers]"
    assert_selector "[data-patch-id='#{@patch.id}']"
    assert_selector "[data-testid=save-state]", text: "Enregistré"
    # F6 (2026-08-12) : sans sélection, PAS de panneau — le plan prend toute la
    # largeur. Le panneau flottant n'apparaît qu'avec quelque chose à montrer.
    assert_no_selector "[data-testid=selection-panel]", visible: true
    # Le clic-sélection sur le polygone SVG n'est PAS piloté ici (clics
    # synthétiques SVG = motif de perte documenté du banc) : il est prouvé par
    # la passe navigateur réelle ; la chaîne sélection→poignées→frame l'est par
    # le test du deep-link ci-dessous.
  end

  test "the deep link ?selected loads the panel on arrival" do
    sign_in_as @user
    visit project_conception_editor_path(@design, selected: @patch.id)

    within "turbo-frame#cn-selection" do
      assert_selector "[data-testid=patch-panel]"
    end
    assert_selector "[data-vertex-index]", count: 4
  end

  # ISC-495 — le verrou en situation : verrouillé = ni sélection ni édition. Le
  # verrou est du pointer-events natif ; la preuve honnête est le HIT-TESTING
  # réel (elementFromPoint = ce que fait un clic/touche), pas un dispatch
  # synthétique sur le nœud qui contournerait le verrou par construction.
  test "a locked layer is neither hit-testable nor keeps its selection (ISC-495)" do
    sign_in_as @user
    visit project_conception_editor_path(@design, selected: @patch.id)
    assert_selector "[data-vertex-index]", count: 4 # sélection chargée

    hit_patch = <<~JS
      (() => { const p = document.querySelector("[data-patch-id='#{@patch.id}']");
        const r = p.getBoundingClientRect();
        const el = document.elementFromPoint(r.x + r.width / 2, r.y + r.height / 2);
        return el?.closest("[data-patch-id]")?.dataset?.patchId ?? null })()
    JS
    assert_equal @patch.id.to_s, page.evaluate_script(hit_patch), "déverrouillé : le clic atteint le patch"

    find("[data-testid=layer-lock-plants]").click
    assert_no_selector "[data-vertex-index]" # verrouiller lâche la sélection
    assert_nil page.evaluate_script(hit_patch), "verrouillé : le pointeur ne peut plus atteindre le patch"

    find("[data-testid=layer-lock-plants]").click # déverrouiller ré-expose
    assert_equal @patch.id.to_s, page.evaluate_script(hit_patch)
  end

  def compose_line(quantity:)
    item = Recording.compose!(bucket: @design, creator: @user,
                              recordable: PaletteItem.new(name: "Ribes nigrum", common_name: "Cassissier",
                                                          strata: "shrub", status: "validated"),
                              title: "Cassissier")
    Recording.compose!(bucket: @design, creator: @user, parent: @patch,
                       recordable: PatchItem.new(palette_item: item.recordable, quantity:), title: nil)
  end

  test "the patches dashboard links to the editor, selected and zoomed (ISC-493)" do
    compose_line(quantity: 12)
    sign_in_as @user
    visit project_conception_editor_path(@design, tab: "patches")

    assert_selector "[data-testid=patches-dashboard]"
    assert_selector "[data-testid=kpi-plants]", text: "12"
    # La scène n'est pas calée → alerte Échelle → pastille au pire niveau
    # sur la ligne du patch (ISC-494).
    assert_selector "[data-testid=patch-row-#{@patch.id}] [data-testid=patch-alert-dot]"
    assert_selector "[data-testid=alert-count-warning]", text: /1 Avertissement/
    find("[data-testid=patch-link-#{@patch.id}]").click

    within "turbo-frame#cn-selection" do
      assert_selector "[data-testid=patch-panel]"
    end
    assert_selector "[data-vertex-index]", count: 4
    # Zoomé : la caméra n'est plus l'identité — le monde porte une transformation.
    transform = find("[data-concept-canvas-target=world]", visible: :all)[:transform]
    assert transform.present? && transform != "translate(0 0) scale(1)",
           "la caméra devrait cadrer le patch (transform: #{transform.inspect})"
  end

  test "steppers drive the master quantity from the panel (ISC-497)" do
    line = compose_line(quantity: 12)
    sign_in_as @user
    visit project_conception_editor_path(@design, selected: @patch.id)

    within "turbo-frame#cn-selection" do
      assert_selector "[data-testid=quantity-input-#{line.id}]"
      find("[data-testid=quantity-plus-#{line.id}]").click
      assert_selector "[data-testid=patch-quantity]", text: "13 plants"
      assert_selector "[data-testid=density-#{line.id}]" # densité recalculée servie
    end
    assert_equal 13, line.recordable.reload.quantity
  end

  test "the strata cut counts filled strata and lists the missing ones (ISC-498)" do
    compose_line(quantity: 12)
    sign_in_as @user
    visit project_conception_editor_path(@design, selected: @patch.id)

    within "turbo-frame#cn-selection" do
      assert_selector "[data-testid=strata-cut-count]", text: "1 / 7 strates remplies"
      assert_selector "[data-testid=strata-cut-missing]", text: /manque :/
      assert_selector "[data-strata-band=shrub] [data-specimen-ref]"
    end
  end

  test "the palette tab switches its five views and autosaves an inline cell (ISC-489)" do
    item = Recording.compose!(bucket: @design, creator: @user,
                              recordable: PaletteItem.new(name: "Ribes nigrum", common_name: "Cassissier", strata: "shrub"),
                              title: "Cassissier")
    sign_in_as @user
    visit project_conception_editor_path(@design, tab: "palette")

    assert_selector "h1", text: "Palette végétale"
    assert_selector "[data-testid=palette-row-#{item.id}]"

    %w[supply quantities worksite maintenance].each do |view|
      find("[data-testid=palette-view-#{view}]").click
      assert_selector "[data-testid=palette-table]"
    end

    # Édition inline : la cellule Fournisseur (vue Approvisionnement) autosave
    # sans rechargement — l'indicateur repasse par Enregistré, la base suit.
    find("[data-testid=palette-view-supply]").click
    # On pose la valeur ET on émet `change` en une fois, plutôt que de taper.
    #
    # L'autosave écoute `change->cell-autosave#save` : il part une fois, avec ce
    # que le champ contient à cet instant. Passer par la frappe faisait donc
    # dépendre le test de la MÉCANIQUE DE SAISIE de Selenium — et sous charge elle
    # a produit deux symptômes distincts au même endroit : un préfixe enregistré
    # (« Pépinière du B », banc 13) puis, au banc 23, aucune valeur du tout dans
    # les vingt secondes.
    #
    # Le sujet de ce test est « la cellule s'enregistre toute seule », pas « le
    # pilote tape correctement ». On lui donne donc exactement un événement.
    #
    # #1344 — LA CAPTURE ET LE SCRIPT SONT UN TOUT. La cellule vit dans un
    # tableau que la bascule de vue vient de re-rendre : le nœud trouvé à la
    # ligne d'avant peut être mort à la ligne d'après. Relevé au banc complet du
    # 2026-09-20, ici même. `sur_le_noeud_vivant!` refait le `find` — c'est la
    # même reprise que celle des helpers, pas une boucle de plus.
    sur_le_noeud_vivant!("cellule Fournisseur de la palette") do
      page.execute_script(<<~JS, find("[data-testid=cell-supplier-#{item.id}]"))
        ((el) => {
          el.value = "Pépinière du Bocage"
          el.dispatchEvent(new Event("change", { bubbles: true }))
        })(arguments[0])
      JS
    end
    # « Enregistré » est AUSSI le texte initial de l'indicateur — attendre la
    # PERSISTANCE elle-même, pas l'affichage (course fetch ↔ assertion).
    #
    # 2026-08-27 — la scrutation valait 2 s en dur (10 x 0,2), un chiffre trouvé
    # un jour de calme : sous charge le `fetch` n'avait pas fini et le test
    # rougissait. `attendre_en_base!` attend la même CONDITION, bornée par le
    # seuil partagé — il suit la machine au lieu de parier sur elle.
    #
    # …et on attend la VALEUR ATTENDUE, pas la simple présence d'une valeur.
    # L'autosave se déclenche en cours de frappe : la base voit passer des
    # PRÉFIXES avant le texte entier. Une attente sur « supplier non nil »
    # attrapait donc le premier venu — relevé au banc du 2026-08-27,
    # « Pépinière du B » au lieu de « Pépinière du Bocage ». Ce n'est pas un
    # défaut du produit (le dernier enregistrement gagne), c'est un oracle trop
    # permissif : « quelque chose est arrivé » n'est pas « la bonne chose est
    # arrivée ».
    attendu = "Pépinière du Bocage"
    attendre_en_base!("l'autosave s'est arrêté à un préfixe, ou n'a pas atterri") do
      item.recordable.reload.supplier == attendu
    end
    assert_equal attendu, item.recordable.supplier
    assert_selector "[data-testid=save-state]", text: "Enregistré"

    # Le filtre par strate vit dans l'URL.
    find("[data-testid=strata-chip-canopy]").click
    assert_no_selector "[data-testid=palette-row-#{item.id}]"
    assert_selector "[data-testid=palette-table]"
  end

  # Issue #1058 — le PRÉVU de la palette dans un vrai navigateur. Il se lit à
  # côté du composé, l'entête l'additionne, et sa cellule s'enregistre toute
  # seule comme le fait déjà « Densité cible ». Rien n'est composé sur le plan
  # ici : c'est précisément la situation d'une palette reprise d'une feuille de
  # conception, où le designer lisait 138 espèces et zéro plant.
  test "la vue Quantités montre le prévu, l'entête l'additionne, la cellule autosave" do
    trois = Recording.compose!(bucket: @design, creator: @user, title: "Cassissier",
                               recordable: PaletteItem.new(name: "Ribes nigrum", common_name: "Cassissier",
                                                           strata: "shrub", quantity: 3))
    cinq = Recording.compose!(bucket: @design, creator: @user, title: "Consoude",
                              recordable: PaletteItem.new(name: "Symphytum officinale", common_name: "Consoude",
                                                          strata: "herbaceous", quantity: 5))
    sign_in_as @user
    visit project_conception_editor_path(@design, tab: "palette", view: "quantities")

    assert_selector "[data-testid=cell-quantity-#{trois.id}][value='3']"
    assert_selector "[data-testid=cell-quantity-#{cinq.id}][value='5']"
    assert_selector "[data-testid=palette-planned-total]", text: "8 plants prévus"
    screenshot_responsive("1058-palette-prevu")

    # Un seul événement `change`, comme pour la cellule Fournisseur ci-dessus :
    # le sujet est « la cellule s'enregistre », pas « le pilote tape bien ».
    # #1350 — même reprise que la cellule Fournisseur : le `find` est DANS le bloc.
    sur_le_noeud_vivant!("cellule Prévu de la palette") do
      page.execute_script(<<~JS, find("[data-testid=cell-quantity-#{trois.id}]"))
        ((el) => {
          el.value = "4"
          el.dispatchEvent(new Event("change", { bubbles: true }))
        })(arguments[0])
      JS
    end
    attendre_en_base!("le prévu n'a pas atterri en base") { trois.recordable.reload.quantity == 4 }

    # …et il tient au rechargement, entête comprise (4 + 5).
    visit project_conception_editor_path(@design, tab: "palette", view: "quantities")
    assert_selector "[data-testid=cell-quantity-#{trois.id}][value='4']"
    assert_selector "[data-testid=palette-planned-total]", text: "9 plants prévus"
  end

  test "the nursery drawer searches the catalogue and adds a specimen (ISC-491)" do
    species = Plant::Species.create!(latin_name: "Malus domestica", common_names_fr: "Pommier commun", plant_type: "tree")
    Plant::Variety.create!(latin_name: "Reinette grise", species: species)
    sign_in_as @user
    visit project_conception_editor_path(@design, tab: "palette")

    find("[data-testid=add-from-nursery]").click
    field = find("[data-testid=nursery-search]")
    # LA FRAPPE SEULE CHERCHE — pas de `send_keys(:tab)` ici, et c'est tout
    # l'objet de l'assertion. Le champ ne partait qu'au `change` : il fallait
    # Entrée ou quitter le champ pour voir quoi que ce soit, alors que l'invite
    # sous le champ promet que taper suffit. Le banc lui-même devait appuyer sur
    # Tab pour obtenir des résultats — le défaut était écrit dans son propre code.
    field.fill_in with: "malus"
    assert_selector "[data-testid=nursery-result]", minimum: 2

    find("[data-testid=nursery-add-species-#{species.id}]").click
    assert_selector "[data-testid=palette-table]"
    assert_selector "td", text: "Malus domestica"
    assert_equal "canopy", PaletteItem.find_by!(name: "Malus domestica").strata
  end

  test "assisted placement seeds markers from the panel, counter follows (ISC-499)" do
    line = compose_line(quantity: 6)
    sign_in_as @user
    visit project_conception_editor_path(@design, selected: @patch.id)

    within "turbo-frame#cn-selection" do
      assert_selector "[data-testid=placed-count-#{line.id}]", text: "placés 0/6"
      find("[data-testid=place-markers-#{line.id}]").click
    end

    # Navigation pleine page (?selected&zoom=1) : les marqueurs sont au canvas,
    # le compteur est à jour, le geste de génération a disparu.
    assert_selector ".cn-placed-marker", count: 6
    within "turbo-frame#cn-selection" do
      assert_selector "[data-testid=placed-count-#{line.id}]", text: "placés 6/6"
      assert_no_selector "[data-testid=place-markers-#{line.id}]"
      accept_confirm do
        find("[data-testid=clear-markers-#{line.id}]").click
      end
    end
    assert_no_selector ".cn-placed-marker"
    assert_equal 0, @patch.recordable.marker_recordings.count
  end

  test "the scale tool exists and the indicator invites calibration (ISC-496)" do
    sign_in_as @user
    visit project_conception_editor_path(@design)

    assert_selector "[data-testid=tool-scale]"
    # F7 (2026-08-12) : l'échelle a rejoint le tiroir « Paramètres de la vue »
    # avec l'orientation et le fond de plan — trois réglages de montage qui
    # n'ont plus à occuper la bande basse une fois la scène calée.
    assert_no_selector "[data-testid=scale-indicator]", visible: true
    js_click "[data-testid=view-settings] > summary"
    assert_selector "[data-testid=scale-indicator]", text: "échelle non calée"
    # Les 2 clics de calage sont un geste canvas (hors banc — doctrine) : le
    # calcul est prouvé au modèle, le POST en intégration, le geste en réel.
  end

  test "an anchored comment thread opens, takes a reply and resolves (ISC-501)" do
    annotation = Recording.compose!(bucket: @design, creator: @user, parent: @concept,
                                    recordable: Annotation.new(body: "Le sol est acide ici ?", x: 0.35, y: 0.4), title: nil)
    sign_in_as @user
    visit project_conception_editor_path(@design, annotation: annotation.id)

    within "turbo-frame#cn-selection" do
      assert_selector "[data-testid=annotation-body]", text: "Le sol est acide ici ?"
      assert_selector "[data-testid=comment-form]"
    end
    # Le composeur est l'éditeur partagé (Lexxy, ISC-600) : la saisie passe par
    # son API (send_keys flaky — même parade que partout ailleurs), la
    # soumission par le form. On attend la PROMOTION du custom element (import
    # dynamique) avant de poser `.value` — sinon la propriété propre masquerait
    # l'accesseur de la classe à l'upgrade.
    assert_selector "#cn-selection lexxy-editor .lexxy-editor__content", wait: 10
    page.execute_script('document.querySelector("#cn-selection lexxy-editor").value = "<div>Oui — châtaignier possible.</div>"')
    page.execute_script('document.querySelector("#cn-selection [data-testid=comment-form]").requestSubmit()')
    # La réponse repasse par la page canonique → l'éditeur, fil rouvert.
    within "turbo-frame#cn-selection" do
      assert_selector "[data-testid=comment]", text: "Oui — châtaignier possible."
    end
    assert_selector "[data-annotation-id='#{annotation.id}']"

    within "turbo-frame#cn-selection" do
      find("[data-testid=annotation-resolve-toggle]").click
    end
    assert_no_selector "[data-annotation-id='#{annotation.id}']" # retiré du plan
    assert annotation.recordable.reload.resolved?
  end

  test "versions: save from the header, restore with the auto safety net (ISC-504)" do
    sign_in_as @user
    visit project_conception_editor_path(@design)

    find("[data-testid=save-version-button]").click
    assert_selector "[data-testid=version-composer]"
    js_fill "design_version[name]", "Première esquisse"
    js_submit "[data-testid=version-submit]"
    assert_selector "[data-testid=editor-toast]", text: "Version sauvegardée."

    find("[data-testid=versions-button]").click
    within "turbo-frame#cn-selection" do
      assert_selector "[data-testid=current-state]"
      assert_selector "[data-testid^=version-card-]", text: "Première esquisse"
      accept_confirm do
        find("[data-testid^=restore-]").click
      end
    end
    assert_selector "[data-testid=editor-toast]", text: /est redevenue le plan courant/

    find("[data-testid=versions-button]").click
    within "turbo-frame#cn-selection" do
      assert_selector "[data-testid^=version-card-]", text: /Avant restauration/, count: 1
      assert_selector "[data-testid^=version-card-]", text: /Auto/
    end
  end

  # ── #1074 — LE TIROIR « CALQUES DE DONNÉES » S'OUVRE PAR UN GESTE SÛR ───────
  #
  # Les quatre ouvertures ci-dessous passaient par `find(… summary).click`, le
  # clic Selenium sur un `<summary>` : avalé (le tiroir reste fermé) ou joué
  # deux fois (ouvert puis refermé) dès que plusieurs Chrome headless tournent.
  # Ce fichier avait déjà migré son AUTRE tiroir — `js_click "[data-testid=
  # view-settings] > summary"`, 2026-08-13 — et le banc voisin ouvre CE tiroir-ci
  # par `js_click` depuis le 2026-08-12 ; ces quatre-là étaient restés en
  # arrière. Le prix de l'écart est écrit dans #1074 : le tiroir fermé faisait
  # échouer les assertions SUIVANTES (« geo-source a un texte vide », « l'œil
  # ortho est introuvable »), et deux ISC ont été déclarés cassés pour un geste
  # de banc qui n'avait pas porté. `ouvrir_le_tiroir!` clique après hit-testing
  # réel, puis EXIGE l'attribut `open` : le geste rougit là où il casse.
  test "data layers: eye toggles and opacity slider drive the geo images (ISC-500)" do
    slope = Array.new(6) { (0..7).map { |c| 100.0 + c * 3 } }
    @concept.recordable.update!(width_m: 40, height_m: 22.5,
                                geo: { "anchor" => { "x" => 185_000, "y" => 128_000 },
                                       "grid" => slope, "fetched_at" => "2026-08-10T04:00:00Z" })
    sign_in_as @user
    visit project_conception_editor_path(@design)

    ouvrir_le_tiroir! "[data-testid=data-layers-panel]"
    assert_selector "[data-testid=geo-source]", text: "Source : SPW — MNT LiDAR 2021-2022"
    assert_selector "[data-testid=contours] polyline[data-contour-level]", minimum: 3, visible: :all

    find("[data-testid=geo-eye-ortho]").click
    assert_equal "none", page.evaluate_script('document.querySelector(String.raw`[data-layer="geo"] [data-geo-image="ortho"]`)?.style?.display')

    page.execute_script('const s = document.querySelector("[data-testid=geo-opacity-hillshade]"); s.value = 20; s.dispatchEvent(new Event("input", { bubbles: true }))')
    assert_equal "0.2", page.evaluate_script('document.querySelector(String.raw`[data-layer="geo"] [data-geo-image="hillshade"]`)?.style?.opacity')
  end

  # Retour de Michael (2026-08-13) : poser un élément de faune ramenait tous les
  # calques masqués. Poser un élément fait un aller-retour serveur complet et
  # l'état d'affichage ne vivait que dans le DOM détruit au passage.
  test "hidden data layers survive a full page reload (ISC-554)" do
    anchor_scene!
    sign_in_as @user
    visit project_conception_editor_path(@design)

    ouvrir_le_tiroir! "[data-testid=data-layers-panel]"
    find("[data-testid=geo-eye-ortho]").click
    page.execute_script('const s = document.querySelector("[data-testid=geo-opacity-hillshade]"); s.value = 20; s.dispatchEvent(new Event("input", { bubbles: true }))')
    assert geo_hidden?("ortho")

    # #1224 — l'écriture est GROUPÉE (ISC-1217) : elle part après un silence, et
    # ce banc rechargeait avant. Il n'attend pas plus longtemps, il attend le
    # FAIT : la page dit elle-même quand le serveur a acquitté (`rangement`).
    attendre_les_prefs_rangees!

    visit project_conception_editor_path(@design) # ce que fait la pose d'un élément

    assert geo_hidden?("ortho"), "l'ortho masquée est revenue"
    assert_equal "0.2", geo_style("hillshade", "opacity"), "l'opacité réglée est revenue au défaut du hub"
    ouvrir_le_tiroir! "[data-testid=data-layers-panel]"
    assert_equal "20", find("[data-testid=geo-opacity-hillshade]", visible: :all).value
  end

  # Un calque servi à 0 par le catalogue du hub : l'œil s'allumait, le calque
  # restait invisible — le geste ne faisait rien de visible.
  test "lighting up a layer the hub serves at zero actually shows it (ISC-554)" do
    anchor_scene!
    sign_in_as @user
    visit project_conception_editor_path(@design)
    ouvrir_le_tiroir! "[data-testid=data-layers-panel]"

    assert geo_hidden?("mns"), "le catalogue du hub sert le MNS éteint"
    find("[data-testid=geo-eye-mns]").click
    assert_not geo_hidden?("mns")
    assert_equal "0.6", geo_style("mns", "opacity")
  end

  def anchor_scene!
    slope = Array.new(6) { (0..7).map { |c| 100.0 + c * 3 } }
    @concept.recordable.update!(width_m: 40, height_m: 22.5,
                                geo: { "anchor" => { "x" => 185_000, "y" => 128_000 },
                                       "grid" => slope, "fetched_at" => "2026-08-10T04:00:00Z" })
  end

  def geo_style(kind, property)
    page.evaluate_script(
      "document.querySelector(String.raw`[data-layer=\"geo\"] [data-geo-image=\"#{kind}\"]`)?.style?.#{property}"
    )
  end

  # Le serveur éteint un calque par l'ATTRIBUT `display`, le contrôleur par le
  # style : lire un seul des deux fait passer un calque masqué pour visible.
  def geo_hidden?(kind)
    page.evaluate_script(<<~JS)
      (() => {
        const el = document.querySelector(String.raw`[data-layer="geo"] [data-geo-image="#{kind}"]`);
        return !el || el.style.display === "none" || el.getAttribute("display") === "none";
      })()
    JS
  end

  # ── #1320 : le rail dit prévu / posé / reste ─────────────────────────────
  #
  # Le rail est `hidden … lg:flex` : sous `lg` il n'existe pas, et le gabarit du
  # banc (1440 × 900) est justement celui de Gaëtan devant son plan.
  test "the rail counts what is placed, and the pending filter hides only the complete rows" do
    # Un item COMPLET (1 prévu, 1 posé), un item à PLACER (5 prévus, 0 posé) et
    # un DÉPASSEMENT (1 prévu, 2 posés) — les trois états côte à côte.
    complet = rail_item("Corylus avellana", "Noisetier", "shrub", quantity: 1)
    reste   = rail_item("Ribes nigrum", "Cassissier", "shrub", quantity: 5)
    dessus  = rail_item("Allium schoenoprasum", "Ciboulette", "herbaceous", quantity: 1)
    pose(complet, 1)
    pose(dessus, 2)

    sign_in_as @user
    visit project_conception_editor_path(@design)

    assert_selector "[data-testid=rail-total]", text: "3 / 7 posés"
    assert_selector "[data-testid=rail-count-#{complet.id}]", text: "1 / 1"
    assert_selector "[data-testid=rail-count-#{reste.id}]", text: "0 / 5"
    assert_selector "[data-testid=rail-count-#{dessus.id}]", text: "2 / 1"
    # Capture desktop pour la PR : le rail est `hidden … lg:flex`, une vue
    # mobile n'aurait rien à montrer.
    FileUtils.mkdir_p(Rails.root.join("tmp/screenshots"))
    page.save_screenshot(Rails.root.join("tmp/screenshots/1320-rail-compteur.png").to_s)

    # Le filtre range ce qui est fini, et LAISSE le dépassement : on le regarde.
    find("[data-testid=rail-filter-pending]").click
    assert_no_selector "[data-rail-row][data-palette-item-id='#{complet.id}']", visible: true
    assert_selector "[data-rail-row][data-palette-item-id='#{reste.id}']", visible: true
    assert_selector "[data-rail-row][data-palette-item-id='#{dessus.id}']", visible: true

    # Il se COMBINE avec la recherche : « cibou » + « à placer » ne ramène pas
    # le cassissier que la recherche venait d'écarter.
    find("[data-testid=palette-rail-search]").fill_in with: "cibou"
    assert_no_selector "[data-rail-row][data-palette-item-id='#{reste.id}']", visible: true
    assert_selector "[data-rail-row][data-palette-item-id='#{dessus.id}']", visible: true

    # Et il se relâche : tout revient, filtre compris.
    find("[data-testid=palette-rail-search]").fill_in with: ""
    find("[data-testid=rail-filter-pending]").click
    assert_selector "[data-rail-row][data-palette-item-id='#{complet.id}']", visible: true
  end

  def rail_item(latin, commun, strata, quantity:)
    Recording.compose!(bucket: @design, creator: @user, title: commun,
                       recordable: PaletteItem.new(name: latin, common_name: commun, strata: strata,
                                                   status: "validated", quantity: quantity)).recordable
  end

  def pose(item, count)
    count.times do |i|
      Recording.compose!(bucket: @design, creator: @user, parent: @concept, title: nil,
                         recordable: PlantMarker.new(x: 0.75, y: 0.1 + (i * 0.05),
                                                     species_name: item.display_name, palette_item_id: item.id))
    end
  end

  test "removing a composition line asks for confirmation, then trashes it" do
    line = compose_line(quantity: 12)
    sign_in_as @user
    visit project_conception_editor_path(@design, selected: @patch.id)

    within "turbo-frame#cn-selection" do
      accept_confirm do
        find("[data-testid=remove-item-#{line.id}]").click
      end
      assert_no_selector "[data-testid=composition-card-#{line.id}]"
      assert_selector "[data-testid=patch-quantity]", text: "0 plant"
    end
    assert_equal "trashed", line.reload.status
  end
end
