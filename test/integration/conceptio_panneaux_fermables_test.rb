require "test_helper"

# ── #1193 — TOUT PANNEAU QUI RECOUVRE LE PLAN SE FERME ──────────────────────
#
# « Des panneaux flottants s'affichent sur le plan pour différents outils. Ce
# qui est gênant en tant qu'utilisateur, c'est de ne pas pouvoir fermer ces
# panneaux. Tout panneau qui apparaît sur le plan devrait pouvoir être masqué. »
# — Michael, 2026-09-10.
#
# C'est une RÈGLE, pas huit rustines. Une garde qui citerait les huit panneaux
# du jour laisserait revenir le défaut au neuvième : elle serait juste et
# inutile. Celle-ci interdit une FORME.
#
# LA FORME GARDÉE : *dans la scène de l'éditeur* (`[data-concept-canvas-target=
# stage]`, l'élément qui porte le plan), un élément **positionné** (`absolute` /
# `fixed`), **empilé** (`z-…`) et **opaque** (`bg-…`) — c'est-à-dire un élément
# qui CACHE le plan dessous — doit se déclarer panneau (`data-canvas-panel`) et
# porter la croix partagée (`[data-panel-close]`).
#
# Pourquoi ces trois attributs et pas « ça ressemble à un panneau » : les rails
# de la bande haute et de la bande basse sont eux aussi positionnés et empilés,
# mais TRANSPARENTS — ils ne recouvrent rien, ce sont leurs chips qui portent le
# fond, et celles-ci ne sont pas positionnées. L'invite de scène vide, elle, est
# `pointer-events-none` et sans fond sur son bloc. La règle sépare donc
# exactement ce que Michael a nommé : ce qui recouvre le plan.
#
# Les popovers internes (renommer un croquis, renommer une version) sont bien
# des cartes flottantes, mais vivent DANS un panneau déclaré : fermer leur hôte
# les emporte, et la garde les écarte par la seule structure — aucun nom cité.
#
# Ce test lit le VRAI HTML servi, pas le source ERB : une carte ajoutée dans un
# partiel rendu par la page tombe aussi.
class ConceptioPanneauxFermablesTest < ActionDispatch::IntegrationTest
  # Les trois marques de « je recouvre le plan ».
  POSITIONNE = /(?:^|\s)(?:absolute|fixed)(?:\s|$)/
  EMPILE     = /(?:^|\s)z-(?:\d+|auto|\[)/
  OPAQUE     = /(?:^|\s)bg-[a-z]/

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @user, hub: @hub).update!(role: "admin")
    InterfaceGrant.find_or_create_by!(user: @user, hub: @hub, interface: "conceptio")
    @design = Project.create!(hub: @hub, name: "Jardin-forêt Dupont", kind: "design",
                              creator: @user, access: "all_access")
    sign_in_as @user
    post switch_hub_path(@hub)
    get project_conception_editor_path(@design)
    assert_response :success
    @scene = Nokogiri::HTML5(response.body).at_css("[data-concept-canvas-target=stage]")
    assert @scene, "la scène de l'éditeur a changé de nom : relire cette garde avant de la modifier"
  end

  test "toute carte qui recouvre le plan se déclare panneau" do
    fautifs = cartes_flottantes.reject { |n| n.key?("data-canvas-panel") }.map { |n| decrire(n) }

    assert_empty fautifs, <<~MSG
      Ces éléments recouvrent le plan (positionnés + empilés + opaques) sans se
      déclarer panneau. Tout panneau qui apparaît sur le plan doit pouvoir être
      masqué (#1193) : ajoute `data-canvas-panel="<nom>"` sur la carte et
      `<%= render "projects/conception_editors/panel_close", panel: "<nom>" %>` dedans.
      Rien d'autre — la fermeture, Échap et le clic sur le plan sont déjà écrits
      une fois pour toutes dans `concept_canvas_controller.js`.

      #{fautifs.join("\n")}
    MSG
  end

  test "tout panneau déclaré porte la croix partagée, avec son nom accessible" do
    sans_croix = panneaux.reject { |n| n.at_css("[data-panel-close]") }.map { |n| decrire(n) }
    assert_empty sans_croix, "ces panneaux n'ont pas de croix de fermeture (#1193) :\n#{sans_croix.join("\n")}"

    libelle = I18n.t("conceptio.editor.panels.close")
    muettes = panneaux.filter_map do |panneau|
      croix = panneau.at_css("[data-panel-close]")
      decrire(panneau) unless croix["aria-label"] == libelle && croix["title"] == libelle
    end
    assert_empty muettes, <<~MSG
      La croix de ces panneaux n'annonce pas le même nom accessible (#1193,
      ISC-1226). Le libellé vient de `conceptio.editor.panels.close` — il dit
      aussi le raccourci, parce qu'un geste qu'on ne devine pas est un geste qui
      n'existe pas.

      #{muettes.join("\n")}
    MSG
  end

  # La croix est une seule ligne de vue : si quelqu'un la recopie à la main, le
  # libellé et le dessin divergeront au premier changement.
  test "la croix est écrite une seule fois, dans le partiel partagé" do
    recopies = Dir[Rails.root.join("app/views/conceptio/**/*.erb")].reject do |chemin|
      chemin.end_with?("_panel_close.html.erb")
    end.select { |chemin| File.read(chemin).include?("data-panel-close") }

    assert_empty recopies, <<~MSG
      `data-panel-close` ne s'écrit que dans `_panel_close.html.erb` : les huit
      panneaux partagent une croix, pas huit croix qui se ressemblent (#1193).
      Rendre le partiel plutôt que recopier son balisage.

      #{recopies.join("\n")}
    MSG
  end

  # Le test ne vaut que s'il sait reconnaître la forme qu'il interdit : on le
  # vérifie sur des littéraux, sans toucher à la page.
  test "la règle distingue une carte qui recouvre le plan d'un rail transparent" do
    assert_match POSITIONNE, "absolute bottom-28 left-1/2 z-20"
    assert_match EMPILE, "absolute bottom-28 left-1/2 z-20"
    assert_match OPAQUE, "rounded-xl bg-white px-4 py-3"

    rail = "pointer-events-none absolute inset-x-4 bottom-4 z-10 flex flex-wrap items-end gap-2"
    assert_match POSITIONNE, rail
    assert_match EMPILE, rail
    refute_match OPAQUE, rail, "un rail transparent ne recouvre pas le plan"

    chip = "flex flex-col overflow-hidden rounded-lg bg-white shadow-md"
    assert_match OPAQUE, chip
    refute_match POSITIONNE, chip, "une chip posée dans le flux du rail ne flotte pas sur le plan"
  end

  # La preuve que la garde couvre bien le panneau qui a produit l'issue.
  test "le panneau de sélection est du lot" do
    noms = panneaux.map { |n| n["data-canvas-panel"] }
    assert_includes noms, "selection"
    %w[data-layers sketch survey view-settings version-composer annotation-composer scale-panel].each do |nom|
      assert_includes noms, nom, "le panneau « #{nom} » de l'inventaire de #1193 n'est plus déclaré"
    end
  end

  private
    def panneaux
      @scene.css("[data-canvas-panel]")
    end

    # Les cartes qui recouvrent le plan, hors celles qui vivent DANS un panneau
    # déjà déclaré (leur hôte les emporte en se fermant).
    def cartes_flottantes
      @scene.css("*").select do |n|
        classes = n["class"].to_s.tr("\n", " ").squeeze(" ")
        classes.match?(POSITIONNE) && classes.match?(EMPILE) && classes.match?(OPAQUE) &&
          !n.ancestors("[data-canvas-panel]").any? &&
          !n.key?("data-panel-close")
      end
    end

    def decrire(noeud)
      "<#{noeud.name} data-testid=#{noeud["data-testid"].inspect} class=#{noeud["class"].to_s.tr("\n", " ").squeeze(" ").strip[0, 120].inspect}>"
    end
end
